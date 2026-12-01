// Prepares the offline map pack next to izmir.pmtiles (made by planetiler in the OpenMapTiles format):
// the OpenFreeMap light and dark styles the game uses online, rewritten to read tiles, fonts and icons from inside the app.
// usage: node map-pack.mjs <pack folder containing izmir.pmtiles>
import { mkdirSync, writeFileSync, existsSync } from "node:fs";
import { join } from "node:path";

const PACK = process.argv[2]; if (!PACK || !existsSync(join(PACK, "izmir.pmtiles"))) throw new Error("izmir.pmtiles not found in " + PACK);
const STYLES = { light: "https://tiles.openfreemap.org/styles/positron", dark: "https://tiles.openfreemap.org/styles/dark" };
// Latin with Turkish letters, Greek, Cyrillic, extra Latin, and punctuation (₺ is in 8192-8447)
const RANGES = ["0-255", "256-511", "512-767", "768-1023", "1024-1279", "7680-7935", "8192-8447"];
const slug = (f) => f.replace(/[^A-Za-z0-9]+/g, "-");
const get = async (u) => { const r = await fetch(u); if (!r.ok) throw new Error(`${r.status} ${u}`); return r; };

const fonts = new Set(), sprites = new Map();
for (const [name, url] of Object.entries(STYLES)) {
  const st = await (await get(url)).json();
  // tiles: the vector source reads the pack; any other source (e.g. raster shading) is dropped with its layers
  const drop = new Set();
  for (const [id, src] of Object.entries(st.sources)) {
    if (src.type === "vector") st.sources[id] = { type: "vector", url: "pmtiles://izmir.pmtiles", attribution: '<a href="https://www.openstreetmap.org/copyright">© OpenStreetMap</a>' };
    else { drop.add(id); delete st.sources[id]; }
  }
  st.layers = st.layers.filter((l) => !drop.has(l.source));
  // fonts: one font per label, by a file-safe name
  for (const l of st.layers) {
    const tf = l.layout?.["text-font"];
    if (Array.isArray(tf) && tf.every((f) => typeof f === "string")) { fonts.add(tf[0]); l.layout["text-font"] = [slug(tf[0])]; }
  }
  st.glyphs = "{{BASE}}fonts/{fontstack}/{range}.pbf";
  // icons (sprites)
  const sp = Array.isArray(st.sprite) ? st.sprite : [{ id: "default", url: st.sprite }];
  st.sprite = sp.map((s) => { const key = s.url.split("/").slice(-2).join("_"); sprites.set(key, s.url); return { id: s.id, url: `{{BASE}}sprites/${key}` }; });
  if (st.sprite.length === 1 && st.sprite[0].id === "default") st.sprite = st.sprite[0].url;
  writeFileSync(join(PACK, `style-${name}.json`), JSON.stringify(st));
  console.log(name, "style:", st.layers.length, "layers");
}
for (const f of fonts) {
  mkdirSync(join(PACK, "fonts", slug(f)), { recursive: true });
  for (const r of RANGES) {
    try { writeFileSync(join(PACK, "fonts", slug(f), `${r}.pbf`), Buffer.from(await (await get(`https://tiles.openfreemap.org/fonts/${encodeURIComponent(f)}/${r}.pbf`)).arrayBuffer())); }
    catch (e) { console.warn("font", f, r, e.message); }
  }
}
mkdirSync(join(PACK, "sprites"), { recursive: true });
for (const [key, url] of sprites) for (const sfx of [".json", ".png", "@2x.json", "@2x.png"])
  writeFileSync(join(PACK, "sprites", key + sfx), Buffer.from(await (await get(url + sfx)).arrayBuffer()));
console.log("fonts", [...fonts].join(", "), "| sprites", [...sprites.keys()].join(", "));
