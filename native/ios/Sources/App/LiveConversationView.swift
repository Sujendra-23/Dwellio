import AVFoundation
import SwiftUI

struct LiveConversationView: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.dismiss) var dismiss
  @Environment(\.scenePhase) var phase
  @StateObject var controller: LiveConversationController
  @State private var language = "auto"
  @State private var text = ""
  @State private var service = false
  @State private var history = false
  init(store: AppStore, projectID: String) {
    _controller = StateObject(wrappedValue: LiveConversationController(store, projectID))
  }
  var body: some View {
    NavigationStack {
      VStack(spacing: 12) {
        if !controller.connected && !controller.connecting {
          ScrollView {
            VStack(alignment: .leading, spacing: 12) {
              Text("Talk through your room").font(.title2.bold())
              Text(
                "Speak naturally, switch languages and interrupt a reply. Room edits appear below for your approval."
              ).foregroundStyle(.secondary)
              Picker("Conversation language", selection: $language) {
                ForEach(voiceLanguages, id: \.0) { Text($0.1).tag($0.0) }
              }
              Text(
                "Starting sends live microphone audio and room measurements to your processor and OpenAI. Text mode sends typed messages. No photos are sent. Usage may incur API charges. Audio is not recorded by Dwellio; transcripts save locally and are included in project exports."
              ).font(.caption).foregroundStyle(.secondary)
              HStack {
                Button("Start voice") { begin(true) }.buttonStyle(.borderedProminent)
                  .foregroundStyle(
                    Color.dwellioOnAccent)
                Button("Text only") { begin(false) }.buttonStyle(.bordered)
              }
              if !store.state.service.enabled {
                Button("Set up optional AI processor") { service = true }
              }
            }
          }.frame(maxHeight: 360)
        }
        HStack {
          Circle().fill(controller.connected ? Color.green : Color.secondary).frame(
            width: 8, height: 8
          ).accessibilityHidden(true)
          Text(controller.status).font(.callout)
          Spacer()
          if controller.connected || controller.connecting {
            Button("End", role: .destructive) { controller.stop() }.buttonStyle(.bordered)
          }
        }.accessibilityElement(children: .combine)
        if let error = controller.error {
          Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
        }
        if controller.connected && controller.voice {
          HStack {
            Button(controller.muted ? "Unmute" : "Mute") { controller.toggleMute() }.buttonStyle(
              .bordered)
            Button("Interrupt reply") { controller.interrupt() }.buttonStyle(.bordered)
          }
        }
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 12) {
            if controller.turns.isEmpty {
              Text(
                "Your conversation will appear here. Try “Help me make more space” in your preferred language."
              ).foregroundStyle(.secondary).padding(.vertical, 24)
            }
            ForEach(controller.turns) { turn in
              VStack(alignment: .leading, spacing: 4) {
                Text(turn.role == "user" ? "You" : "Dwellio AI").font(.caption.bold())
                  .foregroundStyle(Color.dwellio)
                Text(turn.text).textSelection(.enabled)
              }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 12))
            }
            ForEach(controller.proposals) { proposal in
              if let project = store.project(controller.projectID) {
                VStack(alignment: .leading, spacing: 10) {
                  Label("Review room change", systemImage: "slider.horizontal.3").font(.headline)
                  Text(proposal.description(project, store.catalog))
                  if let decision = controller.decisions[proposal.id] {
                    Text(decision).font(.caption).foregroundStyle(.secondary)
                  } else {
                    HStack {
                      Button("Apply") { controller.apply(proposal) }.buttonStyle(.borderedProminent)
                        .foregroundStyle(Color.dwellioOnAccent)
                      Button("Dismiss") { controller.dismiss(proposal) }.buttonStyle(.bordered)
                    }
                  }
                }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(
                  Color.dwellio.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
              }
            }
          }
        }
        if controller.connected {
          HStack(alignment: .bottom) {
            TextField("Message Dwellio", text: $text, axis: .vertical).lineLimit(1...4)
              .textFieldStyle(.roundedBorder).onChange(of: text) {
                if $0.count > 6000 { text = String($0.prefix(6000)) }
              }
            Button("Send") {
              if controller.sendText(text) { text = "" }
            }.buttonStyle(.borderedProminent).foregroundStyle(Color.dwellioOnAccent).disabled(
              text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
      }.padding(16).controlSize(.large).background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(
          "Live conversation"
        ).navigationBarTitleDisplayMode(.inline).toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Close") {
              controller.stop()
              dismiss()
            }
          }
          ToolbarItem(placement: .primaryAction) {
            Button {
              history = true
            } label: {
              Image(systemName: "clock.arrow.circlepath")
            }.accessibilityLabel("Saved conversations")
          }
        }
        .sheet(isPresented: $service) { ServiceForm() }
        .sheet(isPresented: $history) { ConversationHistory(projectID: controller.projectID) }
        .onChange(of: phase) { if $0 != .active { controller.stop() } }
        .onDisappear { controller.stop() }
    }
  }
  private func begin(_ voice: Bool) {
    controller.error = nil
    Task { @MainActor in
      if voice {
        let granted = await withCheckedContinuation { continuation in
          AVAudioSession.sharedInstance().requestRecordPermission {
            continuation.resume(returning: $0)
          }
        }
        guard granted else {
          controller.error = "Allow microphone access in Settings, or use Text only."
          return
        }
      }
      do { try controller.start(language, voice) } catch {
        controller.error = error.localizedDescription
      }
    }
  }
}

private struct ConversationHistory: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.dismiss) var dismiss
  let projectID: String
  @State private var deleting: Conversation?
  var body: some View {
    NavigationStack {
      List {
        let conversations = store.project(projectID)?.conversations ?? []
        if conversations.isEmpty {
          Text("No conversations saved yet. Completed turns are kept here on this device.")
            .foregroundStyle(.secondary)
        }
        ForEach(conversations.reversed()) { conversation in
          NavigationLink {
            List(conversation.turns) { turn in
              VStack(alignment: .leading, spacing: 6) {
                Text(turn.role == "user" ? "You" : "Dwellio AI").font(.caption.bold())
                Text(turn.text).textSelection(.enabled)
              }
            }
            .navigationTitle("Saved conversation").toolbar {
              Button("Copy transcript") {
                UIPasteboard.general.string = conversation.turns.map {
                  ($0.role == "user" ? "You: " : "Dwellio: ") + $0.text
                }.joined(separator: "\n\n")
              }
            }
          } label: {
            VStack(alignment: .leading) {
              Text(conversation.turns.first?.text ?? "Conversation").lineLimit(2)
              Text(
                "\(conversation.createdAt.prefix(16).replacingOccurrences(of: "T", with: " ")) · \(conversation.turns.count) turns"
              ).font(.caption).foregroundStyle(.secondary)
            }
          }.swipeActions { Button("Delete", role: .destructive) { deleting = conversation } }
        }
        Text("Project backups include these transcripts. No audio recordings are stored.").font(
          .caption
        ).foregroundStyle(.secondary)
      }.navigationTitle("On this device").toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
      .alert(
        "Delete this conversation?",
        isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
      ) {
        Button("Cancel", role: .cancel) { deleting = nil }
        Button("Delete", role: .destructive) {
          if let deleting { store.perform { try store.deleteConversation(projectID, deleting.id) } }
          deleting = nil
        }
      } message: {
        Text(
          "This removes the transcript from this device. Existing exported backups keep their copy."
        )
      }
    }
  }
}
