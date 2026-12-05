// Elevation for the play area.
// 1. data/dem.bin, if present: a baked grid (see tools/build_dem.py), read as raw numbers.
// 2. Otherwise the free Terrain Tiles on AWS (Terrarium PNG). Their bytes are decoded here directly instead of
//    through a canvas: privacy features in Firefox, Brave and Safari add random noise to canvas pixels, and in this
//    format one step in the red channel is 256 m, so noise turned flat shores into "mountains" and towns into "sea".
// Returns elev(lon, lat) in metres (negative under the sea), or null if nothing loads.
export const DEM_TILES = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png";
const Z = 11, N = 2 ** Z, T = 256;

const tx = (lon) => ((lon + 180) / 360) * N;
const ty = (lat) => { const r = (lat * Math.PI) / 180; return ((1 - Math.asinh(Math.tan(r)) / Math.PI) / 2) * N; };
const timeout = (ms) => new Promise((r) => setTimeout(() => r(null), ms));

async function inflate(bytes) {
  const s = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("deflate"));
  return new Uint8Array(await new Response(s).arrayBuffer());
}
/** Minimal PNG reader for 8-bit RGB / RGBA, non-interlaced (what Terrarium tiles are). Returns RGB(A) bytes and channel count. */
async function decodePNG(buf) {
  const b = new Uint8Array(buf), dv = new DataView(buf);
  let p = 8, w = 0, h = 0, ch = 0; const idat = [];
  while (p < b.length) {
    const len = dv.getUint32(p), type = String.fromCharCode(b[p + 4], b[p + 5], b[p + 6], b[p + 7]);
    if (type === "IHDR") { w = dv.getUint32(p + 8); h = dv.getUint32(p + 12); const depth = b[p + 16], ct = b[p + 17], il = b[p + 20];
      if (depth !== 8 || il !== 0 || (ct !== 2 && ct !== 6)) throw new Error("png format"); ch = ct === 6 ? 4 : 3; }
    else if (type === "IDAT") idat.push(b.subarray(p + 8, p + 8 + len));
    else if (type === "IEND") break;
    p += 12 + len;
  }
  let n = 0; for (const c of idat) n += c.length; const z = new Uint8Array(n); n = 0; for (const c of idat) { z.set(c, n); n += c.length; }
  const raw = await inflate(z), stride = w * ch, out = new Uint8Array(h * stride);
  for (let y = 0; y < h; y++) { // undo the per-row filters
    const f = raw[y * (stride + 1)], src = y * (stride + 1) + 1, dst = y * stride;
    for (let x = 0; x < stride; x++) {
      const a = x >= ch ? out[dst + x - ch] : 0, up = y ? out[dst - stride + x] : 0, c = y && x >= ch ? out[dst - stride + x - ch] : 0, v = raw[src + x];
      let r = v;
      if (f === 1) r = v + a; else if (f === 2) r = v + up; else if (f === 3) r = v + ((a + up) >> 1);
      else if (f === 4) { const pp = a + up - c, pa = Math.abs(pp - a), pb = Math.abs(pp - up), pc = Math.abs(pp - c); r = v + (pa <= pb && pa <= pc ? a : pb <= pc ? up : c); }
      out[dst + x] = r & 255;
    }
  }
  return { w, h, ch, px: out };
}
async function tileBytes(url, ms) {
  try { const r = await Promise.race([fetch(url, { mode: "cors" }), timeout(ms)]); if (!r || !r.ok) return null; return await decodePNG(await r.arrayBuffer()); }
  catch { return null; }
}
function median3(grid, W, H) { // one-pixel spikes (a tower, a decoding glitch) don't make mountains
  const out = new Float32Array(grid.length), v = new Float32Array(9);
  for (let j = 0; j < H; j++) for (let i = 0; i < W; i++) {
    let k = 0; for (let dj = -1; dj <= 1; dj++) for (let di = -1; di <= 1; di++) { const x = grid[Math.min(H - 1, Math.max(0, j + dj)) * W + Math.min(W - 1, Math.max(0, i + di))]; if (x === x) v[k++] = x; }
    if (!k) { out[j * W + i] = NaN; continue; } const s = v.subarray(0, k).sort(); out[j * W + i] = s[k >> 1];
  }
  return out;
}

async function bakedGrid() { // data/dem.bin + data/dem.json, when the project has them
  try {
    const m = await fetch("data/dem.json"); if (!m.ok) return null; const meta = await m.json();
    const r = await fetch("data/dem.bin"); if (!r.ok) return null; const g = new Int16Array(await r.arrayBuffer());
    if (g.length !== meta.nx * meta.ny) return null;
    const [w, s, e, n] = meta.bbox, sx = meta.nx / (e - w), sy = meta.ny / (n - s);
    const at = (i, j) => g[Math.max(0, Math.min(meta.ny - 1, j)) * meta.nx + Math.max(0, Math.min(meta.nx - 1, i))];
    const SEA = meta.sea ?? -5;
    return function elev(lon, lat) { // land or sea from the nearest cell (a 100 m coastline), height smoothed between land cells
      const fx = (lon - w) * sx - 0.5, fy = (n - lat) * sy - 0.5, i = Math.floor(fx), j = Math.floor(fy), a = fx - i, b = fy - j;
      if (at(Math.round(fx), Math.round(fy)) === SEA) return SEA;
      const v = [at(i, j), at(i + 1, j), at(i, j + 1), at(i + 1, j + 1)], wt = [(1 - a) * (1 - b), a * (1 - b), (1 - a) * b, a * b];
      let sum = 0, tot = 0; for (let k = 0; k < 4; k++) if (v[k] !== SEA) { sum += v[k] * wt[k]; tot += wt[k]; }
      return tot ? Math.max(1, sum / tot) : 1;
    };
  } catch { return null; }
}

export async function loadTerrain(bbox, ms = 9000) {
  const baked = await bakedGrid(); if (baked) return baked;
  if (!("DecompressionStream" in window)) return null;   // very old browsers: play without terrain rather than with noisy terrain
  const x0 = Math.floor(tx(bbox[0])), x1 = Math.floor(tx(bbox[2])), y0 = Math.floor(ty(bbox[3])), y1 = Math.floor(ty(bbox[1]));
  const W = (x1 - x0 + 1) * T, H = (y1 - y0 + 1) * T;
  let grid = new Float32Array(W * H).fill(NaN);
  const jobs = [];
  for (let x = x0; x <= x1; x++) for (let y = y0; y <= y1; y++) jobs.push(tileBytes(DEM_TILES.replace("{z}", Z).replace("{x}", x).replace("{y}", y), ms).then((img) => ({ img, x, y })));
  let got = 0;
  for (const { img, x, y } of await Promise.all(jobs)) {
    if (!img || img.w !== T || img.h !== T) continue;
    got++;
    const ox = (x - x0) * T, oy = (y - y0) * T, px = img.px, ch = img.ch;
    for (let j = 0; j < T; j++) for (let i = 0; i < T; i++) {
      const k = (j * T + i) * ch;
      grid[(oy + j) * W + ox + i] = px[k] * 256 + px[k + 1] + px[k + 2] / 256 - 32768;
    }
  }
  if (got < jobs.length * 0.6) return null;
  grid = median3(grid, W, H);
  const at = (i, j) => grid[Math.max(0, Math.min(H - 1, j)) * W + Math.max(0, Math.min(W - 1, i))];
  return function elev(lon, lat) { // bilinear
    const fx = (tx(lon) - x0) * T - 0.5, fy = (ty(lat) - y0) * T - 0.5, i = Math.floor(fx), j = Math.floor(fy), a = fx - i, b = fy - j;
    return (at(i, j) * (1 - a) + at(i + 1, j) * a) * (1 - b) + (at(i, j + 1) * (1 - a) + at(i + 1, j + 1) * a) * b;
  };
}
