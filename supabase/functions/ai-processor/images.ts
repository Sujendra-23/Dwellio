import { check, MAX_PHOTO } from "./core.ts";
function join(parts: Uint8Array[]): Uint8Array {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) {
    out.set(p, at);
    at += p.length;
  }
  return out;
}
function dimensions(width: number, height: number) {
  check(
    width > 0 && height > 0 && width * height <= 20000000,
    "Choose an image up to 20 megapixels.",
  );
}
// Remove metadata without decoding large images in the Edge runtime. Native
// clients already resize/re-encode photos. Provider image decoding is separate.
export function photo(data: Uint8Array): { bytes: Uint8Array; mime: string } {
  check(
    data.length > 0 && data.length <= MAX_PHOTO,
    "Choose a photo smaller than 15 MB.",
  );
  const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
  if (data[0] === 255 && data[1] === 216) {
    const parts = [data.subarray(0, 2)];
    let p = 2, measured = false, segments = 0;
    while (p < data.length) {
      check(
        ++segments <= 1024 && parts.length <= 256 && data[p] === 255,
        "Use a valid JPEG photo.",
      );
      while (data[p + 1] === 255) p++;
      const marker = data[p + 1];
      if (marker === 217) {
        check(p + 2 === data.length && measured, "Use a valid JPEG photo.");
        parts.push(data.subarray(p, p + 2));
        return { bytes: join(parts), mime: "image/jpeg" };
      }
      check(
        marker !== 216 && marker !== 0 && p + 4 <= data.length,
        "Use a valid JPEG photo.",
      );
      if (marker === 1 || marker >= 208 && marker <= 215) {
        parts.push(data.subarray(p, p + 2));
        p += 2;
        continue;
      }
      const length = view.getUint16(p + 2), end = p + 2 + length;
      check(length >= 2 && end <= data.length, "Use a valid JPEG photo.");
      if (
        [192, 193, 194, 195, 197, 198, 199, 201, 202, 203, 205, 206, 207]
          .includes(marker)
      ) {
        check(length >= 8);
        dimensions(view.getUint16(p + 7), view.getUint16(p + 5));
        measured = true;
      }
      if (!(marker >= 224 && marker <= 239) && marker !== 254) {
        parts.push(data.subarray(p, end));
      }
      p = end;
      if (marker === 218) {
        const begin = p;
        while (p < data.length) {
          if (data[p] !== 255) {
            p++;
            continue;
          }
          const next = data[p + 1];
          if (next === 0 || next >= 208 && next <= 215) {
            p += 2;
            continue;
          }
          if (next === 255) {
            p++;
            continue;
          }
          break;
        }
        parts.push(data.subarray(begin, p));
      }
    }
    throw new Error("Use a valid JPEG photo.");
  }
  if (
    data.length >= 33 &&
    [137, 80, 78, 71, 13, 10, 26, 10].every((x, i) => data[i] === x)
  ) {
    const parts = [data.subarray(0, 8)];
    let p = 8, count = 0, ended = false, hasPixels = false;
    while (p < data.length) {
      check(++count <= 1024 && p + 12 <= data.length, "Use a valid PNG photo.");
      const length = view.getUint32(p), end = p + 12 + length;
      check(end <= data.length, "Use a valid PNG photo.");
      const type = new TextDecoder().decode(data.subarray(p + 4, p + 8));
      if (count === 1) {
        check(type === "IHDR" && length === 13);
        dimensions(view.getUint32(p + 8), view.getUint32(p + 12));
      }
      if (type === "IDAT") hasPixels = true;
      if (["IHDR", "PLTE", "tRNS", "IDAT", "IEND"].includes(type)) {
        parts.push(data.subarray(p, end));
      } else {check(
          type[0] === type[0].toLowerCase(),
          "Use a supported PNG photo.",
        );}
      p = end;
      if (type === "IEND") {
        check(length === 0 && p === data.length);
        ended = true;
        break;
      }
    }
    check(ended && hasPixels, "Use a valid PNG photo.");
    return { bytes: join(parts), mime: "image/png" };
  }
  const text = (a: number, b: number) =>
    new TextDecoder().decode(data.subarray(a, b));
  if (data.length >= 30 && text(0, 4) === "RIFF" && text(8, 12) === "WEBP") {
    check(
      view.getUint32(4, true) + 8 === data.length,
      "Use a valid WebP photo.",
    );
    const parts: Uint8Array[] = [data.subarray(0, 12).slice()];
    let p = 12, count = 0, measured = false, pixels = false;
    while (p < data.length) {
      check(++count <= 1024 && p + 8 <= data.length);
      const type = text(p, p + 4),
        size = view.getUint32(p + 4, true),
        end = p + 8 + size + (size % 2);
      check(end <= data.length);
      check(!["ANIM", "ANMF"].includes(type), "Choose a still room photo.");
      if (type === "VP8X") {
        check(size >= 10);
        const width = 1 + data[p + 12] + (data[p + 13] << 8) +
            (data[p + 14] << 16),
          height = 1 + data[p + 15] + (data[p + 16] << 8) +
            (data[p + 17] << 16);
        dimensions(width, height);
        measured = true;
        const clean = data.subarray(p, end).slice();
        clean[8] &= ~12;
        parts.push(clean);
      } else if (!["EXIF", "XMP "].includes(type)) {
        parts.push(data.subarray(p, end));
      }
      if (type === "VP8 ") {
        check(size >= 10);
        dimensions(
          view.getUint16(p + 14, true) & 16383,
          view.getUint16(p + 16, true) & 16383,
        );
        measured = true;
        pixels = true;
      }
      if (type === "VP8L") {
        check(size >= 5 && data[p + 8] === 47);
        const bits = view.getUint32(p + 9, true);
        dimensions(1 + (bits & 16383), 1 + ((bits >>> 14) & 16383));
        measured = true;
        pixels = true;
      }
      p = end;
    }
    check(measured && pixels);
    const output = join(parts);
    new DataView(output.buffer).setUint32(4, output.length - 8, true);
    return { bytes: output, mime: "image/webp" };
  }
  throw new Error("Use a valid JPEG, PNG or WebP room photo.");
}
