import {
  check,
  decode64,
  instructions,
  type Json,
  MAX_PACKET,
  proposal,
  sessionConfig,
  start,
} from "./core.ts";
import type { Settings } from "./preview.ts";
import type { Ledger } from "./store.ts";
export interface Background {
  waitUntil(work: Promise<unknown>): void;
}

export function realtime(
  request: Request,
  owner: string,
  settings: Settings,
  store: Ledger,
  catalog: Json[],
  runtime: Background,
): Response {
  const { socket, response } = Deno.upgradeWebSocket(request);
  let upstream: WebSocket | undefined,
    current: Json | undefined,
    ready = false,
    closing = false,
    claimed = false;
  let active = false,
    continueAfterTool = false,
    toolCalls = 0,
    proposals = 0,
    audioBytes = 0,
    lastText = 0;
  const id = crypto.randomUUID(),
    frames = new Map<string, number>(),
    deadline = Date.now() + 120000;
  let resolveClosed!: () => void;
  const closed = new Promise<void>((resolve) => {
    resolveClosed = resolve;
  });
  runtime.waitUntil(closed);
  const timers: ReturnType<typeof setTimeout>[] = [];
  const emit = (type: string, fields: Json = {}) => {
    if (socket.readyState === WebSocket.OPEN) {
      socket.send(JSON.stringify({ type, ...fields }));
    }
  };
  const send = (event: Json) => {
    check(
      upstream?.readyState === WebSocket.OPEN,
      "The conversation is not connected.",
    );
    upstream.send(JSON.stringify(event));
  };
  const finish = async () => {
    if (closing) return;
    closing = true;
    for (const timer of timers) clearTimeout(timer);
    try {
      upstream?.close(1000);
    } catch { /* already closed */ }
    emit("dwellio.closed");
    try {
      socket.close(1000);
    } catch { /* already closed */ }
    if (claimed) await store.closeVoice(id, owner).catch(() => {});
    resolveClosed();
  };
  const fail = (
    message =
      "Could not continue the conversation. Check the network and try a new session.",
  ) => {
    if (!closing) emit("dwellio.error", { message });
    void finish();
  };
  timers.push(setTimeout(() => {
    emit("dwellio.notice", {
      message:
        "This cloud test session has reached its two-minute limit. Your transcript stays on the phone. Start another session when ready.",
    });
    void finish();
  }, 120000));
  const first = setTimeout(() => fail("Start the conversation first."), 15000);
  timers.push(first);
  let phoneQueue = Promise.resolve(), providerQueue = Promise.resolve();
  async function fromPhone(raw: unknown) {
    check(
      typeof raw === "string" && raw.length <= MAX_PACKET &&
        new TextEncoder().encode(raw).length <= MAX_PACKET,
      "Conversation message is too large.",
    );
    const e = JSON.parse(raw);
    check(e && typeof e === "object");
    if (e.type === "dwellio.stop") {
      await finish();
      return;
    }
    if (!current) {
      check(e.type === "dwellio.start", "Start the conversation first.");
      current = start(e);
      clearTimeout(first);
      claimed = await store.rpc("ai_claim_voice", {
        session_id: id,
        owner,
        daily_limit: settings.dailyVoice,
      });
      check(
        claimed,
        "Conversation quota reached or two sessions are already active. Try again later.",
      );
      // These authentication protocols exist only on the server-to-provider hop.
      // Never copy them onto the phone's socket or a response body.
      upstream = new WebSocket(
        "wss://api.openai.com/v1/realtime?model=" +
          encodeURIComponent(settings.realtimeModel),
        ["realtime", "openai-insecure-api-key." + settings.key],
      );
      const handshake = setTimeout(
        () => fail("The AI conversation did not connect. Try a new session."),
        15000,
      );
      timers.push(handshake);
      upstream.onopen = () =>
        send(
          sessionConfig(
            current!,
            settings.realtimeModel,
            settings.transcriptionModel,
          ),
        );
      upstream.onmessage = (event) => {
        providerQueue = providerQueue.then(async () => {
          if (closing) return;
          const text = typeof event.data === "string"
            ? event.data
            : event.data instanceof Blob
            ? await event.data.text()
            : new TextDecoder().decode(event.data);
          check(text.length <= 2 * 1024 * 1024, "AI response was too large.");
          await fromProvider(JSON.parse(text));
          if (ready) clearTimeout(handshake);
        }).catch(() => fail());
      };
      upstream.onerror = () =>
        fail("The AI conversation connection failed. Try a new session.");
      upstream.onclose = () => {
        if (!closing) {
          fail(
            "The AI conversation ended. Your transcript stays on the phone.",
          );
        }
      };
      return;
    }
    check(ready, "Wait for the conversation to connect.");
    if (e.type === "dwellio.audio") {
      check(current.voice, "This session is text only.");
      const pcm = decode64(e.audio);
      check(
        pcm.length > 0 && pcm.length <= 24000 && pcm.length % 2 === 0,
        "Invalid microphone packet.",
      );
      audioBytes += pcm.length;
      check(
        audioBytes <= 32 * 1024 * 1024,
        "Audio limit reached. Start another session.",
      );
      send({ type: "input_audio_buffer.append", audio: e.audio });
    } else if (e.type === "dwellio.text") {
      check(typeof e.text === "string");
      const text = e.text.trim();
      check(
        text.length > 0 && text.length <= 6000,
        "Enter a message up to 6,000 characters.",
      );
      if (active || Date.now() - lastText < 500) {
        emit("dwellio.notice", {
          message:
            "Wait for the current reply or interrupt it before sending another.",
        });
        return;
      }
      lastText = Date.now();
      const itemId = crypto.randomUUID().replaceAll("-", "");
      send({
        type: "conversation.item.create",
        item: {
          id: itemId,
          type: "message",
          role: "user",
          content: [{ type: "input_text", text }],
        },
      });
      emit("dwellio.user_transcript", { id: itemId, text });
      send({ type: "response.create" });
    } else if (e.type === "dwellio.interrupt") {
      if (active) send({ type: "response.cancel" });
      const played = e.playedMs ?? 0;
      if (
        frames.has(e.itemId) && typeof played === "number" &&
        Number.isFinite(played) && played >= 0 && played <= 600000
      ) {
        send({
          type: "conversation.item.truncate",
          item_id: e.itemId,
          content_index: 0,
          audio_end_ms: Math.min(
            Math.floor(played),
            Math.floor(frames.get(e.itemId)! * 1000 / 24000),
          ),
        });
      }
    } else if (e.type === "dwellio.mute") {
      send({ type: "input_audio_buffer.clear" });
    } else if (e.type === "dwellio.context") {
      current = start({
        language: current.language,
        voice: current.voice,
        version: e.version,
      });
      send({
        type: "session.update",
        session: { type: "realtime", instructions: instructions(current) },
      });
    } else throw new Error("Unsupported conversation event.");
  }
  async function fromProvider(e: Json) {
    if (e.type === "session.updated" && !ready) {
      ready = true;
      emit("dwellio.ready", {
        sessionId: id,
        language: current!.language,
        voice: current!.voice,
        sessionSeconds: Math.max(1, Math.floor((deadline - Date.now()) / 1000)),
      });
    } else if (e.type === "response.created") {
      active = true;
      emit("dwellio.status", { status: "Replying" });
    } else if (e.type === "input_audio_buffer.speech_started") {
      emit("dwellio.interrupted");
      emit("dwellio.status", { status: "Listening" });
    } else if (e.type === "input_audio_buffer.speech_stopped") {
      emit("dwellio.status", { status: "Thinking" });
    } else if (
      e.type === "conversation.item.input_audio_transcription.completed"
    ) {
      emit("dwellio.user_transcript", {
        id: e.item_id,
        text: String(e.transcript ?? "").slice(0, 6000),
      });
    } else if (
      ["response.output_audio_transcript.delta", "response.output_text.delta"]
        .includes(e.type)
    ) {
      emit("dwellio.assistant_delta", {
        id: e.item_id,
        delta: String(e.delta ?? "").slice(0, 6000),
      });
    } else if (
      ["response.output_audio_transcript.done", "response.output_text.done"]
        .includes(e.type)
    ) {
      emit("dwellio.assistant_done", {
        id: e.item_id,
        text: String(e.transcript ?? e.text ?? "").slice(0, 6000),
      });
    } else if (e.type === "response.output_audio.delta") {
      check(typeof e.item_id === "string" && e.item_id.length <= 128);
      const pcm = decode64(e.delta);
      check(pcm.length % 2 === 0);
      frames.set(e.item_id, (frames.get(e.item_id) ?? 0) + pcm.length / 2);
      check(frames.size <= 200, "Conversation limit reached.");
      emit("dwellio.audio", { id: e.item_id, audio: e.delta });
    } else if (e.type === "response.function_call_arguments.done") {
      check(++toolCalls <= 40, "Conversation tool limit reached.");
      check(
        typeof e.call_id === "string" && e.call_id.length <= 128 &&
          typeof e.arguments === "string" && e.arguments.length <= MAX_PACKET,
      );
      const args = JSON.parse(e.arguments);
      let result: unknown = { status: "unsupported" };
      if (e.name === "room_status") result = current!.version;
      else if (e.name === "search_catalog") {
        const words = String(args.query ?? "").slice(0, 120).toLowerCase()
          .split(/\s+/).filter(Boolean);
        result = {
          recordedPrices: true,
          country: current!.version.spec.country,
          products: catalog.filter((c) =>
            c.country === current!.version.spec.country &&
            words.every((w) =>
              (c.name + " " + c.category).toLowerCase().includes(w)
            )
          ).slice(0, 8),
        };
      } else if (e.name === "propose_room_change") {
        try {
          check(proposals < 30);
          const p = proposal(args, current!, catalog);
          proposals++;
          emit("dwellio.proposal", { proposal: { id: e.call_id, ...p } });
          result = {
            status: "awaiting_user_review",
            message:
              "Nothing changed. The user must review and tap Apply on the phone.",
          };
        } catch {
          result = {
            status: "rejected",
            message:
              "Use valid current version, item and catalog identifiers. Nothing changed.",
          };
        }
      }
      send({
        type: "conversation.item.create",
        item: {
          type: "function_call_output",
          call_id: e.call_id,
          output: JSON.stringify(result),
        },
      });
      continueAfterTool = true;
    } else if (
      e.type === "conversation.item.input_audio_transcription.failed"
    ) {
      emit("dwellio.notice", {
        message:
          "Input transcription was unavailable. You can type or continue speaking.",
      });
    } else if (e.type === "response.done") {
      check(
        e.response?.status !== "failed",
        "The AI reply failed. Check provider quota and access.",
      );
      if (e.response?.status === "cancelled") continueAfterTool = false;
      active = false;
      if (continueAfterTool) {
        continueAfterTool = false;
        send({ type: "response.create" });
      } else {emit("dwellio.status", {
          status: current!.voice ? "Listening" : "Connected",
        });}
    } else if (
      e.type === "error" &&
      ![
        "response_cancel_not_active",
        "conversation_already_has_active_response",
      ].includes(e.error?.code)
    ) throw new Error("The AI conversation could not continue.");
  }
  socket.onmessage = (event) => {
    phoneQueue = phoneQueue.then(() =>
      closing ? undefined : fromPhone(event.data)
    ).catch((error) =>
      fail(
        error instanceof Error
          ? error.message.slice(0, 240)
          : "Check the conversation message.",
      )
    );
  };
  socket.onclose = () => {
    void finish();
  };
  socket.onerror = () => {
    void finish();
  };
  return response;
}
