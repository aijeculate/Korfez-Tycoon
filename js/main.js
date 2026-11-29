// Körfez Tycoon — map, build tools, interface and game loop. The rules live in sim.js.
import { World, MODES, STOPS, CFG, metres, decodePolyline } from "./sim.js";
import { TEXT } from "./i18n.js";
import { loadTerrain, DEM_TILES } from "./terrain.js";

const STYLES = { light: "https://tiles.openfreemap.org/styles/positron", dark: "https://tiles.openfreemap.org/styles/dark" };
const THEME = {
  light: { ground: "#eef0f1", ink: "#1d2733", paper: "#ffffff", net: "#7d8792", warn: "#c8540f" },
  dark:  { ground: "#151b22", ink: "#e9edf1", paper: "#1f2731", net: "#7d8792", warn: "#f08a4b" },
};
const HOME = "#d9822b", JOB = "#7a4fc0";
// label colours: rail and ferry names take their operator colour so they read apart from street and district names
const LABEL = {
  light: { metro: "#2A52A3", pier: "#1D3C8F", road: "#1d2733", dist: "#7d8792", farm: "#55701a", factory: "#6b5b4b", port: "#1D3C8F" },
  dark:  { metro: "#8fb0f0", pier: "#9fb4e6", road: "#e9edf1", dist: "#8a95a1", farm: "#a8c25a", factory: "#c2b19f", port: "#9fb4e6" },
};
const IND_COLOR = { farm: "#6f8a1f", factory: "#6b5b4b", port: "#1D3C8F" };
const GAME_MIN_PER_SEC = 2, SPEEDS = [1, 2, 4];
const ICON = {
  pause: '<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/></svg>',
  play: '<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor"><path d="M7 4.5v15a1 1 0 0 0 1.5.86l12-7.5a1 1 0 0 0 0-1.72l-12-7.5A1 1 0 0 0 7 4.5z"/></svg>',
  close: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="M6 6l12 12M18 6 6 18"/></svg>',
};
const $ = (id) => document.getElementById(id);
const store = { get(k) { try { return localStorage.getItem(k); } catch { return null; } }, set(k, v) { try { localStorage.setItem(k, v); } catch {} }, del(k) { try { localStorage.removeItem(k); } catch {} } };

let lang = store.get("izh-lang") || "tr";
let theme = store.get("izh-theme") || (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
let data, w, map, mapReady = false, fallback = false;
let running = false, speedIdx = 0, started = false;
// what the player is doing: a tool, a selection, or the line list
let tool = null, sel = null, stopKind = "road", lineMode = "BUS", heat = "homes", openRoute = null;
let draft = [], draftPlan = null, roadA = null, roadB = null, lastStop = null;
let terrainFn = null, terrainState = "loading";
let showReal = false, sheetSig = "", demandAt = 0;

const t = (k, v) => (TEXT[lang][k] ?? k).replace(/\{(\w+)\}/g, (_, n) => v?.[n] ?? "");
const num = (x) => Math.round(x).toLocaleString(lang === "tr" ? "tr-TR" : "en-US");
const lira = (x) => (x < 0 ? "−" : "") + "₺" + num(Math.abs(x));
const km = (m) => (m / 1000).toLocaleString(lang === "tr" ? "tr-TR" : "en-US", { maximumFractionDigits: 1, minimumFractionDigits: 1 });
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
const wide = () => matchMedia("(min-width: 860px) and (min-height: 520px)").matches;
const err = (code) => toast(t("e" + code[0].toUpperCase() + code.slice(1)), true);
const kindName = (k) => t(k === "road" ? "kRoad" : k === "metro" ? "kMetro" : "kPier");

// ------------------------------------------------------------------ texts and theme
function applyTexts() {
  document.documentElement.lang = lang;
  document.querySelectorAll("[data-t]").forEach((e) => (e.textContent = t(e.dataset.t)));
  document.querySelectorAll("[data-html]").forEach((e) => (e.innerHTML = t(e.dataset.html)));
  document.querySelectorAll(".b-lang").forEach((e) => (e.textContent = t("lang")));
  const setting = (id, label, val) => ($(id).innerHTML = `${t(label)}<span>${t(val)}</span>`);
  setting("b-theme", "theme", theme); setting("b-real", "real", showReal ? "on" : "off"); setting("b-free", "free", w?.free ? "on" : "off");
  $("keys").hidden = matchMedia("(pointer: coarse)").matches;
  if (w) { refreshHud(); refreshClock(); renderSheet(); refreshStops(); refreshStatic(); }
}
function applyTheme() {
  document.documentElement.dataset.theme = theme;
  document.querySelector('meta[name="theme-color"]').content = THEME[theme].ground;
}
const fallbackStyle = () => ({ version: 8, sources: {}, layers: [{ id: "bg", type: "background", paint: { "background-color": THEME[theme].ground } }] });

// ------------------------------------------------------------------ marks drawn on canvas (no glyph server needed)
const fontsReady = Promise.race([Promise.all(["600 12px Overpass", "800 13px Overpass"].map((f) => document.fonts?.load(f))).catch(() => {}), new Promise((r) => setTimeout(r, 1500))]);
const DPR = () => Math.min(2, Math.max(1, devicePixelRatio || 1));
function canvas(wd, ht) { const r = DPR(), c = document.createElement("canvas"); c.width = Math.ceil(wd * r); c.height = Math.ceil(ht * r); const x = c.getContext("2d"); x.scale(r, r); return [c, x]; }
const addImg = (id, c) => { if (mapReady && !map.hasImage(id)) map.addImage(id, c.getContext("2d").getImageData(0, 0, c.width, c.height), { pixelRatio: DPR() }); };
function drawLabel(kind, text) {
  const col = LABEL[theme][kind] || LABEL[theme].road, bold = kind === "metro" || kind === "pier";
  const font = `${bold ? 800 : kind === "dist" ? 400 : 600} ${bold ? 13 : kind === "dist" ? 12.5 : 12}px Overpass, "Segoe UI", sans-serif`;
  const [, m] = canvas(1, 1); m.font = font; const tw = Math.ceil(m.measureText(text).width);
  const [c, x] = canvas(tw + 8, 19); x.font = font; x.textBaseline = "middle"; x.lineJoin = "round";
  x.strokeStyle = THEME[theme].ground; x.lineWidth = 3.5; x.strokeText(text, 4, 10); x.fillStyle = col; x.fillText(text, 4, 10);
  return c;
}
function rrect(x, a, b, wd, ht, r) { x.beginPath(); x.moveTo(a + r, b); x.arcTo(a + wd, b, a + wd, b + ht, r); x.arcTo(a + wd, b + ht, a, b + ht, r); x.arcTo(a, b + ht, a, b, r); x.arcTo(a, b, a + wd, b, r); x.closePath(); }
function drawStop(kind, busy) {
  const c0 = THEME[theme], S = 26, [c, x] = canvas(S, S), mid = S / 2;
  if (busy) { x.fillStyle = c0.warn; if (kind === "pier") { x.beginPath(); x.arc(mid, mid, 12.5, 0, 7); x.fill(); } else { rrect(x, 0.5, 0.5, S - 1, S - 1, kind === "road" ? 5 : 7); x.fill(); } }
  if (kind === "road") { // bus stop: a small square sign, so it never reads as a vehicle
    rrect(x, mid - 6, mid - 6, 12, 12, 2.5); x.fillStyle = c0.paper; x.fill(); x.lineWidth = 2.2; x.strokeStyle = c0.ink; x.stroke();
  } else if (kind === "metro") { // metro: blue tile with an M
    rrect(x, mid - 9.5, mid - 9.5, 19, 19, 4.5); x.fillStyle = MODES.METRO.color; x.fill(); x.lineWidth = 1.5; x.strokeStyle = c0.paper; x.stroke();
    x.fillStyle = "#fff"; x.font = "800 13px Overpass, sans-serif"; x.textAlign = "center"; x.textBaseline = "middle"; x.fillText("M", mid, mid + 1);
  } else { // pier: round mark with waves
    x.beginPath(); x.arc(mid, mid, 9.5, 0, 7); x.fillStyle = MODES.FERRY.color; x.fill(); x.lineWidth = 1.5; x.strokeStyle = c0.paper; x.stroke();
    x.strokeStyle = "#fff"; x.lineWidth = 1.8; x.lineCap = "round";
    for (const dy of [-2.5, 2.5]) { x.beginPath(); x.moveTo(mid - 5.5, mid + dy); x.quadraticCurveTo(mid - 2.75, mid + dy - 2.5, mid, mid + dy); x.quadraticCurveTo(mid + 2.75, mid + dy + 2.5, mid + 5.5, mid + dy); x.stroke(); }
  }
  return c;
}

// buildings: homes are warm, workplaces violet; four sizes each, from a cottage to a cluster of towers
const BLD = { h: { fill: "#e2a45a", edge: "#8a5517", win: "#fff3df" }, j: { fill: "#8f80cf", edge: "#3f3570", win: "#efeaff" } };
const HOME_TIERS = [500, 900, 1500, 2500], JOB_TIERS = [150, 400, 900, 1800];
const tierOf = (v, tiers) => (v < tiers[0] ? 0 : v < tiers[1] ? 1 : v < tiers[2] ? 2 : v < tiers[3] ? 3 : 4);
function box(x, col, a, b, wd, ht, windows) { // a block with a flat roof, base at y = b
  x.fillStyle = col.fill; x.strokeStyle = col.edge; x.lineWidth = 1.3; x.beginPath(); x.rect(a, b - ht, wd, ht); x.fill(); x.stroke();
  if (windows) { x.fillStyle = col.win; for (let yy = b - ht + 3; yy < b - 3; yy += 4) for (let xx = a + 2.5; xx < a + wd - 2.5; xx += 3.5) x.fillRect(xx, yy, 1.6, 1.8); }
}
function house(x, col, a, b, wd, ht) { // a house with a pitched roof
  x.fillStyle = col.fill; x.strokeStyle = col.edge; x.lineWidth = 1.3; x.lineJoin = "round";
  x.beginPath(); x.moveTo(a, b); x.lineTo(a, b - ht * 0.58); x.lineTo(a + wd / 2, b - ht); x.lineTo(a + wd, b - ht * 0.58); x.lineTo(a + wd, b); x.closePath(); x.fill(); x.stroke();
  x.fillStyle = col.edge; x.fillRect(a + wd / 2 - 1.3, b - ht * 0.34, 2.6, ht * 0.34);
}
function crop(c) { // trim transparent margins so MapLibre's overlap test matches the drawing
  const d = c.getContext("2d").getImageData(0, 0, c.width, c.height).data; let x0 = c.width, y0 = c.height, x1 = -1, y1 = -1;
  for (let y = 0; y < c.height; y++) for (let x = 0; x < c.width; x++) if (d[(y * c.width + x) * 4 + 3] > 8) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
  if (x1 < 0) return c;
  const o = document.createElement("canvas"); o.width = x1 - x0 + 1; o.height = y1 - y0 + 1; o.getContext("2d").drawImage(c, -x0, -y0); return o;
}
function drawBuilding(kind, tier) {
  const col = BLD[kind], [c, x] = canvas(34, 34), g = 31; // g: ground line
  if (kind === "h") {
    if (tier === 1) house(x, col, 11, g, 12, 12);
    else if (tier === 2) { house(x, col, 5, g, 11, 11); house(x, col, 17, g, 12, 13); }
    else if (tier === 3) { box(x, col, 6, g, 13, 21, true); house(x, col, 20, g, 10, 11); }
    else { box(x, col, 3, g, 12, 18, true); box(x, col, 16, g, 14, 27, true); }
  } else {
    if (tier === 1) { box(x, col, 8, g, 18, 10, false); x.fillStyle = col.edge; for (let i = 0; i < 6; i++) if (i % 2 === 0) x.fillRect(8 + i * 3, g - 10, 3, 3); }
    else if (tier === 2) box(x, col, 10, g, 14, 20, true);
    else if (tier === 3) { box(x, col, 5, g, 11, 16, true); box(x, col, 17, g, 12, 27, true); }
    else { box(x, col, 2, g, 10, 19, true); box(x, col, 12, g, 11, 29, true); box(x, col, 23, g, 9, 22, true); }
  }
  return c;
}
function drawIndustry(type) {
  const [c, x] = canvas(34, 34), g = 30, edge = "#2b2f36";
  x.lineWidth = 1.4; x.strokeStyle = edge; x.lineJoin = "round";
  if (type === "farm") { // barn and a ploughed field
    x.strokeStyle = "#6f8a1f"; x.lineWidth = 1.6; for (let i = 0; i < 4; i++) { x.beginPath(); x.moveTo(17 + i * 4, g); x.lineTo(21 + i * 4, g - 9); x.stroke(); }
    x.strokeStyle = edge; x.lineWidth = 1.4; x.fillStyle = "#b5462d";
    x.beginPath(); x.moveTo(3, g); x.lineTo(3, g - 11); x.lineTo(9.5, g - 18); x.lineTo(16, g - 11); x.lineTo(16, g); x.closePath(); x.fill(); x.stroke();
    x.fillStyle = "#f4e7d0"; x.fillRect(7.5, g - 8, 4, 8);
  } else if (type === "factory") { // saw-tooth roof and a chimney
    x.fillStyle = "#8a8f98"; x.fillRect(22, g - 26, 5, 14); x.strokeRect(22, g - 26, 5, 14);
    x.fillStyle = "#b9bcc2"; x.beginPath(); x.moveTo(3, g); x.lineTo(3, g - 10);
    for (let i = 0; i < 3; i++) { x.lineTo(3 + i * 9, g - 17); x.lineTo(12 + i * 9, g - 10); }
    x.lineTo(30, g - 10); x.lineTo(30, g); x.closePath(); x.fill(); x.stroke();
  } else { // port: warehouse and a crane
    x.fillStyle = "#9fb0cf"; x.fillRect(3, g - 10, 17, 10); x.strokeRect(3, g - 10, 17, 10);
    x.strokeStyle = "#1D3C8F"; x.lineWidth = 2; x.beginPath(); x.moveTo(25, g); x.lineTo(25, g - 24); x.lineTo(13, g - 24); x.moveTo(25, g - 24); x.lineTo(31, g - 21); x.moveTo(16, g - 24); x.lineTo(16, g - 16); x.stroke();
  }
  return c;
}

// ------------------------------------------------------------------ map
function initMap() {
  if (!window.maplibregl) { $("map").textContent = "MapLibre could not load."; return; }
  const b = data.bbox;
  map = new maplibregl.Map({ container: "map", style: STYLES[theme], center: [27.135, 38.425], zoom: 13, minZoom: 9, maxZoom: 17,
    maxBounds: [[b[0] - 0.3, b[1] - 0.2], [b[2] + 0.3, b[3] + 0.2]],
    attributionControl: false, dragRotate: false, pitchWithRotate: false, maxPitch: 0, fadeDuration: 0 });
  map.touchZoomRotate.disableRotation(); map.keyboard.disableRotation?.();
  map.addControl(new maplibregl.AttributionControl({ compact: false, customAttribution: TEXT.tr.attrib }), "bottom-left");
  const toFallback = () => { if (mapReady || fallback) return; fallback = true; map.setStyle(fallbackStyle()); toast(t("tFallback")); };
  map.on("error", toFallback);
  setTimeout(toFallback, 7000);
  map.on("style.load", async () => { await fontsReady; mapReady = true; addLayers(); });
  map.on("styleimagemissing", (e) => { if (e.id.startsWith("L~")) { const [, kind, text] = e.id.split("~"); addImg(e.id, drawLabel(kind, text)); } });
  map.on("click", onMapClick);
}
const emptyFC = () => ({ type: "FeatureCollection", features: [] });
const feat = (geometry, properties = {}) => ({ type: "Feature", geometry, properties });
const point = (lon, lat, p) => feat({ type: "Point", coordinates: [lon, lat] }, p);
const fc = (features) => ({ type: "FeatureCollection", features });
// circle radius given in metres by a feature property
const metreRadius = (prop) => ["interpolate", ["exponential", 2], ["zoom"], 0, ["/", ["get", prop], 61342], 22, ["*", ["/", ["get", prop], 61342], 4194304]];
const byZoom = (...stops) => ["interpolate", ["linear"], ["zoom"], ...stops];

function addLayers() {
  const c = THEME[theme], round = { "line-cap": "round", "line-join": "round" };
  for (const id of ["net", "built", "blocks", "real", "catch", "routes", "selroute", "draft", "draftpts", "piers", "ind", "stops", "veh", "dist"]) map.addSource(id, { type: "geojson", data: emptyFC() });
  map.addSource("dem", { type: "raster-dem", tiles: [DEM_TILES], encoding: "terrarium", tileSize: 256, maxzoom: 13,
    attribution: "Yükseklik: Terrain Tiles (Mapzen, AWS)" });
  map.addLayer({ id: "relief", type: "hillshade", source: "dem", layout: { visibility: "none" }, paint: {
    "hillshade-exaggeration": 0.35, "hillshade-shadow-color": theme === "dark" ? "rgba(0,0,0,0.55)" : "rgba(29,39,51,0.32)",
    "hillshade-highlight-color": "rgba(255,255,255,0.12)", "hillshade-accent-color": "rgba(0,0,0,0)" } });
  map.addSource("xfer", { type: "geojson", data: emptyFC() });
  map.addLayer({ id: "net", type: "line", source: "net", layout: { ...round, visibility: "none" }, paint: { "line-color": c.net, "line-width": byZoom(10, 0.5, 15, 2), "line-opacity": 0.45 } });
  map.addLayer({ id: "built", type: "line", source: "built", layout: round, paint: { "line-color": c.ink, "line-width": byZoom(10, 1.5, 15, 4) } });
  for (const k of ["h", "j"]) for (let tr = 1; tr <= 4; tr++) addImg(`B~${k}~${tr}`, crop(drawBuilding(k, tr)));
  for (const ty of ["farm", "factory", "port"]) addImg(`I~${ty}`, crop(drawIndustry(ty)));
  map.addLayer({ id: "bld", type: "symbol", source: "blocks", layout: {
    "icon-image": ["concat", "B~", ["get", "k"], "~", ["get", "tier"]], "icon-anchor": "bottom", "icon-padding": 0,
    "icon-size": byZoom(9, 0.45, 12, 0.62, 14, 0.85, 16, 1.2), "symbol-sort-key": ["-", 0, ["get", "v"]] },
    paint: { "icon-opacity": ["case", ["==", ["get", "served"], 1], 1, 0.42] } });
  map.addLayer({ id: "real", type: "line", source: "real", layout: { visibility: "none" }, paint: { "line-color": ["get", "color"], "line-width": 2, "line-opacity": 0.5, "line-dasharray": [2, 2] } });
  map.addLayer({ id: "catch", type: "circle", source: "catch", paint: { "circle-radius": metreRadius("rad"), "circle-color": c.ink, "circle-opacity": 0.06, "circle-stroke-color": c.ink, "circle-stroke-opacity": 0.4, "circle-stroke-width": 1 } });
  map.addLayer({ id: "routes-case", type: "line", source: "routes", layout: round, paint: { "line-color": c.ground, "line-width": byZoom(10, 3.5, 15, 8), "line-opacity": 0.9 } });
  map.addLayer({ id: "routes", type: "line", source: "routes", layout: round, paint: { "line-color": ["get", "color"], "line-width": byZoom(10, 2, 15, 4.5), "line-opacity": ["case", ["==", ["get", "dim"], 1], 0.3, 1] } });
  map.addLayer({ id: "selroute", type: "line", source: "selroute", layout: round, paint: { "line-color": ["get", "color"], "line-width": byZoom(10, 5, 15, 9) } });
  map.addLayer({ id: "xfer", type: "line", source: "xfer", minzoom: 12, layout: { "line-cap": "round" }, paint: { "line-color": c.ink, "line-width": 2, "line-opacity": 0.55, "line-dasharray": [0.1, 2] } });
  map.addLayer({ id: "draft", type: "line", source: "draft", paint: { "line-color": ["get", "color"], "line-width": 4, "line-dasharray": [1.5, 1.2] } });
  map.addLayer({ id: "piers", type: "circle", source: "piers", layout: { visibility: "none" }, paint: { "circle-radius": 9, "circle-color": c.paper, "circle-opacity": 0.7, "circle-stroke-color": MODES.FERRY.color, "circle-stroke-width": 2, "circle-stroke-opacity": 0.8 } });
  map.addLayer({ id: "ind", type: "symbol", source: "ind", layout: { "icon-image": ["concat", "I~", ["get", "type"]], "icon-anchor": "bottom", "icon-allow-overlap": true, "icon-ignore-placement": true,
    "icon-size": byZoom(9, 0.7, 13, 1, 16, 1.3) } });
  for (const k of ["road", "metro", "pier"]) for (const busy of [0, 1]) addImg(`S~${k}~${busy}`, drawStop(k, busy));
  map.addLayer({ id: "stops-sel", type: "circle", source: "stops", filter: ["==", ["get", "sel"], 1], paint: { "circle-radius": byZoom(10, 10, 15, 16), "circle-color": c.ink, "circle-opacity": 0.16 } });
  map.addLayer({ id: "stops", type: "symbol", source: "stops", layout: {
    "icon-image": ["concat", "S~", ["get", "kind"], "~", ["get", "busy"]], "icon-allow-overlap": true, "icon-ignore-placement": true,
    "icon-size": byZoom(9, ["match", ["get", "kind"], "road", 0.38, 0.62], 12, ["match", ["get", "kind"], "road", 0.62, 0.85], 15, ["match", ["get", "kind"], "road", 0.95, 1.1]),
    "symbol-sort-key": ["match", ["get", "kind"], "road", 0, 1] } });
  map.addLayer({ id: "draftpts", type: "circle", source: "draftpts", paint: { "circle-radius": 6.5, "circle-color": ["get", "color"], "circle-stroke-color": c.paper, "circle-stroke-width": 2 } });
  // names: districts when zoomed out (plain view only; the street map has its own), stations from mid zoom, bus stops only up close.
  // Each label is a small picture, so MapLibre hides the ones that would collide and they appear one by one as you zoom in.
  const label = (id, source, filter, minzoom, maxzoom, sort, offset = 10) => map.addLayer({ id, type: "symbol", source, minzoom, maxzoom, ...(filter ? { filter } : {}), layout: {
    "icon-image": ["concat", "L~", ["get", "lk"], "~", ["get", "label"]], "icon-anchor": "top", "icon-offset": [0, offset], "icon-padding": 3, "symbol-sort-key": sort } });
  if (fallback) label("lbl-dist", "dist", null, 10, 14.5, ["-", 0, ["get", "w"]], -9);
  label("lbl-ind", "ind", null, 11, 24, 0, 1);
  label("lbl-bus", "stops", ["==", ["get", "kind"], "road"], 14, 24, ["-", 0, ["get", "n"]]);
  label("lbl-rail", "stops", ["!=", ["get", "kind"], "road"], 10.5, 24, ["-", 0, ["get", "n"]], 11);
  map.addLayer({ id: "veh", type: "circle", source: "veh", paint: {
    "circle-radius": byZoom(10, ["*", ["get", "r"], 0.6], 15, ["*", ["get", "r"], 1.3]), "circle-color": ["get", "color"], "circle-stroke-color": c.paper, "circle-stroke-width": 1.4 } });
  refreshStatic(); refreshBuilt(); refreshBlocks(); refreshRoutes(); refreshStops(); refreshXfer(); refreshDraft(); applyLayers();
}
const src = (id) => (mapReady && map.getSource(id)) || null;
const setLayer = (id, prop, val, isLayout) => { if (mapReady && map.getLayer(id)) (isLayout ? map.setLayoutProperty(id, prop, val) : map.setPaintProperty(id, prop, val)); };
const vis = (id, on) => setLayer(id, "visibility", on ? "visible" : "none", true);

// which map layers each tool needs; everything else stays off so the map stays calm
function applyLayers() {
  vis("relief", !!tool && tool !== "list");
  vis("net", fallback || tool === "stop" || tool === "road" || (tool === "line" && MODES[lineMode].stop === "road"));
  vis("piers", (tool === "stop" && stopKind === "pier") || (tool === "line" && lineMode === "FERRY"));
  vis("real", showReal);
  const want = tool === "line" ? MODES[lineMode].stop : null, dim = want ? ["case", ["==", ["get", "kind"], want], 1, 0.28] : 1;
  for (const id of ["stops", "lbl-bus", "lbl-rail"]) setLayer(id, "icon-opacity", dim);
  refreshCatch();
}
function refreshStatic() {
  src("net")?.setData(feat({ type: "MultiLineString", coordinates: w.ge.filter((e) => !e.built && !e.dead).map((e) => e.pts) }));
  src("piers")?.setData(fc(w.piers.map((p) => point(p.lon, p.lat))));
  src("ind")?.setData(fc(w.industries.map((i) => point(i.lon, i.lat, { color: IND_COLOR[i.type], type: i.type, label: i.name, lk: i.type }))));
  src("dist")?.setData(fc(w.districts.map((d) => point(d.lon, d.lat, { label: d.name, lk: "dist", w: d.pop + d.jobs * 3 }))));
  src("real")?.setData(fc(w.real.map(([mode, , poly]) => feat({ type: "LineString", coordinates: decodePolyline(poly) }, { color: MODES[mode]?.color || "#0B5BA8" }))));
}
function refreshBuilt() { src("built")?.setData(feat({ type: "MultiLineString", coordinates: w.ge.filter((e) => e.built && !e.dead).map((e) => e.pts) })); }
function refreshBlocks() {
  const f = [], dx = 120 / (Math.cos(38.4 * Math.PI / 180) * 111320);
  for (const b of w.blocks) {
    const ht = tierOf(b.pop, HOME_TIERS), jt = tierOf(b.jobs, JOB_TIERS), both = ht && jt, served = b.stop >= 0 ? 1 : 0;
    if (ht) f.push(point(b.lon - (both ? dx : 0), b.lat, { k: "h", tier: ht, v: b.pop, served }));
    if (jt) f.push(point(b.lon + (both ? dx : 0), b.lat, { k: "j", tier: jt, v: b.jobs * 2.2, served }));
  }
  src("blocks")?.setData(fc(f));
}
function refreshCatch() {
  const s = sel?.t === "stop" && !w.stops[sel.id].dead ? w.stops[sel.id] : null;
  src("catch")?.setData(s ? point(s.lon, s.lat, { rad: STOPS[s.kind].radius }) : emptyFC());
}
function refreshRoutes() {
  const focus = sel?.t === "route" ? sel.id : null;
  src("routes")?.setData(fc([...w.routes.values()].map((r) => feat({ type: "LineString", coordinates: r.coords }, { id: r.id, color: r.m.color, dim: focus && focus !== r.id ? 1 : 0 }))));
  const r = focus && w.routes.get(focus);
  src("selroute")?.setData(r ? feat({ type: "LineString", coordinates: r.coords }, { color: r.m.color }) : emptyFC());
}
function refreshStops() {
  const live = w.liveStops, selId = sel?.t === "stop" ? sel.id : -1;
  src("stops")?.setData(fc(live.map((s) => point(s.lon, s.lat, { id: s.id, kind: s.kind, lk: s.kind, n: s.waitN + (s.kind === "road" ? 0 : 10000), sel: s.id === selId ? 1 : 0, busy: s.waitN >= 40 ? 1 : 0, label: s.name.replace(/~/g, "-") }))));
}
function refreshXfer() { // dotted links between stops of different kinds that people can walk between
  const seen = [], live = w.liveStops;
  for (const s of live) for (const v of s.walk) { const o = w.stops[v.to];
    if (o.kind !== s.kind && s.id < o.id) seen.push(feat({ type: "LineString", coordinates: [[s.lon, s.lat], [o.lon, o.lat]] })); }
  src("xfer")?.setData(fc(seen));
}
function refreshDraft() {
  let line = emptyFC(), pts = [];
  if (tool === "line") { const color = MODES[lineMode].color;
    pts = draft.map((id) => point(w.stops[id].lon, w.stops[id].lat, { color }));
    if (draftPlan) line = feat({ type: "LineString", coordinates: draftPlan.coords }, { color }); }
  else if (tool === "road") { const ink = THEME[theme].ink;
    if (roadA) pts.push(point(roadA[0], roadA[1], { color: ink }));
    if (roadB) { pts.push(point(roadB[0], roadB[1], { color: ink })); line = feat({ type: "LineString", coordinates: [roadA, roadB] }, { color: ink }); } }
  src("draft")?.setData(line); src("draftpts")?.setData(fc(pts));
}
let lastVeh = 0;
function refreshVehicles(now) {
  if (now - lastVeh < 33) return; lastVeh = now;
  const s = src("veh"); if (!s) return; const feats = [];
  for (const r of w.routes.values()) { const rad = r.mode === "BUS" || r.mode === "TRUCK" ? 4 : 6;
    for (const v of r.vehicles) { const p = w.pointAt(r, v.pos); feats.push(point(p[0], p[1], { color: r.m.color, r: rad })); } }
  s.setData(fc(feats));
}
function padding() {
  const sh = $("sheet"), open = !sh.hidden;
  if (wide()) return { top: 80, bottom: 100, left: open ? 370 : 40, right: 40 };
  return { top: 80, bottom: 80 + (open ? sh.offsetHeight : 0), left: 30, right: 30 };
}
function fit(points, maxZoom = 14.5) {
  if (!mapReady || !points.length) return;
  const b = new maplibregl.LngLatBounds(points[0], points[0]); for (const p of points) b.extend(p);
  map.fitBounds(b, { padding: padding(), maxZoom, duration: matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : 500 });
}
function nearest(list, pt, maxPx) {
  let best = null, bd = maxPx;
  for (const o of list) { const p = map.project([o.lon, o.lat]); const d = Math.hypot(p.x - pt.x, p.y - pt.y) - (o.kind && o.kind !== "road" ? 6 : 0); if (d < bd) { bd = d; best = o; } }
  return best;
}

// ------------------------------------------------------------------ taps on the map
function onMapClick(e) {
  if (!started) return;
  const at = [e.lngLat.lng, e.lngLat.lat], stop = nearest(w.liveStops, e.point, 22);
  if (tool === "stop") {
    if (stop && stop.kind === stopKind) { sel = { t: "stop", id: stop.id }; return redraw(); }
    const base = stop ? [stop.lon, stop.lat] : at;
    let r = w.placeStop(stopKind, base[0], base[1]); if (r.err && stop) r = w.placeStop(stopKind, at[0], at[1]);
    if (r.err) return err(r.err);
    lastStop = r.stop.id; sel = { t: "stop", id: r.stop.id }; changed(true);
    const x = r.stop.walk.map((v) => w.stops[v.to]).find((o) => o.kind !== r.stop.kind);
    toast(x ? t("tXfer", { name: r.stop.name, other: x.name, kind: kindName(x.kind).toLowerCase() }) : t("tStopOk", { name: r.stop.name }));
  } else if (tool === "road") {
    if (!roadA || roadB) { roadA = at; roadB = null; } else { const p = w.roadPlan(roadA, at); if (p.err) return err(p.err); roadB = at; }
    refreshDraft(); renderSheet();
  } else if (tool === "line") {
    const m = MODES[lineMode];
    let s = stop && stop.kind === m.stop ? stop : nearest(w.liveStops.filter((x) => x.kind === m.stop), e.point, 22);
    if (!s) return err(m.stop === "metro" ? "metroTap" : m.stop === "pier" ? "pierTap" : "busTap");
    addToDraft(s.id);
  } else {
    if (stop) { sel = { t: "stop", id: stop.id }; tool = null; return redraw(); }
    const ind = nearest(w.industries, e.point, 20); if (ind) { sel = { t: "ind", id: ind.id }; return redraw(); }
    const hit = map.queryRenderedFeatures([[e.point.x - 10, e.point.y - 10], [e.point.x + 10, e.point.y + 10]], { layers: ["routes"] });
    if (hit.length) { tool = "list"; sel = { t: "route", id: hit[0].properties.id }; openRoute = sel.id; return redraw(); }
    if (sel) { sel = null; redraw(); }
  }
}
function addToDraft(id) {
  if (draft[draft.length - 1] === id) return;
  draft.push(id);
  if (draft.length > 1) { const p = w.routePlan(lineMode, draft); if (p.err) { draft.pop(); return err(p.err); } draftPlan = p; }
  refreshDraft(); renderSheet();
}
function resetDraft() { draft = []; draftPlan = null; roadA = roadB = null; refreshDraft(); }
function setTool(next) {
  tool = tool === next ? null : next; resetDraft(); lastStop = null;
  if (tool !== "list") openRoute = null;
  if (tool === "line" || tool === "road") sel = null;
  if (tool === "list" && sel?.t !== "route") sel = null;
  redraw(); $("sheet").scrollTop = 0;
}
function redraw() {
  document.querySelectorAll("#tools button").forEach((b) => b.classList.toggle("on", b.dataset.tool === tool));
  applyLayers(); refreshRoutes(); refreshStops(); refreshDraft(); renderSheet();
}
function changed(stopsChanged) { // something was built or removed
  w.step(0.001); if (stopsChanged) { refreshCatch(); refreshXfer(); refreshBlocks(); }
  refreshBuilt(); refreshRoutes(); refreshStops(); refreshHud(); renderSheet(); save();
}

// ------------------------------------------------------------------ the sheet
const plate = (r) => `<span class="num" style="background:${r.m.color}" title="${t(r.mode)}">${esc(r.name)}</span>`;
const ends = (r) => `${esc(w.stops[r.stops[0].stop].name)} – ${esc(w.stops[r.stops[r.stops.length - 1].stop].name)}`;
const head = (title, sub) => `<div class="head"><h2>${title}${sub ? `<small>${sub}</small>` : ""}</h2><button class="shut" data-act="shut" aria-label="${t("cancel")}">${ICON.close}</button></div>`;
const canPay = (c) => w.free || w.money >= c;

function signature() {
  return [lang, terrainState, tool, sel?.t, sel?.id, openRoute, stopKind, lineMode, heat, draft.join("."), roadA, roadB, lastStop, w.routes.size, w.liveStops.length, w.free,
    sel?.t === "stop" ? [...(w.stops[sel.id]?.routes || [])].join(".") : ""].join("|");
}
function renderSheet() {
  sheetSig = signature(); const sh = $("sheet"); let h = "";
  if (tool === "stop") {
    const kinds = [["road", "kRoad"], ["metro", "kMetro"], ["pier", "kPier"]];
    h = `<div class="seg">${kinds.map(([k, key]) => `<button data-kind="${k}" class="${k === stopKind ? "on" : ""}">${t(key)}<small>${lira(STOPS[k].cost)}</small></button>`).join("")}</div>`;
    const s = lastStop != null && !w.stops[lastStop].dead ? w.stops[lastStop] : null;
    h += s ? `<p class="big">${esc(t("lastStop", { name: s.name, p: num(s.pop), j: num(s.jobs) }))}</p>` : `<p class="quiet">${t(stopKind === "road" ? "hRoad" : stopKind === "metro" ? "hMetro" : "hPier")}</p>`;
  } else if (tool === "line") {
    h = `<div class="seg modes">${Object.keys(MODES).map((m) => `<button data-mode="${m}" class="${m === lineMode ? "on" : ""}" style="--mc:${MODES[m].color}">${t(m)}</button>`).join("")}</div>`;
    const m = MODES[lineMode];
    if (!draft.length) h += `<p class="quiet">${t("hLine")}</p><p class="quiet">${[m.trackKm ? t("perKm", { c: lira(m.trackKm) }) : "", t("perVeh", { c: lira(m.veh) })].filter(Boolean).join(", ")}</p>`;
    else {
      h += `<p class="path">${draft.map((id) => esc(w.stops[id].name)).join(" → ")}</p>`;
      if (draftPlan) { const tr = draftPlan.terr, bits = [t("lineLen", { n: draft.length, km: km(draftPlan.len) })];
        if (tr?.sea > 50) bits.push(t(lineMode === "METRO" ? "tunnelSea" : "overSea", { km: km(tr.sea) }));
        if (lineMode === "METRO" && tr?.deep > 40) bits.push(t("tunnelHill", { m: Math.round(tr.deep / 10) * 10 }));
        h += `<p class="quiet">${bits.join(". ")}.</p>`; }
      if (lineMode === "METRO" && terrainState !== "on") h += `<p class="quiet">${t(terrainState === "loading" ? "terrainLoading" : "noTerrain")}</p>`;
      h += `<div class="acts">${draftPlan ? `<button class="primary" data-act="line-ok"${canPay(draftPlan.cost) ? "" : " disabled"}>${t("openLine", { c: lira(draftPlan.cost) })}</button>` : ""}
        <button class="plain" data-act="undo">${t("undo")}</button><button class="plain" data-act="cancel">${t("cancel")}</button></div>`;
    }
  } else if (tool === "road") {
    if (!roadA || !roadB) h = `<p class="big">${t(roadA ? "hRoadB" : "hRoadA")}</p><p class="quiet">${t("roadPrice", { c: lira(CFG.roadKm) })}</p>`;
    else { const p = w.roadPlan(roadA, roadB);
      h = `<p class="big">${t("roadLen", { km: km(p.len) })}${p.sea > 50 ? `, ${t("bridge", { km: km(p.sea) })}` : ""}</p><div class="acts"><button class="primary" data-act="road-ok"${canPay(p.cost) ? "" : " disabled"}>${t("buildRoad", { c: lira(p.cost) })}</button><button class="plain" data-act="cancel">${t("cancel")}</button></div>`; }
  } else if (tool === "list") {
    h = head(t("myLines")) + `<p class="quiet" id="summary"></p>`;
    h += w.routes.size ? [...w.routes.values()].map(routeRow).join("") : `<p class="quiet">${t("noLines")}</p>`;
    h += `<h3>${t("demand")}</h3><div id="demand"></div>`;
  } else if (sel?.t === "stop" && !w.stops[sel.id].dead) {
    const s = w.stops[sel.id], routes = [...s.routes].map((id) => w.routes.get(id));
    h = head(esc(s.name), kindName(s.kind)) + `<p class="big" id="s-wait"></p><p class="quiet">${t("catch", { p: num(s.pop), j: num(s.jobs) })}</p><p class="quiet" id="s-cargo"></p>`;
    h += routes.length ? `<div class="lines" style="margin:10px 0 4px">${routes.map((r) => `<button data-goto="${r.id}">${plate(r)}</button>`).join("")}</div>` : `<p class="quiet">${t("noLine")}</p>`;
    const xs = s.walk.map((v) => ({ o: w.stops[v.to], min: Math.round(v.cost) })).sort((a, b) => (a.o.kind === s.kind) - (b.o.kind === s.kind) || a.min - b.min).slice(0, 5);
    h += `<h3>${t("xfer")}</h3>` + (xs.length ? xs.map(({ o, min }) => `<div class="row" data-stop="${o.id}"><div class="what"><b>${esc(o.name)}</b><span>${kindName(o.kind)}, ${t("walkMin", { n: min })}</span></div></div>`).join("") : `<p class="quiet">${t("noXfer")}</p>`);
    h += `<p class="quiet" id="s-going" style="margin-top:10px"></p><div class="acts"><button class="primary" data-act="line-here">${t("lineHere")}</button><button class="plain danger" data-act="rm-stop">${t("rmStop")}</button></div>`;
  } else if (sel?.t === "ind") {
    const i = w.industries[sel.id];
    h = head(esc(i.name), t(i.type)) + `<p>${t(i.type === "farm" ? "iFarm" : i.type === "factory" ? "iFactory" : "iPort")}</p>
      <p class="quiet">${i.stop >= 0 ? t("iStop", { s: esc(w.stops[i.stop].name) }) : t("iNoStop")}</p><p class="quiet" id="i-stock"></p>`;
  }
  sh.hidden = !h; sh.innerHTML = h; demandAt = 0;
  document.documentElement.style.setProperty("--sheet-h", sh.hidden ? "0px" : sh.offsetHeight + "px");
  $("map").style.setProperty("--map-bottom", wide() ? "0px" : (61 + (sh.hidden ? 0 : sh.offsetHeight)) + "px");
  refreshSheetStats(performance.now());
}
function routeRow(r) {
  const open = openRoute === r.id;
  return `<div class="row${open ? " open" : ""}" data-route="${r.id}">${plate(r)}<div class="what"><b>${ends(r)}</b><span data-stat="${r.id}"></span></div>
    <div class="count"><button data-act="rem" aria-label="−">−</button><b data-veh="${r.id}">${r.vehicles.length}</b><button data-act="add" aria-label="+">+</button></div></div>
    ${open ? `<div class="more">${t("lineInfo", { mode: t(r.mode), n: r.stops.length, km: km(r.len), c: lira(r.m.veh) })}
      <div class="acts"><button class="plain danger" data-act="del" data-id="${r.id}" style="padding-left:0">${t("delLine")}</button></div></div>` : ""}`;
}
function refreshSheetStats(now) {
  const q = (s) => document.querySelectorAll(s);
  for (const e of q("[data-stat]")) { const r = w.routes.get(+e.dataset.stat);
    if (r) e.textContent = t("lineStat", { p: Math.round(r.loadEma * 100), n: num(r.boardings), c: lira(r.income) }); }
  for (const e of q("[data-veh]")) { const r = w.routes.get(+e.dataset.veh); if (r) e.textContent = r.vehicles.length; }
  for (const e of q('[data-act="add"]')) { const r = w.routes.get(+e.closest(".row").dataset.route); e.disabled = !r || !canPay(r.m.veh); }
  for (const e of q('[data-act="rem"]')) { const r = w.routes.get(+e.closest(".row").dataset.route); e.disabled = !r || r.vehicles.length <= 1; }
  const ok = document.querySelector('[data-act="line-ok"]'); if (ok && draftPlan) ok.disabled = !canPay(draftPlan.cost);
  if ($("summary")) $("summary").textContent = t("summary", { p: num(w.delivered), c: (w.covered * 100).toFixed(w.covered < 0.1 ? 1 : 0) });
  if ($("s-wait")) {
    const s = w.stops[sel.id]; $("s-wait").textContent = s.waitN ? t("waiting", { n: num(s.waitN) }) : t("nobody");
    const acc = ["produce", "goods"].filter((k) => s.accepts[k]).map((k) => t(k));
    const cargo = s.ind.length || s.cargo.produce + s.cargo.goods >= 1 ? t("store", { a: Math.floor(s.cargo.produce), b: Math.floor(s.cargo.goods) }) : "";
    $("s-cargo").textContent = [cargo, acc.length ? t("accepts", { x: acc.join(", ") }) : ""].filter(Boolean).join(" ");
    const c = new Map(); for (const g of s.wait) c.set(g.dest, (c.get(g.dest) || 0) + 1);
    const top = [...c].sort((a, b) => b[1] - a[1]).slice(0, 4).map(([d, n]) => `${w.stops[d].name} (${n})`);
    $("s-going").textContent = top.length ? t("goingTo", { x: top.join(", ") }) : "";
  }
  if ($("i-stock")) { const i = w.industries[sel.id]; $("i-stock").textContent = i.type === "factory" ? t("iStock", { n: Math.floor(i.stock) }) : ""; }
  if ($("demand") && now - demandAt > 3000) {
    demandAt = now; const list = w.needs(6);
    $("demand").innerHTML = list.length ? list.map((n) => `<div class="row" data-need="${n.a.id},${n.b.id}"><div class="what"><b>${esc(n.a.name)} – ${esc(n.b.name)}</b><span>${t("demandRow", { n: num(n.perHour) })}</span></div></div>`).join("") : `<p class="quiet">${t("noDemand")}</p>`;
  }
}
$("sheet").addEventListener("click", (e) => {
  const q = (s) => e.target.closest(s), act = q("[data-act]")?.dataset.act;
  if (q("[data-kind]")) { stopKind = q("[data-kind]").dataset.kind; lastStop = null; applyLayers(); return renderSheet(); }
  if (q("[data-mode]")) { lineMode = q("[data-mode]").dataset.mode; resetDraft(); applyLayers(); return renderSheet(); }
  if (q("[data-stop]")) { const o = w.stops[+q("[data-stop]").dataset.stop]; sel = { t: "stop", id: o.id }; redraw(); return mapReady && map.easeTo({ center: [o.lon, o.lat], duration: 400 }); }
  if (q("[data-goto]")) { tool = "list"; sel = { t: "route", id: +q("[data-goto]").dataset.goto }; openRoute = sel.id; redraw(); return fit(w.routes.get(sel.id).coords); }
  if (q("[data-need]")) { const [a, b] = q("[data-need]").dataset.need.split(",").map((i) => w.districts[+i]); return fit([[a.lon, a.lat], [b.lon, b.lat]], 13.5); }
  if (act === "shut") { if (tool === "list") tool = null; sel = null; openRoute = null; return redraw(); }
  if (act === "cancel") { resetDraft(); return renderSheet(); }
  if (act === "undo") { draft.pop(); draftPlan = draft.length > 1 ? w.routePlan(lineMode, draft) : null; refreshDraft(); return renderSheet(); }
  if (act === "road-ok") { const r = w.buildRoad(roadA, roadB); if (r.err) return err(r.err); toast(t("tRoadOk")); resetDraft(); return changed(false); }
  if (act === "line-ok") {
    const r = w.createRoute(lineMode, draft); if (r.err) return err(r.err);
    toast(t("tLineOk", { name: r.route.name })); resetDraft(); tool = "list"; sel = { t: "route", id: r.route.id }; openRoute = r.route.id; redraw(); return changed(false);
  }
  if (act === "line-here") { const s = w.stops[sel.id];
    lineMode = s.kind === "metro" ? "METRO" : s.kind === "pier" ? "FERRY" : MODES[lineMode].stop === "road" ? lineMode : "BUS";
    tool = "line"; sel = null; resetDraft(); draft = [s.id]; return redraw(); }
  if (act === "rm-stop") { if (!w.removeStop(sel.id)) return err("inUse"); sel = null; return changed(true); }
  if (act === "del") { w.deleteRoute(+q("[data-act]").dataset.id); sel = null; openRoute = null; return changed(false); }
  const row = q("[data-route]"); if (!row) return; const id = +row.dataset.route;
  if (act === "add") { if (!w.addVehicle(id)) err("money"); return changed(false); }
  if (act === "rem") { w.removeVehicle(id); return changed(false); }
  if (openRoute === id) { openRoute = null; sel = null; return redraw(); }
  openRoute = id; sel = { t: "route", id }; redraw(); fit(w.routes.get(id).coords);
});
document.querySelectorAll("#tools button").forEach((b) => (b.onclick = () => setTool(b.dataset.tool)));

// ------------------------------------------------------------------ top bar, toast, screens
function refreshHud() {
  $("cash").textContent = w.free ? "∞" : lira(w.money); $("cash").classList.toggle("neg", !w.free && w.money < 0);
  const [h, m] = w.clock; $("when").textContent = t("day", { d: w.day, h: String(h).padStart(2, "0") + ":" + String(m).padStart(2, "0") });
}
function refreshClock() {
  $("b-play").innerHTML = running ? ICON.pause : ICON.play; $("b-play").setAttribute("aria-label", t(running ? "pause" : "play"));
  $("b-speed").textContent = SPEEDS[speedIdx] + "×";
}
let toastTimer = 0;
function toast(text, warn = false) {
  const el = $("toast"); el.textContent = text; el.classList.toggle("warn", warn); el.hidden = false;
  clearTimeout(toastTimer); toastTimer = setTimeout(() => (el.hidden = true), warn ? 3500 : 2200);
}
$("b-play").onclick = () => { running = !running; refreshClock(); };
$("b-speed").onclick = () => { speedIdx = (speedIdx + 1) % SPEEDS.length; running = true; refreshClock(); };
const screen = (id, on) => $(id).classList.toggle("show", on);
function save() { if (started) store.set("izh-save", JSON.stringify({ ...w.serialize(), free: w.free })); }
function readSave() { try { const s = JSON.parse(store.get("izh-save")); return s && s.v === 2 && s.log.length ? s : null; } catch { return null; } }
function begin(saved) {
  newWorld(saved); screen("s-title", false); screen("s-menu", false); started = true; running = true; refreshClock();
  const pts = w.liveStops.map((s) => [s.lon, s.lat]); if (pts.length > 1) fit(pts, 13.5);
}
$("b-new").onclick = () => { store.del("izh-save"); begin(null); };
$("b-cont").onclick = () => begin(readSave());
$("b-menu").onclick = () => { running = false; refreshClock(); screen("s-menu", true); };
$("b-menu-x").onclick = () => { screen("s-menu", false); running = true; refreshClock(); };
$("b-restart").onclick = () => { store.del("izh-save"); begin(null); };
$("b-free").onclick = () => { w.free = !w.free; applyTexts(); save(); };
$("b-real").onclick = () => { showReal = !showReal; applyLayers(); applyTexts(); };
document.querySelectorAll(".b-lang").forEach((b) => (b.onclick = () => { lang = lang === "tr" ? "en" : "tr"; store.set("izh-lang", lang); applyTexts(); }));
$("b-theme").onclick = () => {
  theme = theme === "light" ? "dark" : "light"; store.set("izh-theme", theme); applyTheme(); applyTexts();
  if (map) { mapReady = false; map.setStyle(fallback ? fallbackStyle() : STYLES[theme], { diff: false }); }
};
addEventListener("keydown", (e) => {
  if (!started || $("s-menu").classList.contains("show")) return;
  if (e.code === "Space") { e.preventDefault(); $("b-play").click(); }
  else if (e.key >= "1" && e.key <= "3") { speedIdx = +e.key - 1; running = true; refreshClock(); }
  else if (e.key === "Escape") { if (draft.length || roadA) { resetDraft(); renderSheet(); } else if (sel || tool) { sel = null; tool = null; openRoute = null; redraw(); } }
});
addEventListener("visibilitychange", () => { if (document.hidden) save(); });
addEventListener("resize", () => { if (w) renderSheet(); });

// ------------------------------------------------------------------ game loop
function newWorld(saved) {
  w = new World(data); if (saved) { w.restore(saved); w.free = !!saved.free; }
  if (terrainFn) w.setTerrain(terrainFn);
  sel = null; tool = null; openRoute = null; lastStop = null; resetDraft();
  w.step(0.001);
  if (mapReady) { refreshBuilt(); refreshBlocks(); refreshRoutes(); refreshStops(); refreshXfer(); }
  redraw(); applyTexts();
}
let prev = 0, slow = 0, saveAt = 0;
function frame(now) {
  const dt = Math.min(0.1, (now - prev) / 1000 || 0); prev = now;
  if (running && started && !document.hidden) w.step(dt * SPEEDS[speedIdx] * GAME_MIN_PER_SEC);
  refreshVehicles(now);
  if (now - slow > 500) {
    slow = now; refreshHud(); refreshStops();
    if (signature() !== sheetSig) renderSheet(); else refreshSheetStats(now);
    if (now - saveAt > 15000) { saveAt = now; save(); }
  }
  requestAnimationFrame(frame);
}

applyTheme();
data = await (await fetch("data/world.json")).json();
w = new World(data);
loadTerrain(data.bbox).then((fn) => { terrainFn = fn; terrainState = fn ? "on" : "off"; if (fn) w.setTerrain(fn); renderSheet(); });
$("b-cont").hidden = !readSave(); $("b-new").disabled = false;
applyTexts(); refreshClock(); redraw(); initMap();
requestAnimationFrame(frame);
window.__game = { get world() { return w; }, CFG, MODES, metres, drawStop, drawLabel, drawBuilding, drawIndustry };
