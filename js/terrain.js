// Elevation for the play area, from the free Terrain Tiles on AWS (Terrarium PNG, no key needed).
// Loads about 25 small tiles once and returns elev(lon, lat) in metres (negative under the sea), or null if they can't load.
export const DEM_TILES = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png";
const Z = 11, N = 2 ** Z, T = 256;

const tx = (lon) => ((lon + 180) / 360) * N;
const ty = (lat) => { const r = (lat * Math.PI) / 180; return ((1 - Math.asinh(Math.tan(r)) / Math.PI) / 2) * N; };

function loadImage(url, ms) {
  return new Promise((resolve) => {
    const img = new Image(), done = (v) => { clearTimeout(timer); resolve(v); };
    const timer = setTimeout(() => done(null), ms);
    img.crossOrigin = "anonymous"; img.onload = () => done(img); img.onerror = () => done(null); img.src = url;
  });
}

export async function loadTerrain(bbox, ms = 9000) {
  const x0 = Math.floor(tx(bbox[0])), x1 = Math.floor(tx(bbox[2])), y0 = Math.floor(ty(bbox[3])), y1 = Math.floor(ty(bbox[1]));
  const W = (x1 - x0 + 1) * T, H = (y1 - y0 + 1) * T;
  const grid = new Float32Array(W * H).fill(NaN);
  const c = document.createElement("canvas"); c.width = T; c.height = T;
  const g = c.getContext("2d", { willReadFrequently: true });
  const jobs = [];
  for (let x = x0; x <= x1; x++) for (let y = y0; y <= y1; y++) jobs.push(loadImage(DEM_TILES.replace("{z}", Z).replace("{x}", x).replace("{y}", y), ms).then((img) => ({ img, x, y })));
  let got = 0;
  for (const { img, x, y } of await Promise.all(jobs)) {
    if (!img) continue;
    try { g.clearRect(0, 0, T, T); g.drawImage(img, 0, 0); var px = g.getImageData(0, 0, T, T).data; } catch { continue; }
    got++;
    const ox = (x - x0) * T, oy = (y - y0) * T;
    for (let j = 0; j < T; j++) for (let i = 0; i < T; i++) {
      const k = (j * T + i) * 4;
      grid[(oy + j) * W + ox + i] = px[k] * 256 + px[k + 1] + px[k + 2] / 256 - 32768;
    }
  }
  if (got < jobs.length * 0.6) return null;
  const at = (i, j) => grid[Math.max(0, Math.min(H - 1, j)) * W + Math.max(0, Math.min(W - 1, i))];
  return function elev(lon, lat) { // bilinear
    const fx = (tx(lon) - x0) * T - 0.5, fy = (ty(lat) - y0) * T - 0.5, i = Math.floor(fx), j = Math.floor(fy), a = fx - i, b = fy - j;
    return (at(i, j) * (1 - a) + at(i + 1, j) * a) * (1 - b) + (at(i, j + 1) * (1 - a) + at(i + 1, j + 1) * a) * b;
  };
}
