import {
  base64,
  check,
  decode64,
  imagePrompt,
  type Json,
  observations,
  observationSchema,
} from "./core.ts";
import { photo } from "./images.ts";
import type { Ledger } from "./store.ts";
export interface Settings {
  refreshPrices?: boolean;
  key: string;
  imageModel: string;
  textModel: string;
  realtimeModel: string;
  transcriptionModel: string;
  code: string;
  dailyImages: number;
  dailyVoice: number;
}
export async function render(
  id: string,
  owner: string,
  b: Json,
  input: { bytes: Uint8Array; mime: string },
  settings: Settings,
  store: Ledger,
): Promise<void> {
  const abort = new AbortController(),
    timer = setTimeout(() => abort.abort(), 125000);
  const headers = {
    Authorization: "Bearer " + settings.key,
    "Content-Type": "application/json",
  };
  try {
    const analysis = await fetch("https://api.openai.com/v1/responses", {
      method: "POST",
      headers,
      redirect: "error",
      signal: abort.signal,
      body: JSON.stringify({
        model: settings.textModel,
        store: false,
        max_output_tokens: 1800,
        input: [{
          role: "user",
          content: [{
            type: "input_text",
            text:
              "Describe visible room architecture, existing furniture, lighting and obstacles. State uncertainties explicitly. Never infer exact measurements, hidden structure, product identities or personal information. Keep observations short.",
          }, {
            type: "input_image",
            image_url: "data:" + input.mime + ";base64," + base64(input.bytes),
          }],
        }],
        text: {
          format: {
            type: "json_schema",
            name: "room_observations",
            strict: true,
            schema: observationSchema,
          },
        },
      }),
    });
    check(analysis.ok, "Room analysis did not finish.");
    const response = await analysis.json();
    check(response.status === "completed", "Room analysis was incomplete.");
    const text = response.output.filter((o: Json) => o.type === "message")
      .flatMap((o: Json) => o.content).filter((p: Json) =>
        p.type === "output_text"
      ).map((p: Json) => p.text).join("");
    const notes = observations(JSON.parse(text));
    const form = new FormData();
    form.set("model", settings.imageModel);
    form.set("quality", "medium");
    form.set("size", "1024x1024");
    form.set("output_format", "jpeg");
    form.set(
      "prompt",
      imagePrompt(b) + "\nUnverified visual observations:\n" +
        JSON.stringify(notes),
    );
    form.set(
      "image",
      new Blob([input.bytes as Uint8Array<ArrayBuffer>], { type: input.mime }),
      "room." +
        (input.mime === "image/jpeg"
          ? "jpg"
          : input.mime === "image/png"
          ? "png"
          : "webp"),
    );
    const generated = await fetch("https://api.openai.com/v1/images/edits", {
      method: "POST",
      headers: { Authorization: headers.Authorization },
      body: form,
      redirect: "error",
      signal: abort.signal,
    });
    check(generated.ok, "The AI image did not finish.");
    const result = await generated.json();
    check(Array.isArray(result.data) && result.data.length === 1);
    const output = photo(decode64(result.data[0].b64_json));
    check(output.mime === "image/jpeg");
    const message =
      "AI illustration: verify appearance, placement and fit.\n\nPhoto observations (unverified):\n" +
      Object.entries(notes).map(([k, v]) =>
        k + ": " + (v as string[]).join("; ")
      ).join("\n");
    await store.update(id, owner, {
      status: "COMPLETED",
      result_base64: base64(output.bytes),
      notes: message.slice(0, 9800),
    });
  } catch {
    // A provider call may already have been billed. This ID is never re-run.
    await store.update(id, owner, {
      status: "FAILED",
      error:
        "The AI preview could not finish. Your previous design is safe. Check provider usage before requesting a new preview.",
    }).catch(() => {});
  } finally {
    clearTimeout(timer);
  }
}
