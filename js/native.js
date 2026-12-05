// What changes when the game runs as an installed app (Android, built with Capacitor) rather than in a browser.
// In a browser everything here falls back to the web behaviour.
//  - saves go to a file in the app's own storage, so clearing a browser can't touch them
//  - the map is drawn from a copy of İzmir packed inside the app, so it works offline
//  - the Android back button steps back through panels instead of leaving the game

const CAP = window.Capacitor;
export const NATIVE = !!CAP?.isNativePlatform?.();
export const APP = window.KORFEZ_APP || null;   // set by the app build (app/build-www.mjs)
const Plugins = CAP?.Plugins || {};

// ---- storage: one JSON file, read once at start, written a moment after each change
const FILE = { path: "korfez-save.json", directory: "DATA", encoding: "utf8" };
const ls = { get(k) { try { return localStorage.getItem(k); } catch { return null; } }, set(k, v) { try { localStorage.setItem(k, v); } catch {} }, del(k) { try { localStorage.removeItem(k); } catch {} } };
export async function makeStore() {
  const fs = NATIVE && Plugins.Filesystem;
  if (!fs) return { ...ls, flush() {} };
  let cache = {};
  try { cache = JSON.parse((await fs.readFile(FILE)).data || "{}"); }
  catch {   // first start: bring over anything the app's web storage already has
    try { for (let i = 0; i < localStorage.length; i++) { const k = localStorage.key(i); if (k.startsWith("izh-")) cache[k] = localStorage.getItem(k); } } catch {}
  }
  let timer = 0;
  const write = () => { clearTimeout(timer); timer = 0; fs.writeFile({ ...FILE, data: JSON.stringify(cache) }).catch(() => {}); };
  const soon = () => { if (!timer) timer = setTimeout(write, 400); };
  return {
    get: (k) => (k in cache ? cache[k] : null),
    set: (k, v) => { cache[k] = String(v); ls.set(k, v); soon(); },   // the web copy is a spare
    del: (k) => { delete cache[k]; ls.del(k); soon(); },
    flush: write,
  };
}

// ---- the offline map: vector tiles in one PMTiles file, plus fonts and icons, all inside the app
let styles = null;
export async function offlineStyles() {
  if (!APP?.offline || styles) return styles;
  if (!window.pmtiles || !window.maplibregl) return null;
  try {
    const blob = await (await fetch("map/izmir.pmtiles")).blob();   // read whole: the app's file server doesn't do partial reads everywhere
    const archive = new pmtiles.PMTiles(new pmtiles.FileSource(new File([blob], "izmir.pmtiles")));
    const protocol = new pmtiles.Protocol(); protocol.add(archive);
    maplibregl.addProtocol("pmtiles", protocol.tile);
    const base = new URL("map/", location.href).href, fix = (s) => JSON.parse(JSON.stringify(s).replaceAll("{{BASE}}", base));
    const [light, dark] = await Promise.all(["light", "dark"].map(async (k) => fix(await (await fetch(`map/style-${k}.json`)).json())));
    styles = { light, dark };
  } catch (e) { console.warn("offline map", e); styles = null; }
  return styles;
}

// ---- Android back button and leaving the app
export function onBack(fn) { if (NATIVE && Plugins.App) Plugins.App.addListener("backButton", () => fn()); }
export function onPause(fn) { if (NATIVE && Plugins.App) Plugins.App.addListener("pause", () => fn()); }
export function exitApp() { if (NATIVE && Plugins.App) Plugins.App.exitApp(); }
