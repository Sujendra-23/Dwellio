import AVFoundation
import Foundation
import SwiftUI

/// PCM buffers live only in memory. The microphone is active only during an explicit live session.
@MainActor final class NativeVoiceAudio {
  private var engine: AVAudioEngine?
  private var player: AVAudioPlayerNode?
  private var microphone = false
  private var outputFrames: Int64 = 0
  private var starts = [(String, Int64)]()
  private var durations = [String: Int64]()
  private var queued = 0
  private var generation = 0
  private let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
  func startPlayback() throws {
    guard engine == nil else { return }
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(
      .playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
    try session.setPreferredSampleRate(48000)
    try session.setActive(true)
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    self.engine = engine
    self.player = player
    try engine.inputNode.setVoiceProcessingEnabled(true)
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: format)
    engine.prepare()
    try engine.start()
    player.play()
  }
  func startMicrophone(
    _ onData: @escaping @Sendable (Data) -> Void, _ onError: @escaping @Sendable (String) -> Void
  ) throws {
    guard !microphone, let engine else { return }
    let input = engine.inputNode
    let inputFormat = input.outputFormat(forBus: 0)
    guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
      let pcm = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 24000, channels: 1, interleaved: true),
      let converter = AVAudioConverter(from: inputFormat, to: pcm)
    else {
      throw DwellioError.invalid(
        "This microphone format is unavailable. Connect with text instead.")
    }
    input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { buffer, _ in
      let capacity = AVAudioFrameCount(
        ceil(Double(buffer.frameLength) * 24000 / inputFormat.sampleRate) + 32)
      guard let output = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: capacity) else { return }
      var supplied = false
      var error: NSError?
      let result = converter.convert(to: output, error: &error) { _, status in
        if supplied {
          status.pointee = .noDataNow
          return nil
        }
        supplied = true
        status.pointee = .haveData
        return buffer
      }
      if result == .error {
        onError("Microphone conversion stopped. You can still type.")
        return
      }
      if output.frameLength > 0, let bytes = output.int16ChannelData?[0] {
        onData(Data(bytes: bytes, count: Int(output.frameLength) * 2))
      }
    }
    microphone = true
  }
  func stopMicrophone() {
    if microphone {
      engine?.inputNode.removeTap(onBus: 0)
      microphone = false
    }
  }
  func enqueue(_ id: String, _ encoded: String) throws {
    guard let player, let data = Data(base64Encoded: encoded), data.count % 2 == 0,
      data.count <= 192000
    else { throw DwellioError.invalid("Invalid voice audio packet.") }
    try check(queued < 180, "Audio playback fell behind. Reconnect on a steadier network.")
    let frames = AVAudioFrameCount(data.count / 2)
    guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
      let channel = buffer.floatChannelData?[0]
    else { return }
    data.withUnsafeBytes { raw in
      for i in 0..<Int(frames) {
        let bits = UInt16(raw[i * 2]) | UInt16(raw[i * 2 + 1]) << 8
        channel[i] = Float(Int16(bitPattern: bits)) / 32768
      }
    }
    buffer.frameLength = frames
    if !starts.contains(where: { $0.0 == id }) { starts.append((id, outputFrames)) }
    durations[id, default: 0] += Int64(frames)
    outputFrames += Int64(frames)
    queued += 1
    let current = generation
    player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
      Task { @MainActor in
        if let self, self.generation == current { self.queued = max(0, self.queued - 1) }
      }
    }
  }
  func interrupt() -> (String?, Int) {
    var head: Int64 = 0
    if let player, let time = player.lastRenderTime,
      let position = player.playerTime(forNodeTime: time)
    {
      head = position.sampleTime
    }
    let item = starts.last(where: { $0.1 <= head })
    let ms = item.map { max(0, Int(min(head - $0.1, durations[$0.0] ?? 0) * 1000 / 24000)) } ?? 0
    generation += 1
    player?.stop()
    player?.reset()
    player?.play()
    queued = 0
    outputFrames = 0
    starts.removeAll()
    durations.removeAll()
    return (item?.0, ms)
  }
  func close() {
    let wasActive = engine != nil
    stopMicrophone()
    generation += 1
    player?.stop()
    engine?.stop()
    player = nil
    engine = nil
    queued = 0
    outputFrames = 0
    starts.removeAll()
    durations.removeAll()
    if wasActive {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }
}

@MainActor final class LiveConversationController: ObservableObject {
  @Published var connected = false
  @Published var connecting = false
  @Published var voice = false
  @Published var muted = false
  @Published var status = "Ready"
  @Published var error: String?
  @Published var turns = [ChatTurn]()
  @Published var proposals = [VoiceProposal]()
  @Published var decisions = [String: String]()
  private let store: AppStore
  let projectID: String
  private let audio = NativeVoiceAudio()
  private var session: URLSession?
  private var socket: URLSessionWebSocketTask?
  private var receiver: Task<Void, Never>?
  private var timeout: Task<Void, Never>?
  private var conversation = Conversation()
  private var generation = 0
  private var versionSent = ""
  private var pending = 0
  init(_ store: AppStore, _ projectID: String) {
    self.store = store
    self.projectID = projectID
  }
  func start(_ language: String, _ useVoice: Bool) throws {
    guard !connected && !connecting else { return }
    let config = try store.state.service.validated()
    try check(config.enabled, "Enable your optional AI processor in Settings first.")
    guard let project = store.project(projectID) else {
      throw DwellioError.invalid("Room unavailable.")
    }
    try check(
      (project.conversations ?? []).count < 20,
      "Export and remove an older conversation before starting another.")
    try check(voiceLanguages.contains { $0.0 == language }, "Choose a supported language.")
    var url = URLComponents(string: config.url)!
    url.scheme = url.scheme == "https" ? "wss" : "ws"
    url.path += "/api/realtime"
    var request = URLRequest(url: url.url!)
    request.setValue("Bearer " + config.token, forHTTPHeaderField: "Authorization")
    request.timeoutInterval = 20
    let settings = URLSessionConfiguration.ephemeral
    settings.timeoutIntervalForRequest = 20
    settings.timeoutIntervalForResource = 660
    settings.urlCache = nil
    let session = URLSession(configuration: settings)
    let socket = session.webSocketTask(with: request)
    socket.maximumMessageSize = 2 * 1024 * 1024
    self.session = session
    self.socket = socket
    conversation = Conversation(language: language)
    turns = []
    proposals = []
    decisions = [:]
    error = nil
    connected = false
    connecting = true
    voice = useVoice
    muted = false
    status = "Connecting…"
    pending = 0
    generation += 1
    let current = generation
    versionSent = project.current.id
    socket.resume()
    receiver = Task { [weak self] in
      guard let self else { return }
      do {
        let version = try JSONSerialization.jsonObject(with: JSONEncoder().encode(project.current))
        try await self.sendNow(
          ["type": "dwellio.start", "language": language, "voice": useVoice, "version": version],
          socket)
        while !Task.isCancelled && self.generation == current {
          let message = try await socket.receive()
          let data: Data
          switch message {
          case .string(let text): data = Data(text.utf8)
          case .data(let bytes): data = bytes
          @unknown default: continue
          }
          guard let event = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DwellioError.invalid("Invalid conversation event.")
          }
          if self.generation == current { try self.handle(event) }
        }
      } catch {
        if self.generation == current {
          self.fail(
            "Conversation disconnected. Check your processor, access code, Realtime access and network. Your transcript stays here."
          )
        }
      }
    }
    timeout = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 25_000_000_000)
      if !Task.isCancelled, let self, self.generation == current, self.connecting {
        self.fail("The processor did not become ready. Check its Realtime model and network.")
      }
    }
  }
  private func sendNow(_ event: [String: Any], _ socket: URLSessionWebSocketTask) async throws {
    let data = try JSONSerialization.data(withJSONObject: event)
    try await socket.send(.string(String(decoding: data, as: UTF8.self)))
  }
  private func send(_ event: [String: Any]) {
    guard let socket else { return }
    if pending >= 64 {
      fail("The network fell behind. Reconnect when the connection is steadier.")
      return
    }
    pending += 1
    let current = generation
    Task { [weak self] in
      guard let self else { return }
      do {
        try await self.sendNow(event, socket)
        if self.generation == current { self.pending = max(0, self.pending - 1) }
      } catch {
        if self.generation == current {
          self.fail("The connection closed. Your transcript is kept locally.")
        }
      }
    }
  }
  private func handle(_ event: [String: Any]) throws {
    func string(_ key: String) -> String { event[key] as? String ?? "" }
    switch string("type") {
    case "dwellio.ready":
      connecting = false
      connected = true
      timeout?.cancel()
      status = voice ? "Listening" : "Connected"
      if voice {
        try audio.startPlayback()
        do { try startMic() } catch {
          muted = true
          self.error = error.localizedDescription
        }
      }
    case "dwellio.status": status = string("status")
    case "dwellio.user_transcript":
      try turn(string("id"), "user", string("text"), append: false, complete: true)
    case "dwellio.assistant_delta":
      try turn(string("id"), "assistant", string("delta"), append: true, complete: false)
    case "dwellio.assistant_done":
      try turn(string("id"), "assistant", string("text"), append: false, complete: true)
    case "dwellio.audio": try audio.enqueue(string("id"), string("audio"))
    case "dwellio.interrupted": interrupt()
    case "dwellio.proposal":
      if let value = event["proposal"] {
        let proposal = try JSONDecoder().decode(
          VoiceProposal.self, from: JSONSerialization.data(withJSONObject: value))
        if !proposals.contains(where: { $0.id == proposal.id }) {
          proposals = Array((proposals + [proposal]).suffix(30))
        }
      }
    case "dwellio.notice": error = string("message")
    case "dwellio.error": fail(string("message"))
    case "dwellio.closed": stop()
    default: break
    }
  }
  private func startMic() throws {
    let current = generation
    try audio.startMicrophone(
      { [weak self] bytes in
        Task { @MainActor in
          guard let self, self.generation == current, self.connected, !self.muted else { return }
          self.send(["type": "dwellio.audio", "audio": bytes.base64EncodedString()])
        }
      },
      { [weak self] message in
        Task { @MainActor in
          guard let self, self.generation == current else { return }
          self.audio.stopMicrophone()
          self.muted = true
          self.error = message
        }
      })
  }
  private func turn(_ id: String, _ role: String, _ text: String, append: Bool, complete: Bool)
    throws
  {
    if let at = turns.firstIndex(where: { $0.id == id }) {
      turns[at].text = String(((append ? turns[at].text : "") + text).prefix(6000))
    } else {
      try check(turns.count < 200, "Transcript limit reached. Start a new conversation.")
      turns.append(ChatTurn(id: id, role: role, text: String(text.prefix(6000))))
    }
    if complete { persist() }
  }
  private func persist() {
    guard !turns.isEmpty else { return }
    conversation.turns = turns
    do { try store.saveConversation(projectID, conversation) } catch {
      self.error = "Transcript could not be saved: " + error.localizedDescription
    }
  }
  func sendText(_ text: String) -> Bool {
    guard
      connected && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && text.count <= 6000
    else { return false }
    guard !["Thinking", "Replying"].contains(status) else {
      error = "Wait for this reply or interrupt it before sending another message."
      return false
    }
    send(["type": "dwellio.text", "text": text])
    status = "Thinking"
    return true
  }

  func toggleMute() {
    guard voice && connected else { return }
    do {
      if muted {
        try startMic()
        muted = false
      } else {
        audio.stopMicrophone()
        muted = true
        send(["type": "dwellio.mute"])
      }
    } catch { self.error = error.localizedDescription }
  }
  func interrupt() {
    let position = audio.interrupt()
    if connected {
      var event: [String: Any] = ["type": "dwellio.interrupt", "playedMs": position.1]
      if let id = position.0 { event["itemId"] = id }
      send(event)
    }
  }
  func apply(_ proposal: VoiceProposal) {
    guard decisions[proposal.id] == nil else { return }
    do {
      try store.applyProposal(projectID, proposal)
      decisions[proposal.id] = "Applied locally"
      refreshContext()
    } catch { self.error = error.localizedDescription }
  }
  func dismiss(_ proposal: VoiceProposal) { decisions[proposal.id] = "Dismissed" }
  func refreshContext() {
    guard connected, let version = store.project(projectID)?.current, version.id != versionSent
    else { return }
    do {
      let value = try JSONSerialization.jsonObject(with: JSONEncoder().encode(version))
      versionSent = version.id
      send(["type": "dwellio.context", "version": value])
    } catch { self.error = error.localizedDescription }
  }
  private func fail(_ message: String) {
    error = message
    stop()
  }
  func stop() {
    guard socket != nil || connecting || connected else { return }
    // Closing the WebSocket also cancels upstream generation on the processor.
    generation += 1
    receiver?.cancel()
    timeout?.cancel()
    socket?.cancel(with: .normalClosure, reason: nil)
    socket = nil
    session?.invalidateAndCancel()
    session = nil
    audio.close()
    persist()
    connecting = false
    connected = false
    pending = 0
    status = "Ended · transcript on this device"
  }
}
