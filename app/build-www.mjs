// Assembles the game's files into app/www for the Android app:
// the same game as the website, with MapLibre and PMTiles served from inside the app and the offline map pack.
// usage (from app/): node build-www.mjs [path to the map pack folder, default ../build/mappack]
import { cpSync, mkdirSync, readFileSync, writeFileSync, rmSync, existsSync, readdirSync } from "node:fs";
import { join } from "node:path";

const ROOT = "..", WWW = "www", PACK = process.argv[2] || "../build/mappack";
rmSync(WWW, { recursive: true, force: true }); mkdirSync(join(WWW, "vendor"), { recursive: true });
cpSync(join(ROOT, "play/index.html"), join(WWW, "index.html"));   // the web version's page; its <base> is dropped below
cpSync(join(ROOT, "manifest.webmanifest"), join(WWW, "manifest.webmanifest"));
for (const d of ["js", "data", "icons"]) cpSync(join(ROOT, d), join(WWW, d), { recursive: true });

// libraries from npm instead of a CDN, so nothing needs the internet
cpSync("node_modules/maplibre-gl/dist/maplibre-gl.js", join(WWW, "vendor/maplibre-gl.js"));
const pm = ["node_modules/pmtiles/dist/pmtiles.js", "node_modules/pmtiles/dist/index.js"].find(existsSync);
if (!pm) throw new Error("pmtiles browser build not found: " + readdirSync("node_modules/pmtiles/dist").join(", "));
cpSync(pm, join(WWW, "vendor/pmtiles.js"));

// the offline map: tiles, styles, fonts, icons
const offline = existsSync(join(PACK, "izmir.pmtiles"));
if (offline) cpSync(PACK, join(WWW, "map"), { recursive: true });
else console.warn("No map pack at " + PACK + ": the app will use the online map.");

let html = readFileSync(join(WWW, "index.html"), "utf8");
html = html.replace(/<!--[^>]*play\/[^>]*-->\s*<base href="\.\.\/">\s*/, "");   // in the app the page sits next to its files

// the game's fonts (Doto, Overpass) from Google Fonts, saved into the app
const fontLink = /<link[^>]*href="(https:\/\/fonts\.googleapis\.com\/css2[^"]+)"[^>]*>/;
const fm = fontLink.exec(html);
if (fm) try {
  const ua = { headers: { "User-Agent": "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130 Mobile Safari/537.36" } };
  let css = await (await fetch(fm[1].replaceAll("&amp;", "&"), ua)).text(); mkdirSync(join(WWW, "fonts"), { recursive: true });
  const urls = [...new Set([...css.matchAll(/url\((https:[^)]+)\)/g)].map((m) => m[1]))];
  for (const [i, u] of urls.entries()) { const f = `f${i}.woff2`; writeFileSync(join(WWW, "fonts", f), Buffer.from(await (await fetch(u)).arrayBuffer())); css = css.replaceAll(u, f); }
  writeFileSync(join(WWW, "fonts/fonts.css"), css);
  html = html.replace(fm[0], '<link href="fonts/fonts.css" rel="stylesheet">').replace(/<link rel="preconnect"[^>]*>\s*/g, "");
  console.log("fonts", urls.length, "files");
} catch (e) { console.warn("Fonts not bundled (" + e.message + "): the app falls back to system fonts offline."); }
const cdn = /<script src="https:\/\/unpkg\.com\/maplibre-gl@[^"]+"><\/script>/;
if (!cdn.test(html)) throw new Error("MapLibre script tag not found in index.html");
html = html.replace(cdn, `<script src="vendor/maplibre-gl.js"></script>\n<script src="vendor/pmtiles.js"></script>\n<script>window.KORFEZ_APP = { offline: ${offline} };</script>`);
html = html.replace(/<link rel="manifest"[^>]*>/, "");   // an installed app needs no web-app manifest
writeFileSync(join(WWW, "index.html"), html);
console.log("www ready", offline ? "(offline map)" : "(online map)");
