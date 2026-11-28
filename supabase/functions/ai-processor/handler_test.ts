import {
  base64,
  brief,
  decode64,
  type Json,
  proposal,
  sessionConfig,
  sha256,
  start,
  version,
} from "./core.ts";
import { photo } from "./images.ts";
import { makeHandler } from "./handler.ts";
import { offers } from "./offers.ts";
import type { Settings } from "./preview.ts";
import type { Ledger } from "./store.ts";
const settings: Settings = {
  key: "test-provider",
  code: "test-service-code-with-more-than-32-characters",
  imageModel: "test-image",
  textModel: "test-text",
  realtimeModel: "test-realtime",
  transcriptionModel: "test-transcription",
  dailyImages: 5,
  dailyVoice: 20,
  refreshPrices: false,
};
const id = "11111111-1111-4111-8111-111111111111",
  project = "22222222-2222-4222-8222-222222222222";
const catalog = [{
  id: "US-123",
  name: "Chair",
  country: "US",
  category: "chair",
  retailer: "IKEA",
  price: 100,
  currency: "USD",
  url: "https://www.ikea.com/us/en/p/chair-123/",
  checkedAt: "2026-11-28",
}, {
  id: "IN-456",
  name: "Chair India",
  country: "IN",
  category: "chair",
  retailer: "IKEA",
  price: 5000,
  currency: "INR",
  url: "https://www.ikea.com/in/en/p/chair-456/",
  checkedAt: "2026-11-28",
}];
function assert(ok: unknown, message = "Assertion failed"): asserts ok {
  if (!ok) throw new Error(message);
}
function equal(a: unknown, b: unknown) {
  assert(JSON.stringify(a) === JSON.stringify(b));
}
function throws(action: () => unknown) {
  let did = false;
  try {
    action();
  } catch {
    did = true;
  }
  assert(did, "Expected rejection");
}
function room(): Json {
  return {
    id,
    spec: {
      name: "Test room",
      type: "Living room",
      style: "Japandi",
      country: "US",
      width: 4000,
      length: 3500,
      height: 2600,
      budget: 1500,
    },
    items: [],
  };
}
function testStore() {
  const rows = new Map<string, Json>();
  let claims = 0;
  const work: Promise<unknown>[] = [];
  const store: Ledger = {
    async rpc(name: string, body: any) {
      if (name === "ai_claim_preview") {
        claims++;
        const old = rows.get(body.job_id);
        if (old) {
          if (old.owner_hash !== body.owner) return { error: "not_found" };
          if (old.digest !== body.request_digest) return { error: "conflict" };
          return { start: false, status: old.status };
        }
        rows.set(body.job_id, {
          id: body.job_id,
          owner_hash: body.owner,
          digest: body.request_digest,
          status: "RUNNING",
          created_at: new Date().toISOString(),
        });
        return { start: true, status: "RUNNING" };
      }
      return true;
    },
    async get(id: string, owner: string) {
      const row = rows.get(id);
      return row?.owner_hash === owner ? row : undefined;
    },
    async update(id: string, owner: string, values: Json) {
      const row = rows.get(id);
      if (row?.owner_hash === owner && row.status === "RUNNING") {
        Object.assign(row, values);
      }
    },
    async closeVoice() {},
  };
  return {
    rows,
    work,
    handler: makeHandler(settings, store, catalog, {
      waitUntil: (p) => {
        work.push(p);
      },
    }),
    claims: () => claims,
  };
}
function request(path: string, options: RequestInit = {}, authorized = true) {
  const headers = new Headers(options.headers);
  if (authorized) headers.set("Authorization", "Bearer " + settings.code);
  return new Request(
    "https://test.supabase.co/functions/v1/ai-processor" + path,
    { ...options, headers },
  );
}
function upload(bytes: Uint8Array, spec = room()): Request {
  const form = new FormData();
  form.set("payload", JSON.stringify({ projectId: project, version: spec }));
  form.set("idempotencyKey", id);
  form.set(
    "image",
    new Blob([bytes.slice().buffer], { type: "image/jpeg" }),
    "room.jpg",
  );
  return request("/api/generate", { method: "POST", body: form });
}
const fixture = () =>
  Deno.readFile(new URL("./fixtures/room.jpg", import.meta.url));

Deno.test("retailer refresh accepts only the exact SKU/currency and sends no credentials", async () => {
  const original = globalThis.fetch;
  const p = {
    ...catalog[0],
    id: "US-999",
    url: "https://www.ikea.com/us/en/p/test-999/",
  };
  globalThis.fetch = async (input, init) => {
    const req = new Request(input, init);
    equal(req.url, p.url);
    assert(!req.headers.has("Authorization"));
    return new Response(
      '<script type="application/ld+json">' +
        JSON.stringify({
          "@type": "Product",
          sku: "999",
          offers: {
            price: "75.50",
            priceCurrency: "USD",
            availability: "https://schema.org/InStock",
          },
        }) + "</script>",
    );
  };
  try {
    const result = await offers(p, [p]);
    equal(result.offers[0].price, 75.5);
    equal(result.offers[0].source, "retailer_live");
    equal(result.checkoutTotalVerified, false);
  } finally {
    globalThis.fetch = original;
  }
});
Deno.test("wrong retailer SKU or currency cannot override a catalog price", async () => {
  const original = globalThis.fetch;
  try {
    for (
      const [n, sku, currency] of [["881", "different", "USD"], [
        "882",
        "882",
        "INR",
      ]]
    ) {
      const p = {
        ...catalog[0],
        id: "US-" + n,
        url: "https://www.ikea.com/us/en/p/test-" + n + "/",
      };
      globalThis.fetch = async () =>
        new Response(
          '<script type="application/ld+json">' +
            JSON.stringify({
              "@type": "Product",
              sku,
              offers: { price: 1, priceCurrency: currency },
            }) + "</script>",
        );
      const result = await offers(p, [p]);
      equal(result.offers[0].price, 100);
      equal(result.offers[0].source, "catalog_snapshot");
    }
  } finally {
    globalThis.fetch = original;
  }
});

Deno.test("scanned outline is bounded and drops unknown point fields", () => {
  const v = room();
  v.spec.outline = [{ x: 0, z: 0, secret: "drop" }, { x: 1000, z: 0 }, {
    x: 1000,
    z: 1000,
  }, { x: 0, z: 1000 }];
  v.spec.scanEstimated = true;
  const safe = brief({ projectId: project, version: v });
  equal(safe.version.spec.outline.length, 4);
  equal(safe.version.spec.scanEstimated, true);
  assert(!JSON.stringify(safe).includes("secret"));
  v.spec.outline[0].x = -1;
  let rejected = false;
  try {
    brief({ projectId: project, version: v });
  } catch {
    rejected = true;
  }
  assert(rejected);
});

Deno.test("room validation drops account address, local photo and other unknown fields", () => {
  const v = room();
  v.spec.photo = "private-local-photo.jpg";
  v.spec.postalCode = "90210";
  v.spec.address_line1 = "Private street";
  v.owner = "private-user";
  const data = JSON.stringify(brief({ projectId: project, version: v }));
  assert(
    !data.includes("private") && !data.includes("90210") &&
      !data.includes("Private street"),
  );
});
Deno.test("invalid geometry, country, style and duplicate item IDs are rejected", () => {
  for (
    const [key, value] of [
      ["width", -1],
      ["height", Infinity],
      ["country", "CA"],
      ["style", "invented"],
      ["name", "x".repeat(121)],
    ]
  ) {
    const v = room();
    v.spec[key as string] = value;
    throws(() => version(v));
  }
  const v = room(),
    item = {
      id: "existing",
      name: "Chair",
      category: "chair",
      width: 500,
      depth: 500,
      height: 800,
      x: 0,
      z: 0,
    };
  v.items = [item, item];
  throws(() => version(v));
});
Deno.test("room proposals reject stale state, locked items, wrong countries and invalid budgets", () => {
  const v = room();
  v.items = [{
    id: "existing",
    name: "Chair",
    category: "chair",
    width: 500,
    depth: 500,
    height: 800,
    x: 0,
    z: 0,
    locked: true,
  }];
  const current = start({ version: v });
  for (
    const p of [{ baseVersionId: project, action: "undo" }, {
      baseVersionId: id,
      action: "move_item",
      itemId: "existing",
      xCm: 2,
      zCm: 3,
    }, {
      baseVersionId: id,
      action: "replace_item",
      itemId: "existing",
      productId: "IN-456",
    }, { baseVersionId: id, action: "set_budget", budget: -1 }]
  ) throws(() => proposal(p, current, catalog));
  equal(
    proposal(
      { baseVersionId: id, action: "set_budget", budget: 2500 },
      current,
      catalog,
    ).budget,
    2500,
  );
});
Deno.test("Realtime configuration supports Unicode language preferences and bounded reviewed tools", () => {
  const c = sessionConfig(
    start({ version: room(), voice: false, language: "te" }),
    "test-model",
    "test-asr",
  );
  equal(c.session.output_modalities, ["text"]);
  equal(c.session.audio.input.transcription.language, "te");
  equal(c.session.audio.input.format, { type: "audio/pcm", rate: 24000 });
  equal(c.session.max_output_tokens, 900);
  assert(c.session.tools.some((t: Json) => t.name === "propose_room_change"));
  throws(() => start({ version: room(), language: "fake" }));
});
Deno.test("JPEG metadata is removed while the valid image payload is retained", async () => {
  const raw = await fixture(),
    tag = new TextEncoder().encode("Exif\0GPS private address"),
    segment = new Uint8Array(tag.length + 4);
  segment.set([255, 225, (tag.length + 2) >> 8, (tag.length + 2) & 255]);
  segment.set(tag, 4);
  const marked = new Uint8Array(raw.length + segment.length);
  marked.set(raw.subarray(0, 2));
  marked.set(segment, 2);
  marked.set(raw.subarray(2), 2 + segment.length);
  const clean = photo(marked);
  equal(clean.mime, "image/jpeg");
  assert(
    !new TextDecoder().decode(clean.bytes).includes("GPS private address"),
  );
  equal([...clean.bytes], [...photo(raw).bytes]);
});
Deno.test("invalid images, trailing metadata and decompression-bomb dimensions are rejected", async () => {
  throws(() => photo(new TextEncoder().encode("not a photo")));
  const raw = await fixture();
  const trailing = new Uint8Array(raw.length + 8);
  trailing.set(raw);
  throws(() => photo(trailing));
  const copy = raw.slice();
  let found = false;
  for (let i = 2; i < copy.length - 8; i++) {
    if (copy[i] === 255 && copy[i + 1] === 192) {
      copy[i + 5] = 255;
      copy[i + 6] = 255;
      copy[i + 7] = 255;
      copy[i + 8] = 255;
      found = true;
      break;
    }
  }
  assert(found);
  throws(() => photo(copy));
});
Deno.test("health is public but processing and session checks require the private service code", async () => {
  const t = testStore();
  equal((await t.handler(request("/health", {}, false))).status, 200);
  equal((await t.handler(request("/api/session", {}, false))).status, 401);
  equal(
    (await t.handler(
      request("/api/generate", { method: "POST", body: "x" }, false),
    )).status,
    401,
  );
  const response = await t.handler(request("/api/session"));
  equal(response.status, 200);
  equal((await response.json()).voiceSessionSeconds, 120);
  equal(t.claims(), 0);
});
Deno.test("country recommendations support the function base path and unsupported-country empty state", async () => {
  const t = testStore();
  const response = await t.handler(
    request("/api/recommendations?country=US&postal=90210", {}, false),
  );
  const data = await response.json();
  equal(data.items.map((i: Json) => i.productId), ["US-123"]);
  assert(data.items.every((i: Json) => i.deliveryStatus === "unconfirmed"));
  equal(
    (await (await t.handler(
      request("/api/recommendations?country=CA", {}, false),
    )).json()).items,
    [],
  );
});
Deno.test("offers retain exact country, currency and item-price caveats", async () => {
  const t = testStore(),
    response = await t.handler(
      request("/api/offers/US-123?country=US", {}, false),
    ),
    data = await response.json();
  equal(data.productKey, "IKEA:123");
  equal(data.offers[0].currency, "USD");
  equal(data.offers[0].source, "catalog_snapshot");
  equal(data.checkoutTotalVerified, false);
  equal(
    (await t.handler(request("/api/offers/US-123?country=IN", {}, false)))
      .status,
    404,
  );
});
Deno.test("another service owner cannot retrieve an existing result", async () => {
  const t = testStore();
  t.rows.set(id, {
    id,
    owner_hash: "f".repeat(64),
    status: "COMPLETED",
    created_at: new Date().toISOString(),
    result_base64: "private",
  });
  equal((await t.handler(request("/api/generate/" + id))).status, 404);
  equal(
    (await t.handler(request("/api/generate/" + id + "/image"))).status,
    404,
  );
});
Deno.test("invalid uploads never claim quota or call the provider", async () => {
  const t = testStore();
  equal((await t.handler(upload(new Uint8Array([1, 2, 3])))).status, 422);
  equal(t.claims(), 0);
  equal(t.work.length, 0);
});
Deno.test("one valid preview, safe download and idempotent replay make exactly two provider calls", async () => {
  const t = testStore(), original = globalThis.fetch, calls: Request[] = [];
  const image = await fixture();
  globalThis.fetch = async (input, init) => {
    const req = new Request(input, init);
    calls.push(req);
    assert(new URL(req.url).hostname === "api.openai.com");
    equal(req.headers.get("Authorization"), "Bearer test-provider");
    if (req.url.endsWith("/responses")) {
      const data = await req.json();
      equal(data.store, false);
      return Response.json({
        status: "completed",
        output: [{
          type: "message",
          content: [{
            type: "output_text",
            text: JSON.stringify({
              architecture: [],
              existingFurniture: [],
              lighting: [],
              obstacles: [],
              uncertainties: ["Synthetic input"],
            }),
          }],
        }],
      });
    }
    equal(req.url, "https://api.openai.com/v1/images/edits");
    const form = await req.formData();
    equal(form.get("output_format"), "jpeg");
    return Response.json({ data: [{ b64_json: base64(image) }] });
  };
  try {
    equal((await t.handler(upload(image))).status, 202);
    await Promise.all(t.work);
    equal(t.rows.get(id)!.status, "COMPLETED");
    equal(calls.length, 2);
    equal((await t.handler(upload(image))).status, 202);
    equal(calls.length, 2);
    const changed = room();
    changed.spec.budget = 2000;
    equal((await t.handler(upload(image, changed))).status, 409);
    equal(calls.length, 2);
    const response = await t.handler(request("/api/generate/" + id + "/image"));
    equal(response.status, 200);
    equal(response.headers.get("Cache-Control"), "no-store");
    equal(response.headers.get("Content-Type"), "image/jpeg");
    assert((await response.arrayBuffer()).byteLength > 0);
  } finally {
    globalThis.fetch = original;
  }
});
Deno.test("expired results cannot be downloaded even before scheduled cleanup runs", async () => {
  const t = testStore();
  t.rows.set(id, {
    id,
    owner_hash: await sha256(settings.code),
    status: "COMPLETED",
    created_at: new Date(Date.now() - 1801000).toISOString(),
    result_base64: base64(await fixture()),
    notes: "private observations",
  });
  const status = await (await t.handler(request("/api/generate/" + id))).json();
  equal(status.status, "FAILED");
  equal(status.notes, null);
  equal(
    (await t.handler(request("/api/generate/" + id + "/image"))).status,
    409,
  );
});
