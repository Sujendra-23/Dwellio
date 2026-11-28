import catalog from "../../../assets/catalog.json" with { type: "json" };
import { makeHandler } from "./handler.ts";
import { Store } from "./store.ts";
import type { Settings } from "./preview.ts";
declare const EdgeRuntime: { waitUntil(work: Promise<unknown>): void };
const env = (name: string, fallback = "") =>
  Deno.env.get(name)?.trim() || fallback;
const integer = (name: string, fallback: number, max: number) => {
  const n = Number(env(name));
  return Number.isInteger(n) && n >= 1 ? Math.min(max, n) : fallback;
};
const settings: Settings = {
  key: env("OPENAI_API_KEY"),
  code: env("DWELLIO_SERVICE_TOKEN"),
  imageModel: env("OPENAI_IMAGE_MODEL", "gpt-image-2.6-flare"),
  textModel: env("OPENAI_TEXT_MODEL", "gpt-6.1-terra"),
  realtimeModel: env("OPENAI_REALTIME_MODEL", "gpt-realtime"),
  transcriptionModel: env(
    "OPENAI_REALTIME_TRANSCRIBE_MODEL",
    "gpt-4o-mini-transcribe",
  ),
  dailyImages: integer("DWELLIO_DAILY_GENERATIONS", 5, 20),
  dailyVoice: integer("DWELLIO_DAILY_VOICE_SESSIONS", 20, 100),
};
Deno.serve(
  makeHandler(
    settings,
    new Store(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY")),
    catalog,
    EdgeRuntime,
  ),
);
