import type { Json } from "./core.ts";
const cache = new Map<string, { at: number; value: Json }>();
export async function offers(
  product: Json,
  catalog: Json[],
  refresh = true,
): Promise<Json> {
  const key = product.productKey ??
    product.retailer + ":" + product.id.replace(/^(IN|US)-/, "");
  const cacheKey = product.country + ":" + product.id;
  if (refresh) {
    const old = cache.get(cacheKey);
    if (old && Date.now() - old.at < 900000) return old.value;
  }
  const rows = catalog.filter((c) =>
    (c.productKey ?? c.retailer + ":" + c.id.replace(/^(IN|US)-/, "")) ===
      key && c.country === product.country
  ).map((c) => ({
    productKey: key,
    country: c.country,
    currency: c.currency,
    retailer: c.retailer,
    url: c.url,
    checkedAt: c.checkedAt,
    source: "catalog_snapshot",
    stock: "unknown",
    delivery: "unknown",
    price: c.price,
  }));
  if (refresh) {
    const seen = new Set<string>();
    for (const row of rows) {
      try {
        const url = new URL(row.url);
        if (
          url.protocol !== "https:" || url.hostname !== "www.ikea.com" ||
          url.username || url.password || seen.has(row.url)
        ) continue;
        seen.add(row.url);
        const response = await fetch(row.url, {
          redirect: "error",
          signal: AbortSignal.timeout(8000),
        });
        if (!response.ok) continue;
        const reader = response.body?.getReader();
        if (!reader) continue;
        let count = 0;
        const chunks: Uint8Array[] = [];
        while (true) {
          const p = await reader.read();
          if (p.done) break;
          count += p.value.length;
          if (count > 5 * 1024 * 1024) {
            await reader.cancel();
            throw new Error("Retailer response too large");
          }
          chunks.push(p.value);
        }
        const bytes = new Uint8Array(count);
        let at = 0;
        for (const c of chunks) {
          bytes.set(c, at);
          at += c.length;
        }
        const html = new TextDecoder().decode(bytes),
          blocks = html.matchAll(
            /<script[^>]+type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/gi,
          );
        for (const block of blocks) {
          let data: Json;
          try {
            data = JSON.parse(block[1]);
          } catch {
            continue;
          }
          if (
            data?.["@type"] !== "Product" ||
            String(data.sku ?? data.mpn ?? "").replaceAll(".", "") !==
              product.id.replace(/^(IN|US)-/, "")
          ) continue;
          const offer = Array.isArray(data.offers)
              ? data.offers[0]
              : data.offers,
            price = Number(offer?.price);
          if (
            offer?.priceCurrency !== row.currency || !Number.isFinite(price) ||
            price <= 0 || price >= 1000000000
          ) continue;
          const availability = String(offer.availability ?? ""),
            stock = ["OutOfStock", "Discontinued", "SoldOut"].some((x) =>
                availability.endsWith(x)
              )
              ? "unavailable"
              : availability.endsWith("InStock")
              ? "available"
              : "unknown";
          for (
            const same of rows.filter((r) =>
              r.url === row.url
            )
          ) {
            Object.assign(same, {
              price,
              source: "retailer_live",
              checkedAt: new Date().toISOString(),
              stock,
            });
          }
          break;
        }
      } catch { /* Retain the dated snapshot, explicitly labeled. */ }
    }
  }
  const value = {
    productKey: key,
    country: product.country,
    offers: rows.filter((row) => row.stock !== "unavailable"),
    basis: "item_price",
    checkoutTotalVerified: false,
  };
  if (refresh) {
    if (cache.size >= 128) cache.delete(cache.keys().next().value!);
    cache.set(cacheKey, { at: Date.now(), value });
  }
  return value;
}
