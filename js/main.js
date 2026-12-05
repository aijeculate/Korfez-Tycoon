// Körfez Tycoon — map, build tools, interface and game loop. The rules live in sim.js.
import { sfx, unlockAudio, soundPrefs } from "./sound.js";
import { World, MODES, STOPS, CFG, INDUSTRY, BOOK, AIRPORT, CITIES, PLANE, ADS, DEFAULT_OPT, repBand, metres, decodePolyline, onRoad, EVENTS } from "./sim.js";
import { TEXT } from "./i18n.js";
import { loadTerrain, DEM_TILES } from "./terrain.js";
import { initPad } from "./pad.js";
import { NATIVE, APP, makeStore, offlineStyles, onBack, onPause, exitApp } from "./native.js";

const STYLES = { light: "https://tiles.openfreemap.org/styles/positron", dark: "https://tiles.openfreemap.org/styles/dark" };
const THEME = {
  light: { ground: "#eef0f1", ink: "#1d2733", paper: "#ffffff", net: "#7d8792", warn: "#c8540f" },
  dark:  { ground: "#151b22", ink: "#e9edf1", paper: "#1f2731", net: "#7d8792", warn: "#f08a4b" },
};
// label colours: rail and ferry names take their operator colour so they read apart from street and district names
const LABEL = {
  light: { ev: "#6d3a99", metro: "#2A52A3", pier: "#1D3C8F", airport: "#1d2733", want: "#c2410c", road: "#1d2733", dist: "#7d8792", ind: "#6b5232", farm: "#55701a", factory: "#6b5b4b", port: "#1D3C8F" },
  dark:  { ev: "#c9a6ea", metro: "#8fb0f0", pier: "#9fb4e6", airport: "#e9edf1", want: "#f08a4b", road: "#e9edf1", dist: "#8a95a1", ind: "#d7bf9c", farm: "#a8c25a", factory: "#c2b19f", port: "#9fb4e6" },
};
const GAME_MIN_PER_SEC = 2, SPEEDS = [1, 2, 4];
const ICON = {
  pause: '<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/></svg>',
  play: '<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor"><path d="M7 4.5v15a1 1 0 0 0 1.5.86l12-7.5a1 1 0 0 0 0-1.72l-12-7.5A1 1 0 0 0 7 4.5z"/></svg>',
  close: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="M6 6l12 12M18 6 6 18"/></svg>',
};
const $ = (id) => document.getElementById(id);
const EV_COL = { match: "#6d3a99", fair: "#6d3a99", concert: "#6d3a99", storm: "#3f5468" };
const store = await makeStore();   // a file inside the app, or the browser's storage on the web
const OFFLINE = await offlineStyles();   // the app carries its own map of İzmir
const styleFor = (th) => OFFLINE?.[th] || STYLES[th];

let lang = store.get("izh-lang") || "tr";
let theme = store.get("izh-theme") || (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
let data, w, map, mapReady = false, fallback = false;
let running = false, speedIdx = 0, started = false;
// what the player is doing: a tool, a selection, or the line list
let tool = null, sel = null, stopKind = "road", lineMode = "BUS", heat = "homes", openRoute = null;
let draft = [], draftUndo = [], draftNew = -1, draftPlan = null, editing = null, roadA = null, roadB = null, lastStop = null;
let terrainFn = null, terrainState = "loading";
let look = store.get("izh-look") || "zones";
let coAt = 0, mode = "build", peopleAt = 0, cashShown = null, cashSeen = null;
let optPref = (() => { try { return { ...DEFAULT_OPT, ...JSON.parse(store.get("izh-opt") || "{}") }; } catch { return { ...DEFAULT_OPT }; } })();
const REDUCED = matchMedia("(prefers-reduced-motion: reduce)");
const TOOLS = { build: ["stop", "line", "list"], people: ["wants", "districts", "inds", "subs"] };
const WANT = "#c2410c";   // demand lines and wishes share the colour of crowded stops: people waiting
let sheetSig = "", demandAt = 0;

const t = (k, v) => (TEXT[lang][k] ?? k).replace(/\{(\w+)\}/g, (_, n) => v?.[n] ?? "");
const num = (x) => Math.round(x).toLocaleString(lang === "tr" ? "tr-TR" : "en-US");
const lira = (x) => (x < 0 ? "−" : "") + "₺" + num(Math.abs(x));
const km = (m) => (m / 1000).toLocaleString(lang === "tr" ? "tr-TR" : "en-US", { maximumFractionDigits: 1, minimumFractionDigits: 1 });
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
const SIDE = "(min-width: 860px) and (min-height: 520px), (orientation: landscape) and (max-height: 519px) and (min-width: 560px)";
const LAND = "(orientation: landscape) and (max-height: 519px) and (min-width: 560px)";
const wide = () => matchMedia(SIDE).matches;   // panels on the side: computers, and phones held sideways
let hapticOn = store.get("izh-haptic") !== "0";
let soundOn = store.get("izh-sound") !== "0", soundVol = +(store.get("izh-vol") || 0.6);
soundPrefs(soundVol, soundOn);
addEventListener("pointerdown", unlockAudio, { passive: true }); addEventListener("keydown", unlockAudio);
const haptic = (ms = 8) => { if (hapticOn && navigator.vibrate) try { navigator.vibrate(ms); } catch {} };
const err = (code) => { sfx("error"); toast(t("e" + code[0].toUpperCase() + code.slice(1)), true); };
const indName = (i) => `${i.town} ${t("in_" + i.type)}`;
const cargoList = (cs) => cs.map((c) => t("c_" + c)).join(", ");
const cargoOr = (cs) => { const x = cs.map((c) => t("c_" + c)); return x.length < 2 ? x.join("") : x.slice(0, -1).join(", ") + " " + t("or") + " " + x.at(-1); };
const kindName = (k) => t({ road: "kRoad", truck: "kTruck", metro: "kMetro", pier: "kPier", airport: "kAirport" }[k]);
const motion = () => !REDUCED.matches;

// ------------------------------------------------------------------ texts and theme
function applyTexts() {
  document.documentElement.lang = lang;
  document.querySelectorAll("[data-t]").forEach((e) => (e.textContent = t(e.dataset.t)));
  $("b-credits").setAttribute("aria-label", t("creditsBtn"));
  $("f-q").placeholder = t("fPlaceholder"); $("b-find").setAttribute("aria-label", t("fFind"));
  document.querySelectorAll("[data-html]").forEach((e) => (e.innerHTML = t(e.dataset.html)));
  document.querySelectorAll(".b-lang").forEach((e) => (e.textContent = t("lang")));
  const setting = (id, label, val) => ($(id).innerHTML = `${t(label)}<span>${t(val)}</span>`);
  setting("b-theme", "theme", theme); setting("b-look", "lookH", look === "zones" ? "lookZones" : "lookRoofs"); setting("b-haptic", "haptic", hapticOn ? "on" : "off"); setting("b-sound", "sound", soundOn ? "on" : "off");
  $("b-vol").hidden = !soundOn; setting("b-vol", "volume", (lang === "tr" ? "%" : "") + Math.round(soundVol * 100) + (lang === "tr" ? "" : "%")); $("b-haptic").hidden = !navigator.vibrate; setting("b-free", "free", w?.free ? "on" : "off");
  $("keys").hidden = matchMedia("(pointer: coarse)").matches;
  if (typeof refreshInstall === "function") refreshInstall();
  if (w) { refreshHud(); refreshClock(); renderSheet(); refreshStops(); refreshStatic(); }
}
function applyTheme() {
  document.documentElement.dataset.theme = theme;
  document.querySelector('meta[name="theme-color"]').content = "#0b0b0c";   // the boards are dark in both themes
}
const fallbackStyle = () => ({ version: 8, sources: {}, layers: [{ id: "bg", type: "background", paint: { "background-color": THEME[theme].ground } }] });

// ------------------------------------------------------------------ marks drawn on canvas (no glyph server needed)
const fontsReady = Promise.race([Promise.all(["600 12px Overpass", "800 13px Overpass", "900 25px Doto"].map((f) => document.fonts?.load(f))).catch(() => {}), new Promise((r) => setTimeout(r, 1500))]);
fontsReady.then(() => document.documentElement.classList.add("fonts-ok"));   // the dot digits never flash in a stand-in font
const DPR = () => Math.min(2, Math.max(1, devicePixelRatio || 1));
function canvas(wd, ht) { const r = DPR(), c = document.createElement("canvas"); c.width = Math.ceil(wd * r); c.height = Math.ceil(ht * r); const x = c.getContext("2d"); x.scale(r, r); return [c, x]; }
const addImg = (id, c) => { if (mapReady && !map.hasImage(id)) map.addImage(id, c.getContext("2d").getImageData(0, 0, c.width, c.height), { pixelRatio: DPR() }); };
function drawLabel(kind, text) {
  const col = LABEL[theme][kind] || LABEL[theme].road, bold = kind === "metro" || kind === "pier";
  const strong = bold || kind === "want" || kind === "airport";
  const font = `${strong ? 800 : kind === "dist" ? 400 : 600} ${strong ? 13 : kind === "dist" ? 12.5 : 12}px Overpass, "Segoe UI", sans-serif`;
  const [, m] = canvas(1, 1); m.font = font; const tw = Math.ceil(m.measureText(text).width);
  const [c, x] = canvas(tw + 8, 19); x.font = font; x.textBaseline = "middle"; x.lineJoin = "round";
  x.strokeStyle = THEME[theme].ground; x.lineWidth = 3.5; x.strokeText(text, 4, 10); x.fillStyle = col; x.fillText(text, 4, 10);
  return c;
}
function drawEvent(kind) {
  const S = 28, [c, x] = canvas(S, S), m = S / 2;
  rrect(x, 2, 2, S - 4, S - 4, 6); x.fillStyle = EV_COL[kind]; x.fill(); x.lineWidth = 1.5; x.strokeStyle = THEME[theme].paper; x.stroke();
  x.strokeStyle = x.fillStyle = "#fff"; x.lineWidth = 1.8; x.lineCap = x.lineJoin = "round";
  if (kind === "match") { x.beginPath(); x.arc(m, m, 6.5, 0, 7); x.stroke(); x.beginPath(); x.moveTo(m, m - 3); x.lineTo(m + 3, m - 0.5); x.lineTo(m + 2, m + 3); x.lineTo(m - 2, m + 3); x.lineTo(m - 3, m - 0.5); x.closePath(); x.fill(); }
  else if (kind === "fair") { x.beginPath(); x.moveTo(m - 7, m + 6); x.lineTo(m, m - 6); x.lineTo(m + 7, m + 6); x.closePath(); x.stroke(); x.beginPath(); x.moveTo(m, m - 6); x.lineTo(m, m - 9); x.lineTo(m + 4, m - 8); x.stroke(); }
  else if (kind === "concert") { x.beginPath(); x.moveTo(m - 2, m + 5); x.lineTo(m - 2, m - 6); x.lineTo(m + 5, m - 8); x.lineTo(m + 5, m + 3); x.stroke(); x.beginPath(); x.arc(m - 4, m + 5, 2.4, 0, 7); x.arc(m + 3, m + 3, 2.4, 0, 7); x.fill(); }
  else { x.beginPath(); x.arc(m - 3, m - 1, 4, Math.PI * 0.9, Math.PI * 1.9); x.arc(m + 3, m - 1, 4, Math.PI * 1.2, Math.PI * 0.2); x.lineTo(m - 7, m + 3); x.stroke();
    x.beginPath(); x.moveTo(m, m + 2); x.lineTo(m - 2, m + 6); x.lineTo(m + 1, m + 6); x.lineTo(m - 1, m + 9); x.stroke(); }
  return c;
}
function rrect(x, a, b, wd, ht, r) { x.beginPath(); x.moveTo(a + r, b); x.arcTo(a + wd, b, a + wd, b + ht, r); x.arcTo(a + wd, b + ht, a, b + ht, r); x.arcTo(a, b + ht, a, b, r); x.arcTo(a, b, a + wd, b, r); x.closePath(); }
function drawStop(kind, busy) {
  const c0 = THEME[theme], S = 26, [c, x] = canvas(S, S), mid = S / 2;
  if (busy) { x.fillStyle = c0.warn; if (kind === "pier") { x.beginPath(); x.arc(mid, mid, 12.5, 0, 7); x.fill(); } else { rrect(x, 0.5, 0.5, S - 1, S - 1, kind === "road" || kind === "truck" ? 5 : 7); x.fill(); } }
  if (kind === "truck") { // loading bay: a brown tile with a crate
    rrect(x, mid - 8, mid - 8, 16, 16, 3); x.fillStyle = MODES.TRUCK.color; x.fill(); x.lineWidth = 1.5; x.strokeStyle = c0.paper; x.stroke();
    x.strokeStyle = "#fff"; x.lineWidth = 1.6; x.strokeRect(mid - 4, mid - 4, 8, 8); x.beginPath(); x.moveTo(mid - 4, mid - 1); x.lineTo(mid + 4, mid - 1); x.stroke();
  } else if (kind === "road") { // bus stop: a small square sign, so it never reads as a vehicle
    rrect(x, mid - 6, mid - 6, 12, 12, 2.5); x.fillStyle = c0.paper; x.fill(); x.lineWidth = 2.2; x.strokeStyle = c0.ink; x.stroke();
  } else if (kind === "metro") { // metro: blue tile with an M
    rrect(x, mid - 9.5, mid - 9.5, 19, 19, 4.5); x.fillStyle = MODES.METRO.color; x.fill(); x.lineWidth = 1.5; x.strokeStyle = c0.paper; x.stroke();
    x.fillStyle = "#fff"; x.font = "800 13px Overpass, sans-serif"; x.textAlign = "center"; x.textBaseline = "middle"; x.fillText("M", mid, mid + 1);
  } else if (kind === "airport") { // airport: dark tile with a plane
    rrect(x, mid - 10, mid - 10, 20, 20, 4.5); x.fillStyle = "#2b3340"; x.fill(); x.lineWidth = 1.5; x.strokeStyle = c0.paper; x.stroke();
    x.save(); x.translate(mid, mid); planePath(x, 0.62); x.fillStyle = "#fff"; x.fill(); x.restore();
  } else { // pier: round mark with waves
    x.beginPath(); x.arc(mid, mid, 9.5, 0, 7); x.fillStyle = MODES.FERRY.color; x.fill(); x.lineWidth = 1.5; x.strokeStyle = c0.paper; x.stroke();
    x.strokeStyle = "#fff"; x.lineWidth = 1.8; x.lineCap = "round";
    for (const dy of [-2.5, 2.5]) { x.beginPath(); x.moveTo(mid - 5.5, mid + dy); x.quadraticCurveTo(mid - 2.75, mid + dy - 2.5, mid, mid + dy); x.quadraticCurveTo(mid + 2.75, mid + dy + 2.5, mid + 5.5, mid + dy); x.stroke(); }
  }
  return c;
}

function planePath(x, k) { // a plane seen from above, nose up, centred on 0,0
  x.beginPath(); x.moveTo(0, -12 * k); x.lineTo(1.6 * k, -9 * k); x.lineTo(1.6 * k, -3 * k); x.lineTo(11 * k, 2 * k); x.lineTo(11 * k, 4.5 * k); x.lineTo(1.6 * k, 1.5 * k);
  x.lineTo(1.6 * k, 7 * k); x.lineTo(4.5 * k, 9.5 * k); x.lineTo(4.5 * k, 11 * k); x.lineTo(0, 10 * k); x.lineTo(-4.5 * k, 11 * k); x.lineTo(-4.5 * k, 9.5 * k); x.lineTo(-1.6 * k, 7 * k);
  x.lineTo(-1.6 * k, 1.5 * k); x.lineTo(-11 * k, 4.5 * k); x.lineTo(-11 * k, 2 * k); x.lineTo(-1.6 * k, -3 * k); x.lineTo(-1.6 * k, -9 * k); x.closePath();
}
function drawPlane() { const [c, x] = canvas(30, 30); x.translate(15, 15); planePath(x, 1.15); x.fillStyle = "#2b3340"; x.fill(); x.lineWidth = 1.4; x.strokeStyle = THEME[theme].paper; x.stroke(); return c; }
function drawWish() { // a speech bubble asking for a metro
  const [c, x] = canvas(30, 32); x.fillStyle = THEME[theme].paper; x.strokeStyle = WANT; x.lineWidth = 2;
  rrect(x, 2, 2, 26, 22, 6); x.fill(); x.stroke(); x.beginPath(); x.moveTo(10, 23); x.lineTo(9, 30); x.lineTo(17, 23); x.fill(); x.stroke();
  rrect(x, 7.5, 5.5, 15, 15, 3.5); x.fillStyle = MODES.METRO.color; x.fill(); x.fillStyle = "#fff"; x.font = "800 11px Overpass, sans-serif"; x.textAlign = "center"; x.textBaseline = "middle"; x.fillText("M", 15, 14);
  return c;
}
// zone colours every city-builder player knows (SimCity, Cities: Skylines): green homes, blue shops and offices, yellow industry
const BLD = { h: { fill: "#6dbb5e", edge: "#2f6b2a", win: "#eaf7e5" }, j: { fill: "#5b8fd8", edge: "#234a86", win: "#e7f0fc" } };
const ZONE_IND = "#f2d35b";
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
function drawRoof(kind) {
  const dark = theme === "dark", sh = dark ? "rgba(0,0,0,.45)" : "rgba(29,39,51,.18)";
  const W = { h: 16, a1: 24, a2: 32, j1: 26, j2: 34 }[kind], H = { h: 12, a1: 15, a2: 18, j1: 19, j2: 24 }[kind];
  const [c, x] = canvas(W + 3, H + 3);
  x.fillStyle = sh; x.fillRect(2, 2.5, W, H);   // a soft shadow to the south-east
  if (kind === "h") { x.fillStyle = "#c4643f"; x.fillRect(0, 0, W, H); x.fillStyle = "#a94f2e"; x.fillRect(0, H / 2, W, H / 2); x.fillStyle = "#e08a63"; x.fillRect(0, H / 2 - 0.5, W, 1); }
  else if (kind[0] === "a") { x.fillStyle = dark ? "#b7ab96" : "#eadfca"; x.fillRect(0, 0, W, H); x.strokeStyle = dark ? "#8f8470" : "#c9bba1"; x.lineWidth = 1; x.strokeRect(0.5, 0.5, W - 1, H - 1);
    const n = kind === "a2" ? 3 : 2; x.fillStyle = "#f7fbff"; x.strokeStyle = "#7d8a9b"; x.lineWidth = 0.8;   // solar water heaters
    for (let i = 0; i < n; i++) { const a = 3 + i * (W - 8) / n; x.fillRect(a, 3, (W - 8) / n - 2, H * 0.28); x.strokeRect(a, 3, (W - 8) / n - 2, H * 0.28); } }
  else { x.fillStyle = dark ? "#6d7a8a" : "#9aa7b8"; x.fillRect(0, 0, W, H); x.strokeStyle = dark ? "#55606e" : "#7d8a9b"; x.lineWidth = 1; x.strokeRect(0.5, 0.5, W - 1, H - 1);
    x.fillStyle = dark ? "#55606e" : "#7d8a9b"; x.fillRect(W * 0.22, H * 0.25, W * 0.2, H * 0.22); x.fillRect(W * 0.58, H * 0.55, W * 0.16, H * 0.2); }
  return c;
}
function crop(c) { // trim transparent margins so MapLibre's overlap test matches the drawing
  const d = c.getContext("2d").getImageData(0, 0, c.width, c.height).data; let x0 = c.width, y0 = c.height, x1 = -1, y1 = -1;
  for (let y = 0; y < c.height; y++) for (let x = 0; x < c.width; x++) if (d[(y * c.width + x) * 4 + 3] > 8) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
  if (x1 < 0) return c;
  const o = document.createElement("canvas"); o.width = x1 - x0 + 1; o.height = y1 - y0 + 1; o.getContext("2d").drawImage(c, -x0, -y0); return o;
}
const CAT_COL = { agri: "#8bc34a", mine: "#c9915e", make: "#5fa3e0", trade: "#c9a6ea" };
function drawIndustry(type) {
  const [c, x] = canvas(40, 38), g = 33, edge = "#2b2f36";
  x.fillStyle = CAT_COL[INDUSTRY[type]?.cat] || "#9aa2ab"; rrect(x, 3, g + 1, 34, 3.5, 1.75); x.fill();   // its group's colour, as a ground line
  x.shadowColor = "rgba(0,0,0,.35)"; x.shadowBlur = 2.5; x.translate(2, 0);
  const R = (col, a, b, wd, ht) => { x.fillStyle = col; x.fillRect(a, b, wd, ht); x.strokeRect(a, b, wd, ht); };
  const P = (col, pts) => { x.fillStyle = col; x.beginPath(); x.moveTo(...pts[0]); for (const q of pts.slice(1)) x.lineTo(...q); x.closePath(); x.fill(); x.stroke(); };
  const O = (col, cx, cy, r) => { x.fillStyle = col; x.beginPath(); x.arc(cx, cy, r, 0, 7); x.fill(); x.stroke(); };
  x.lineWidth = 1.4; x.strokeStyle = edge; x.lineJoin = "round"; x.lineCap = "round";
  const head = (heap) => { x.strokeStyle = "#3a3f47"; x.lineWidth = 1.8; x.beginPath(); x.moveTo(5, g); x.lineTo(10, g - 22); x.lineTo(15, g); x.moveTo(7, g - 11); x.lineTo(13, g - 11); x.stroke();
    O("#3a3f47", 10, g - 22, 2.5); x.strokeStyle = edge; x.lineWidth = 1.4; P(heap, [[17, g], [24, g - 11], [33, g]]); };
  switch (type) {
    case "farm": x.strokeStyle = "#6f8a1f"; x.lineWidth = 1.6; for (let i = 0; i < 4; i++) { x.beginPath(); x.moveTo(18 + i * 4, g); x.lineTo(22 + i * 4, g - 9); x.stroke(); }
      x.strokeStyle = edge; x.lineWidth = 1.4; P("#b5462d", [[3, g], [3, g - 11], [9.5, g - 18], [16, g - 11], [16, g]]); x.fillStyle = "#f4e7d0"; x.fillRect(7.5, g - 8, 4, 8); break;
    case "olive": for (const [cx, r] of [[9, 7], [24, 8]]) { x.fillStyle = "#6b5232"; x.fillRect(cx - 1.2, g - 9, 2.4, 9); O("#8a9a5b", cx, g - 12 - r / 2, r); } break;
    case "vineyard": for (let i = 0; i < 4; i++) { const a = 4 + i * 8; x.strokeStyle = "#6b5232"; x.beginPath(); x.moveTo(a, g); x.lineTo(a, g - 16); x.stroke(); x.strokeStyle = edge;
      O("#4e7a2c", a + 3, g - 14, 3.2); O("#7b3f8c", a + 3, g - 8, 2.2); } break;
    case "forest": for (const [cx, h] of [[7, 20], [18, 27], [29, 18]]) { x.fillStyle = "#6b5232"; x.fillRect(cx - 1, g - 5, 2, 5); P("#2f6b3a", [[cx - 6, g - 5], [cx, g - h], [cx + 6, g - 5]]); } break;
    case "quarry": P("#b9b2a5", [[2, g], [8, g - 12], [16, g - 12], [20, g - 6], [28, g - 6], [34, g]]); P("#8f877a", [[10, g], [14, g - 7], [22, g]]); break;
    case "coalmine": head("#2b2b2b"); break;
    case "oremine": head("#a2562f"); break;
    case "power": P("#c9ccd2", [[6, g], [9, g - 12], [7, g - 24], [21, g - 24], [19, g - 12], [22, g]]);
      x.fillStyle = "rgba(160,170,180,0.55)"; x.beginPath(); x.arc(14, g - 28, 4, 0, 7); x.arc(19, g - 30, 3, 0, 7); x.fill(); R("#9aa0a8", 24, g - 12, 9, 12); break;
    case "sawmill": P("#a3783f", [[2, g], [2, g - 12], [11, g - 18], [20, g - 12], [20, g]]); for (const [a, b] of [[25, g - 3], [31, g - 3], [28, g - 8]]) O("#c99a5b", a, b, 3); break;
    case "steel": R("#7d838c", 3, g - 14, 18, 14); R("#5d636c", 23, g - 27, 6, 27); x.fillStyle = "#e3792b"; x.fillRect(7, g - 8, 10, 4); break;
    case "factory": R("#8a8f98", 23, g - 26, 5, 14); P("#b9bcc2", [[3, g], [3, g - 10], [3, g - 17], [12, g - 10], [12, g - 17], [21, g - 10], [21, g - 17], [30, g - 10], [30, g]]); break;
    case "food": R("#d9d2c0", 3, g - 15, 22, 15); P("#5f8f3a", [[1, g - 15], [14, g - 22], [27, g - 15]]); O("#e0b33a", 30, g - 6, 4.5); break;
    case "toys": R("#c9c4d6", 2, g - 13, 18, 13); R("#d94141", 22, g - 8, 8, 8); R("#3c6fd1", 26, g - 16, 8, 8); R("#e8b830", 22, g - 24, 8, 8); break;
    case "cement": for (const a of [3, 13]) { R("#bfc3c9", a, g - 22, 8, 22); O("#bfc3c9", a + 4, g - 22, 4); } R("#9aa0a8", 23, g - 10, 11, 10); break;
    case "port": x.fillStyle = "#9fb0cf"; x.fillRect(3, g - 10, 17, 10); x.strokeRect(3, g - 10, 17, 10);
      x.strokeStyle = "#1D3C8F"; x.lineWidth = 2; x.beginPath(); x.moveTo(25, g); x.lineTo(25, g - 24); x.lineTo(13, g - 24); x.moveTo(25, g - 24); x.lineTo(31, g - 21); x.moveTo(16, g - 24); x.lineTo(16, g - 16); x.stroke(); break;
    case "greenhouse": for (const a of [2, 18]) { P("#d6e8e4", [[a, g], [a, g - 12], [a + 7, g - 19], [a + 14, g - 12], [a + 14, g]]);
      x.strokeStyle = "rgba(43,47,54,.45)"; x.beginPath(); x.moveTo(a + 7, g - 19); x.lineTo(a + 7, g); x.stroke(); x.strokeStyle = edge; } break;
    case "cotton": x.strokeStyle = "#6f8a1f"; for (const a of [6, 16, 26]) { x.beginPath(); x.moveTo(a, g); x.lineTo(a, g - 14); x.stroke(); }
      x.strokeStyle = edge; for (const [a, b] of [[6, g - 16], [16, g - 20], [26, g - 15], [11, g - 9], [21, g - 10]]) O("#f6f3ea", a, b, 3.6); break;
    case "dairy": P("#c8463a", [[3, g], [3, g - 12], [11, g - 19], [19, g - 12], [19, g]]); x.fillStyle = "#f4e7d0"; x.fillRect(8, g - 8, 6, 8);
      R("#d9dde2", 23, g - 22, 8, 22); O("#d9dde2", 27, g - 22, 4); break;
    case "fishery": x.fillStyle = "#7da3c9"; x.fillRect(1, g - 5, 34, 5); x.strokeRect(1, g - 5, 34, 5);
      P("#e8e2d4", [[6, g - 5], [9, g - 11], [27, g - 11], [30, g - 5]]); x.beginPath(); x.moveTo(17, g - 11); x.lineTo(17, g - 26); x.stroke();
      P("#f2f2f2", [[18, g - 25], [26, g - 13], [18, g - 13]]); break;
    case "scrapyard": P("#8b7a68", [[1, g], [7, g - 9], [12, g - 6], [17, g - 13], [24, g - 7], [34, g]]);
      x.strokeStyle = "#3a3f47"; x.lineWidth = 1.8; x.beginPath(); x.moveTo(27, g); x.lineTo(27, g - 26); x.lineTo(15, g - 26); x.moveTo(17, g - 26); x.lineTo(17, g - 19); x.stroke();
      x.strokeStyle = edge; x.lineWidth = 1.4; break;
    case "textile": R("#c7b8d6", 3, g - 14, 22, 14); for (let k = 0; k < 3; k++) P("#b0a0c4", [[3 + k * 7.3, g - 14], [3 + k * 7.3, g - 20], [10.3 + k * 7.3, g - 14]]);
      O("#e6a23c", 30, g - 7, 4); x.beginPath(); x.moveTo(26, g - 7); x.lineTo(34, g - 7); x.stroke(); break;
    case "logistics": R("#d4cfc4", 2, g - 16, 31, 16); for (const a of [6, 15, 24]) R("#9aa0a8", a, g - 10, 6, 10);
      x.fillStyle = "#8A5A1F"; x.fillRect(2, g - 19, 31, 3); x.strokeRect(2, g - 19, 31, 3); break;
    case "hotel": R("#f0e6d6", 6, g - 28, 22, 28); x.fillStyle = "#c0392b"; x.fillRect(6, g - 28, 22, 4); x.strokeRect(6, g - 28, 22, 4);
      x.fillStyle = "#2b2f36"; x.font = "800 11px Overpass, sans-serif"; x.textAlign = "center"; x.textBaseline = "middle"; x.fillText("H", 17, g - 13); break;
  }
  return c;
}
// ------------------------------------------------------------------ map
function initMap() {
  if (!window.maplibregl) { $("map").textContent = "MapLibre could not load."; return; }
  const b = data.bbox;
  map = new maplibregl.Map({ container: "map", style: styleFor(theme), center: [27.135, 38.425], zoom: 13, minZoom: 9, maxZoom: 17,
    maxBounds: [[b[0] - 0.3, b[1] - 0.2], [b[2] + 0.3, b[3] + 0.2]],
    attributionControl: false, dragRotate: false, pitchWithRotate: false, maxPitch: 0, fadeDuration: 0,
    doubleClickZoom: false, pixelRatio: Math.min(devicePixelRatio || 1, 2) });   // past 2x the extra pixels cost far more than they show   // quick taps place stops one after another; they must never zoom
  window.__mapgl = map;   // for the performance tests
  map.touchZoomRotate.disableRotation(); map.keyboard.disableRotation?.();
  // map credits live in a small "i" in the corner (see #credits), not in a strip that moves with the panel
  map.on("mousedown", () => openCredits(false)); map.on("touchstart", () => openCredits(false));
  const toFallback = () => { if (mapReady || fallback) return; fallback = true; map.setStyle(fallbackStyle()); toast(t("tFallback")); };
  map.on("error", toFallback);
  setTimeout(toFallback, 7000);
  map.on("style.load", async () => { await fontsReady; mapReady = true; addLayers(); if (w) refreshGoal(); });
  map.on("dragstart", () => { const sh = $("sheet"); if (!sh.hidden && sh.offsetHeight > 200) setPeek(true); });   // moving the map tucks a tall panel away
  map.on("styleimagemissing", (e) => { if (e.id.startsWith("L~")) { const [, kind, text] = e.id.split("~"); addImg(e.id, drawLabel(kind, text)); } });
  map.on("click", onMapClick);
  setupPad();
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
  for (const id of ["net", "built", "roofs", "roofpts", "dtint", "catch", "routes", "selroute", "draft", "draftpts", "piers", "apsite", "ind", "stops", "veh", "dist", "desire", "dpts", "wish", "planes", "pulse", "goal", "evs", "grow", "indlinks"]) map.addSource(id, { type: "geojson", data: emptyFC() });
  map.addSource("dem", { type: "raster-dem", tiles: [DEM_TILES], encoding: "terrarium", tileSize: 256, maxzoom: 13,
    attribution: "Yükseklik: Terrain Tiles (Mapzen, AWS)" });
  map.addLayer({ id: "relief", type: "hillshade", source: "dem", layout: { visibility: "none" }, paint: {
    "hillshade-exaggeration": 0.35, "hillshade-shadow-color": theme === "dark" ? "rgba(0,0,0,0.55)" : "rgba(29,39,51,0.32)",
    "hillshade-highlight-color": "rgba(255,255,255,0.12)", "hillshade-accent-color": "rgba(0,0,0,0)" } });
  map.addSource("xfer", { type: "geojson", data: emptyFC() });
  map.addLayer({ id: "net", type: "line", source: "net", minzoom: 12.5, layout: { ...round, visibility: "none" }, paint: { "line-color": c.net, "line-width": byZoom(10, 0.5, 15, 2), "line-opacity": 0.45 } });
  map.addLayer({ id: "built", type: "line", source: "built", layout: round, paint: { "line-color": c.ink, "line-width": byZoom(10, 1.5, 15, 4) } });
  // the city: one home picture and one workplace picture per neighbourhood, sized by how many people; the biggest win space when zoomed out
  map.addLayer({ id: "dtint", type: "fill", source: "dtint", layout: { visibility: "none" }, paint: { "fill-color": ["interpolate", ["linear"], ["get", "rep"], -1000, "#b3261e", -200, "#d9822b", 200, "#e3c454", 600, "#7cbf6b", 1000, "#2e9e5b"], "fill-opacity": 0.32 } });
  for (const k of ["h", "j"]) for (let tr = 1; tr <= 4; tr++) addImg(`B~${k}~${tr}`, crop(drawBuilding(k, tr)));
  for (const k of ["h", "a1", "a2", "j1", "j2"]) addImg(`R~${k}`, drawRoof(k));
  const roofLayout = { visibility: look === "roofs" ? "visible" : "none", "icon-image": ["concat", "R~", ["get", "k"]], "icon-rotate": ["get", "rot"], "icon-rotation-alignment": "map",
    "icon-allow-overlap": true, "icon-ignore-placement": true, "icon-size": byZoom(10, 0.16, 12, 0.26, 13, 0.4, 14, 0.62, 16, 0.95) };
  const roofPaint = { "icon-opacity": ["case", ["==", ["get", "s"], 1], 1, 0.6] };
  // zoomed out, only a few roofs per neighbourhood; the rest appear at street level
  map.addLayer({ id: "roofs-far", type: "symbol", source: "roofpts", maxzoom: 13, filter: ["==", ["get", "m"], 1], layout: roofLayout, paint: roofPaint });
  map.addLayer({ id: "roofs", type: "symbol", source: "roofpts", minzoom: 13, layout: roofLayout, paint: roofPaint });
  // no overlap checks (they ran for thousands of icons on every move and made icons pop in and out):
  // each icon has a fixed rank by size, and zoomed out only the bigger ones show
  map.addLayer({ id: "bld", type: "symbol", source: "roofs", filter: ["<=", ["get", "r"], ["step", ["zoom"], 0.2, 11, 0.35, 12, 0.6, 13, 1.01]],
    layout: { visibility: look === "zones" ? "visible" : "none", "icon-allow-overlap": true, "icon-ignore-placement": true,
    "icon-image": ["concat", "B~", ["get", "k"], "~", ["get", "tier"]], "icon-anchor": "bottom", "icon-padding": 0,
    "icon-size": byZoom(9, 0.45, 12, 0.62, 14, 0.85, 16, 1.15), "symbol-sort-key": ["-", 0, ["get", "v"]] },
    paint: { "icon-opacity": ["case", ["==", ["get", "s"], 1], 1, 0.5] } });
  for (const ty of Object.keys(INDUSTRY)) addImg(`I~${ty}`, crop(drawIndustry(ty)));
  for (const k of Object.keys(EVENTS)) addImg(`E~${k}`, drawEvent(k));
  addImg("P~plane", drawPlane()); addImg("W~metro", drawWish());
  map.addLayer({ id: "catch", type: "circle", source: "catch", paint: { "circle-radius": metreRadius("rad"), "circle-color": c.ink, "circle-opacity": 0.06, "circle-stroke-color": c.ink, "circle-stroke-opacity": 0.4, "circle-stroke-width": 1 } });
  map.addLayer({ id: "routes-case", type: "line", source: "routes", layout: round, paint: { "line-color": c.ground, "line-width": byZoom(10, 3.5, 15, 8), "line-opacity": 0.9 } });
  map.addLayer({ id: "routes", type: "line", source: "routes", layout: round, paint: { "line-color": ["get", "color"], "line-width": byZoom(10, 2, 15, 4.5), "line-opacity": ["case", ["==", ["get", "dim"], 1], 0.3, 1] } });
  map.addLayer({ id: "selroute", type: "line", source: "selroute", layout: round, paint: { "line-color": ["get", "color"], "line-width": byZoom(10, 5, 15, 9) } });
  map.addLayer({ id: "grow", type: "line", source: "grow", layout: round, paint: { "line-color": ["get", "color"], "line-width": byZoom(10, 2.5, 15, 5.5) } });
  map.addLayer({ id: "xfer", type: "line", source: "xfer", minzoom: 12, layout: { "line-cap": "round" }, paint: { "line-color": c.ink, "line-width": 2, "line-opacity": 0.55, "line-dasharray": [0.1, 2] } });
  // people mode: what people want, drawn as flowing lines between the two places, with pulsing ends
  map.addLayer({ id: "desire-case", type: "line", source: "desire", layout: { ...round, visibility: "none" }, paint: { "line-color": c.ground, "line-width": ["+", ["get", "w"], 3], "line-opacity": 0.85 } });
  map.addLayer({ id: "desire", type: "line", source: "desire", layout: { ...round, visibility: "none" }, paint: { "line-color": ["get", "color"], "line-width": ["get", "w"],
    "line-opacity": ["case", ["==", ["get", "dim"], 1], 0.15, 0.85], "line-dasharray": [0, 4, 3] } });
  map.addLayer({ id: "dpts-pulse", type: "circle", source: "dpts", filter: ["==", ["get", "sel"], 1], layout: { visibility: "none" }, paint: { "circle-radius": 10, "circle-color": "rgba(0,0,0,0)", "circle-stroke-color": ["get", "color"], "circle-stroke-width": 2, "circle-stroke-opacity": 0.5 } });
  map.addLayer({ id: "dpts", type: "circle", source: "dpts", layout: { visibility: "none" }, paint: { "circle-radius": ["case", ["==", ["get", "sel"], 1], 5.5, 3.5], "circle-color": ["get", "color"],
    "circle-stroke-color": c.ground, "circle-stroke-width": 1.5, "circle-opacity": ["case", ["==", ["get", "dim"], 1], 0.25, 1], "circle-stroke-opacity": ["case", ["==", ["get", "dim"], 1], 0.25, 1] } });
  map.addLayer({ id: "draft", type: "line", source: "draft", paint: { "line-color": ["get", "color"], "line-width": 4, "line-dasharray": [1.5, 1.2] } });
  map.addLayer({ id: "apsite", type: "circle", source: "apsite", layout: { visibility: "none" }, paint: { "circle-radius": 14, "circle-color": c.paper, "circle-opacity": 0.7, "circle-stroke-color": "#2b3340", "circle-stroke-width": 2, "circle-stroke-opacity": 0.8 } });
  map.addLayer({ id: "piers", type: "circle", source: "piers", layout: { visibility: "none" }, paint: { "circle-radius": 9, "circle-color": c.paper, "circle-opacity": 0.7, "circle-stroke-color": MODES.FERRY.color, "circle-stroke-width": 2, "circle-stroke-opacity": 0.8 } });
  map.addLayer({ id: "ind", type: "symbol", source: "ind", layout: { "icon-image": ["concat", "I~", ["get", "type"]], "icon-anchor": "bottom", "icon-allow-overlap": true, "icon-ignore-placement": true,
    "icon-size": byZoom(9, 0.5, 13, 0.75, 16, 1) }, paint: { "icon-opacity": ["case", ["boolean", ["get", "dim"], false], 0.25, 1] } });
  map.addLayer({ id: "indlinks", type: "line", source: "indlinks", layout: round, paint: { "line-color": ["get", "color"], "line-width": 2, "line-dasharray": [2, 2], "line-opacity": 0.85 } });
  for (const k of ["road", "truck", "metro", "pier", "airport"]) for (const busy of [0, 1]) addImg(`S~${k}~${busy}`, drawStop(k, busy));
  map.addLayer({ id: "stops-sel", type: "circle", source: "stops", filter: ["==", ["get", "sel"], 1], paint: { "circle-radius": byZoom(10, 10, 15, 16), "circle-color": c.ink, "circle-opacity": 0.16 } });
  map.addLayer({ id: "stops", type: "symbol", source: "stops", layout: {
    "icon-image": ["concat", "S~", ["get", "kind"], "~", ["get", "busy"]], "icon-allow-overlap": true, "icon-ignore-placement": true,
    "icon-size": byZoom(9, ["*", ["match", ["get", "kind"], ["road", "truck"], 0.38, 0.62], ["coalesce", ["get", "s"], 1]], 12, ["*", ["match", ["get", "kind"], ["road", "truck"], 0.62, 0.85], ["coalesce", ["get", "s"], 1]], 15, ["*", ["match", ["get", "kind"], ["road", "truck"], 0.95, 1.1], ["coalesce", ["get", "s"], 1]]),
    "symbol-sort-key": ["match", ["get", "kind"], ["road", "truck"], 0, 1] } });
  map.addLayer({ id: "draftpts", type: "circle", source: "draftpts", paint: { "circle-radius": ["case", ["==", ["get", "wp"], 1], 4.5, 6.5], "circle-color": ["case", ["==", ["get", "wp"], 1], c.paper, ["get", "color"]],
    "circle-stroke-color": ["case", ["==", ["get", "wp"], 1], ["get", "color"], c.paper], "circle-stroke-width": ["case", ["==", ["get", "wp"], 1], 2.5, 2] } });
  // names: districts when zoomed out (plain view only; the street map has its own), stations from mid zoom, bus stops only up close.
  // Each label is a small picture, so MapLibre hides the ones that would collide and they appear one by one as you zoom in.
  const label = (id, source, filter, minzoom, maxzoom, sort, offset = 10) => map.addLayer({ id, type: "symbol", source, minzoom, maxzoom, ...(filter ? { filter } : {}), layout: {
    "icon-image": ["concat", "L~", ["get", "lk"], "~", ["get", "label"]], "icon-anchor": "top", "icon-offset": [0, offset], "icon-padding": 3, "symbol-sort-key": sort } });
  if (fallback) label("lbl-dist", "dist", null, 10, 14.5, ["-", 0, ["get", "w"]], -9);
  label("lbl-ind", "ind", null, 11, 24, 0, 1);
  map.addLayer({ id: "evs", type: "symbol", source: "evs", layout: { "icon-image": ["concat", "E~", ["get", "kind"]], "icon-anchor": "center", "icon-allow-overlap": true, "icon-size": byZoom(9, 0.7, 13, 1) } });
  label("lbl-ev", "evs", null, 11, 24, -1, 13);
  label("lbl-bus", "stops", ["match", ["get", "kind"], ["road", "truck"], true, false], 14, 24, ["-", 0, ["get", "n"]]);
  label("lbl-rail", "stops", ["match", ["get", "kind"], ["road", "truck"], false, true], 10.5, 24, ["-", 0, ["get", "n"]], 11);
  map.addLayer({ id: "wish", type: "symbol", source: "wish", layout: { visibility: "none", "icon-image": "W~metro", "icon-anchor": "bottom", "icon-allow-overlap": true, "icon-size": byZoom(10, 0.8, 14, 1.1) } });
  map.addLayer({ id: "lbl-want", type: "symbol", source: "dpts", layout: { visibility: "none", "icon-image": ["concat", "L~", ["get", "lk"], "~", ["get", "label"]], "icon-anchor": "top", "icon-offset": [0, 10], "icon-padding": 2 } });
  map.addLayer({ id: "goal-line", type: "line", source: "goal", filter: ["==", ["geometry-type"], "LineString"], layout: round, paint: { "line-color": WANT, "line-width": 2.5, "line-dasharray": [1.5, 1.5], "line-opacity": 0.85 } });
  map.addLayer({ id: "goal-ring", type: "circle", source: "goal", filter: ["==", ["geometry-type"], "Point"], paint: { "circle-radius": 16, "circle-color": "rgba(194,65,12,0.12)", "circle-stroke-color": WANT, "circle-stroke-width": 3 } });
  map.addLayer({ id: "pulse", type: "circle", source: "pulse", paint: { "circle-radius": ["get", "r"], "circle-color": "rgba(0,0,0,0)", "circle-stroke-color": ["get", "color"], "circle-stroke-width": 2.5, "circle-stroke-opacity": ["get", "o"] } });
  map.addLayer({ id: "veh", type: "circle", source: "veh", paint: {
    "circle-radius": byZoom(10, ["*", ["get", "r"], 0.6], 15, ["*", ["get", "r"], 1.3]), "circle-color": ["get", "color"], "circle-stroke-color": c.paper, "circle-stroke-width": 1.4 } });
  map.addLayer({ id: "planes", type: "symbol", source: "planes", layout: { "icon-image": "P~plane", "icon-rotate": ["get", "h"], "icon-rotation-alignment": "map", "icon-allow-overlap": true, "icon-ignore-placement": true, "icon-size": byZoom(9, 0.7, 13, 1.1) } });
  stopsSig = "";   // a fresh map has no stops yet
  refreshStatic(); refreshBuilt(); refreshBlocks(); refreshRoutes(); refreshStops(); refreshXfer(); refreshDraft(); refreshPeople(true); applyLayers();
  setupVehLayer();
}
const src = (id) => (mapReady && map.getSource(id)) || null;
const setLayer = (id, prop, val, isLayout) => { if (mapReady && map.getLayer(id)) (isLayout ? map.setLayoutProperty(id, prop, val) : map.setPaintProperty(id, prop, val)); };
const vis = (id, on) => setLayer(id, "visibility", on ? "visible" : "none", true);

// which map layers each tool needs; everything else stays off so the map stays calm
function applyLayers() {
  const people = mode === "people";
  vis("relief", mode === "build" && (tool === "stop" && stopKind === "metro" || tool === "line" && lineMode === "METRO"));   // height only matters for metro
  vis("desire-case", false);
  for (const id of ["desire", "dpts", "dpts-pulse", "lbl-want"]) vis(id, people && (tool === "wants" || tool === "subs"));
  vis("wish", people && tool === "wants" && w.opt.metroWish);
  vis("dtint", people && tool === "districts");
  vis("apsite", tool === "stop" && stopKind === "airport");
  vis("net", fallback || tool === "stop" || tool === "road" || (tool === "line" && onRoad(MODES[lineMode].stop)));
  vis("piers", (tool === "stop" && stopKind === "pier") || (tool === "line" && lineMode === "FERRY"));
  for (const id of ["bld", "roofs", "roofs-far"]) vis(id, !hide.bld && (id === "bld" ? look !== "roofs" : look === "roofs"));
  vis("ind", !hide.ind); vis("lbl-ind", !hide.ind && (indView() || sel?.t === "ind")); vis("indlinks", sel?.t === "ind");
  if (mapReady && map.getLayer("ind")) map.setLayoutProperty("ind", "icon-size", indView() || sel?.t === "ind" ? byZoom(9, 0.75, 13, 1, 16, 1.25) : byZoom(9, 0.5, 13, 0.75, 16, 1));
  if (!indView()) indFocus = null; refreshInd();
  const want = tool === "line" ? MODES[lineMode].stop : null, dim = want ? ["case", ["==", ["get", "kind"], want], 1, 0.28] : 1;
  for (const id of ["stops", "lbl-bus", "lbl-rail"]) setLayer(id, "icon-opacity", dim);
  refreshCatch();
}
function refreshStatic() {
  src("net")?.setData(feat({ type: "MultiLineString", coordinates: w.ge.filter((e) => !e.built && !e.dead).map((e) => e.pts) }));
  src("piers")?.setData(fc(w.piers.map((p) => point(p.lon, p.lat))));
  src("apsite")?.setData(point(AIRPORT.lon, AIRPORT.lat));
  refreshInd();
  src("dist")?.setData(fc(w.districts.map((d) => point(d.lon, d.lat, { label: d.name, lk: "dist", w: d.pop + d.jobs * 3 }))));
}
// the industry view: which industries feed which, and partners of the chosen one joined by dashed lines
const indView = () => mode === "people" && tool === "inds";
let indFocus = null;   // a type picked from the chains list
function suppliers(type) { const need = INDUSTRY[type].in || []; return Object.keys(INDUSTRY).filter((k) => (INDUSTRY[k].out || []).some((c) => need.includes(c))); }
function buyers(type) { const out = INDUSTRY[type].out || []; return Object.keys(INDUSTRY).filter((k) => (INDUSTRY[k].in || []).some((c) => out.includes(c))); }
function partners(i) {
  const near = (types) => w.industries.filter((o) => o.active && o !== i && types.includes(o.type)).map((o) => ({ o, d: metres([o.lon, o.lat], [i.lon, i.lat]) })).sort((a, b) => a.d - b.d).slice(0, 3);
  return { from: near(suppliers(i.type)), to: near(buyers(i.type)) };
}
function refreshInd() {
  const selI = sel?.t === "ind" ? w.industries[sel.id] : null, P = selI ? partners(selI) : null;
  const keep = selI ? new Set([selI, ...P.from.map((x) => x.o), ...P.to.map((x) => x.o)]) : null;
  const fam = indFocus ? new Set([indFocus, ...suppliers(indFocus), ...buyers(indFocus)]) : null;
  src("ind")?.setData(fc(w.industries.filter((i) => i.active).map((i) => point(i.lon, i.lat, { type: i.type, label: indName(i), lk: "ind", dim: keep ? !keep.has(i) : fam ? !fam.has(i.type) : false }))));
  src("indlinks")?.setData(fc(P ? [...P.from.map((x) => feat({ type: "LineString", coordinates: [[x.o.lon, x.o.lat], [selI.lon, selI.lat]] }, { color: "#ffb020" })),
    ...P.to.map((x) => feat({ type: "LineString", coordinates: [[selI.lon, selI.lat], [x.o.lon, x.o.lat]] }, { color: "#7fd49b" }))] : []));
}
function chainsHtml() { // every industry that takes something in: who supplies it, what it makes, who buys that
  const n = (k) => w.industries.filter((i) => i.active && i.type === k).length, nm = (k) => `<span class="chip-c" style="--cc:${CAT_COL[INDUSTRY[k].cat]}">${t("ind_" + k)}</span>`;
  const rows = Object.keys(INDUSTRY).filter((k) => INDUSTRY[k].in).map((k) => {
    const sup = suppliers(k), buy = buyers(k), out = INDUSTRY[k].out || [], market = out.some((c) => c === "goods" || c === "food");
    return `<button class="chain${indFocus === k ? " on" : ""}" data-chain="${k}"><span class="links">${sup.map(nm).join(" ")}</span><span class="arrow">→</span>${nm(k)}<small> ${n(k)}</small>`
      + (out.length ? `<span class="arrow">→</span><span class="cargo">${out.map((c) => t("c_" + c)).join(", ")}</span>${buy.length || market ? `<span class="arrow">→</span><span class="links">${buy.map(nm).join(" ")}${market ? ` <span class="chip-c" style="--cc:#9aa2ab">${t("markets")}</span>` : ""}</span>` : ""}` : "") + `</button>`;
  });
  return `<p class="quiet">${t("chainsHelp")}</p><div class="cats">${Object.keys(CAT_COL).map((c) => `<span class="chip-c" style="--cc:${CAT_COL[c]}">${t("cat_" + c)}</span>`).join("")}</div>${rows.join("")}`;
}
function refreshBuilt() { src("built")?.setData(feat({ type: "MultiLineString", coordinates: w.ge.filter((e) => e.built && !e.dead).map((e) => e.pts) })); }
const MX = Math.cos(38.4 * Math.PI / 180) * 111320, MY = 110540;
function refreshBlocks() {
  if (look === "roofs") return refreshRoofs();
  src("roofpts")?.setData(emptyFC());
  zoneIcons();
}
function seeded(n) { let v = (n * 2654435761) >>> 0; return () => (v = (v * 1664525 + 1013904223) >>> 0) / 4294967296; }
function refreshRoofs() { // like the draft: a handful of roofs per neighbourhood, more where it is busier, none on the streets
  const f = [];
  for (const b of w.blocks) {
    const r = seeded(b.id + 1), s = b.stop >= 0 ? 1 : 0;
    const nH = Math.min(12, Math.round(b.pop / 260)), nJ = Math.min(7, Math.round(b.jobs / 180)), apt = Math.max(0, Math.min(0.9, (b.pop - 500) / 2200));
    for (let i = 0; i < nH + nJ; i++) {
      let lon, lat, k = 0;
      do { lon = b.lon + (r() - 0.5) * 390 / MX; lat = b.lat + (r() - 0.5) * 390 / MY; } while (++k < 5 && w.nearestRoad(lon, lat, 28));
      if (k >= 5) continue;   // every spot we tried sits on a street: leave it empty
      const kind = i >= nH ? (b.jobs > 1100 && r() < 0.5 ? "j2" : "j1") : r() < apt ? (b.pop > 2200 && r() < 0.5 ? "a2" : "a1") : "h";
      f.push(point(lon, lat, { k: kind, rot: (r() - 0.5) * 40, s, m: i % 3 === 0 ? 1 : 0 }));
    }
  }
  src("roofs")?.setData(emptyFC()); src("roofpts")?.setData(fc(f));
}
function zoneIcons() { // a home picture and a workplace picture per block, nudged apart; faded where no stop reaches yet
  const f = [], dx = 120 / MX;
  for (const b of w.blocks) {
    const ht = tierOf(b.pop, HOME_TIERS), jt = tierOf(b.jobs, JOB_TIERS), both = ht && jt, s = b.stop >= 0 ? 1 : 0;
    if (ht) f.push(point(b.lon - (both ? dx : 0), b.lat, { k: "h", tier: ht, v: b.pop, s }));
    if (jt) f.push(point(b.lon + (both ? dx : 0), b.lat, { k: "j", tier: jt, v: b.jobs * 2.2, s }));
  }
  const order = f.map((x, i) => [x.properties.v, i]).sort((a, b) => b[0] - a[0]);   // 0 = the biggest place, 1 = the smallest
  order.forEach(([, i], k) => { f[i].properties.r = k / Math.max(1, order.length - 1); });
  src("roofs")?.setData(fc(f));
}
function refreshCatch() {
  const s = sel?.t === "stop" && !w.stops[sel.id].dead ? w.stops[sel.id] : null;
  src("catch")?.setData(s ? point(s.lon, s.lat, { rad: STOPS[s.kind].radius }) : emptyFC());
}
const evLive = () => w.opt.events ? w.cityEv.filter((e) => !e.done) : [];
const hhmm = (t0) => { const m = Math.floor(t0 % 1440); return `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`; };
const evWhen = (e) => (Math.floor(e.start / 1440) > Math.floor(w.t / 1440) ? t("tomorrow") + " " : "") + hhmm(e.start);
function refreshEvents() {
  src("evs")?.setData(fc(evLive().map((e) => point(e.lon, e.lat, { id: e.id, kind: e.kind, lk: "ev", label: (w.t >= e.start - 120 && w.t < e.end + 90 ? t("evNow") : evWhen(e)) }))));
}
function refreshRoutes() {
  const focus = sel?.t === "route" ? sel.id : null;
  src("routes")?.setData(fc([...w.routes.values()].filter((r) => !hide[r.mode] && r.id !== grow?.id).map((r) => feat({ type: "LineString", coordinates: r.coords }, { id: r.id, color: r.m.color, dim: focus && focus !== r.id || !w.inService(r) ? 1 : 0 }))));
  const r = focus && w.routes.get(focus);
  src("selroute")?.setData(r ? feat({ type: "LineString", coordinates: r.coords }, { color: r.m.color }) : emptyFC());
}
// a stop turns "crowded" at 300 waiting and back only below 220, so the icon doesn't flicker while buses come and go
const crowded = new Set();
const busyOf = (s) => { if (s.waitN >= 300) crowded.add(s.id); else if (s.waitN < 220) crowded.delete(s.id); return crowded.has(s.id) ? 1 : 0; };
let stopsSig = "", stopsSigN = "", stopsAt = 0;
function refreshStops() {   // only sent to the map when something it shows has changed: every update makes the map redraw
  const live = w.liveStops, selId = sel?.t === "stop" ? sel.id : -1;
  const f = live.filter(stopShown).map((s) => point(s.lon, s.lat, { id: s.id, kind: s.kind, lk: s.kind,
    n: Math.round(Math.log2(s.waitN + 1)) + (onRoad(s.kind) ? 0 : 100),   // label priority: busier stops' names win; a rough size is enough
    sel: s.id === selId ? 1 : 0, busy: busyOf(s), label: s.name.replace(/~/g, "-"), s: pop && pop.id === s.id ? pop.s : 1 }));
  const sig = f.map((x) => { const q = x.properties; return `${q.id},${q.sel},${q.busy},${q.s},${q.label}`; }).join(";"), sigN = f.map((x) => x.properties.n).join(",");
  if (sig === stopsSig && (sigN === stopsSigN || performance.now() - stopsAt < 10000)) return;   // label order alone can wait 10 s
  stopsSig = sig; stopsSigN = sigN; stopsAt = performance.now();
  src("stops")?.setData(fc(f));
}
function refreshXfer() { // dotted links between stops of different kinds that people can walk between
  const seen = [], live = w.liveStops;
  for (const s of live) for (const v of s.walk) { const o = w.stops[v.to];
    if (o.kind !== s.kind && s.id < o.id) seen.push(feat({ type: "LineString", coordinates: [[s.lon, s.lat], [o.lon, o.lat]] })); }
  src("xfer")?.setData(fc(seen));
}
function arc(a, b, bend = 0.18) { // a gentle curve between two places, so lines that share an end don't overlap
  const dx = (b[0] - a[0]) * MX, dy = (b[1] - a[1]) * MY, mx = (a[0] + b[0]) / 2 - dy * bend / MX, my = (a[1] + b[1]) / 2 + dx * bend / MY, out = [];
  for (let i = 0; i <= 28; i++) { const u = i / 28, v = 1 - u; out.push([v * v * a[0] + 2 * u * v * mx + u * u * b[0], v * v * a[1] + 2 * u * v * my + u * u * b[1]]); }
  return out;
}
let wantSel = null;
// ---- finder: search and what the map shows, behind one button
let hide = (() => { try { return JSON.parse(store.get("izh-hide") || "{}"); } catch { return {}; } })();
const FILTERS = ["BUS", "TRAM", "METRO", "FERRY", "TRUCK", "bld", "ind"];
function stopShown(s) { return s.kind === "road" ? !(hide.BUS && hide.TRAM) : s.kind === "truck" ? !hide.TRUCK : s.kind === "metro" ? !hide.METRO : s.kind === "pier" ? !hide.FERRY : true; }
const fold = (x) => x.toLocaleLowerCase("tr").replace(/[ıi̇]/g, "i").replace(/ş/g, "s").replace(/ğ/g, "g").replace(/ü/g, "u").replace(/ö/g, "o").replace(/ç/g, "c");
function finderHits(q) {
  q = fold(q.trim()); if (!q) return [];
  const all = [...w.liveStops.map((o) => ({ t: "stop", o, name: o.name, sub: kindName(o.kind) })),
    ...[...w.routes.values()].map((o) => ({ t: "route", o, name: o.name, sub: `${t(o.mode)}, ${ends(o).replace(/<[^>]+>/g, "")}` })),
    ...w.industries.filter((i) => i.active).map((o) => ({ t: "ind", o, name: indName(o), sub: t("ind_" + o.type) })),
    ...w.districts.map((o) => ({ t: "district", o, name: o.name, sub: t("districtWord") })),
    ...evLive().map((o) => ({ t: "event", o, name: o.kind === "storm" ? t("ev_storm") : o.name, sub: `${t("ev_" + o.kind)}, ${evWhen(o)}` }))];
  const score = (x) => { const n = fold(x.name); return n.startsWith(q) ? 0 : n.includes(" " + q) ? 1 : n.includes(q) ? 2 : 9; };
  return all.map((x) => ({ ...x, s: score(x) })).filter((x) => x.s < 9).sort((a, b) => a.s - b.s || a.name.length - b.name.length).slice(0, 6);
}
function renderFinder() {
  const q = $("f-q").value, hits = finderHits(q);
  $("f-res").innerHTML = hits.map((x, i) => `<button class="f-hit" data-hit="${i}"><b>${esc(x.name)}</b><span>${esc(x.sub)}</span></button>`).join("") || (q.trim() ? `<p class="quiet">${t("fNone")}</p>` : "");
  $("f-res").hits = hits;
  const CC = { bld: ["#c9ced4", "#0b0b0c"], ind: ["#f2d35b", "#2b2410"] };
  $("f-chips").innerHTML = FILTERS.map((k) => `<button class="chip${hide[k] ? "" : " on"}" data-f="${k}" aria-pressed="${!hide[k]}" style="--cc:${(CC[k] || [MODES[k].color])[0]};--cc-ink:${(CC[k] || [0, "#ffffff"])[1]}">${t(k === "bld" ? "fBld" : k === "ind" ? "fInd" : k)}</button>`).join("");
  $("b-find").classList.toggle("dot", FILTERS.some((k) => hide[k]));
}
function openFinder(v) { $("finder").hidden = !v; if (v) { $("f-q").value = ""; renderFinder(); setTimeout(() => $("f-q").focus(), 30); } }
$("b-find").onclick = () => { if (started) openFinder($("finder").hidden); };
$("f-x").onclick = () => openFinder(false);
$("f-q").addEventListener("input", renderFinder);
$("f-q").addEventListener("keydown", (e) => { if (e.key === "Enter") $("f-res").querySelector(".f-hit")?.click(); if (e.key === "Escape") openFinder(false); });
$("finder").addEventListener("click", (e) => {
  const f = e.target.closest("[data-f]");
  if (f) { hide[f.dataset.f] = !hide[f.dataset.f]; store.set("izh-hide", JSON.stringify(hide)); renderFinder(); refreshRoutes(); refreshStops(); lastVeh = 0; refreshVehicles(performance.now()); applyLayers(); return; }
  const b = e.target.closest("[data-hit]"); if (!b) return; const x = $("f-res").hits[+b.dataset.hit]; openFinder(false);
  if (x.t === "route") { setMode("build"); tool = "list"; sel = { t: "route", id: x.o.id }; openRoute = x.o.id; redraw(); return fit(x.o.coords); }
  if (x.t === "district") { if (mode !== "people") setMode("people"); tool = "districts"; renderTools(false); sel = { t: "district", id: x.o.id }; applyLayers(); refreshPeople(true); }
  else sel = { t: x.t, id: x.o.id };
  redraw(); ring(x.o.lon, x.o.lat, THEME[theme].ink);
  if (mapReady) map.easeTo({ center: [x.o.lon, x.o.lat], zoom: Math.max(map.getZoom(), 14), duration: 600, padding: padding() });
});
function wantList() { return w.needs(8).map((n, i) => ({ id: "n" + n.a.id + "-" + n.b.id, a: n.a, b: n.b, n: n.perHour })); }
function refreshPeople(force) {
  if (!mapReady || (mode !== "people" && !force)) return;
  const lines = [], pts = [], put = (o, color) => pts.push(point(o.lon, o.lat, { color, label: o.label, lk: "want" }));
  if (tool === "wants") {
    const list = wantList(), top = Math.max(1, ...list.map((x) => x.n));
    for (const x of list) {
      const on = !wantSel || wantSel === x.id;
      const picked = wantSel === x.id, rank = lines.length;
      lines.push(feat({ type: "LineString", coordinates: arc([x.a.lon, x.a.lat], [x.b.lon, x.b.lat]) }, { w: picked ? 3.5 : 1 + 2 * x.n / top, color: WANT, dim: on ? 0 : 1, id: x.id }));
      const named = picked || (!wantSel && rank < 3);
      for (const e of [x.a, x.b]) pts.push(point(e.lon, e.lat, { color: WANT, label: named ? e.name : " ", lk: "want", sel: picked ? 1 : 0, dim: on ? 0 : 1 }));
    }
  } else if (tool === "subs") {
    for (const x of w.subs) { const [a, b] = subEnds(x), col = x.won ? "#2e7d4f" : "#b8860b";
      lines.push(feat({ type: "LineString", coordinates: arc(a, b, 0.22) }, { w: 4, color: col, dim: 0, id: "s" + x.id })); pts.push(point(a[0], a[1], { color: col, label: "", lk: "want" }), point(b[0], b[1], { color: col, label: "", lk: "want" })); }
  }
  src("desire")?.setData(fc(lines)); src("dpts")?.setData(fc(pts.map((q) => (q.properties.label ? q : { ...q, properties: { ...q.properties, label: " " } }))));
  src("wish")?.setData(fc(w.districts.filter((d) => d.wants && !w.metroOK(d)).map((d) => point(d.lon, d.lat, { id: d.id }))));
  if (tool === "districts") {
    const hw = 250 / MX, hh = 250 / MY;
    src("dtint")?.setData(fc(w.blocks.map((b) => feat({ type: "Polygon", coordinates: [[[b.lon - hw, b.lat - hh], [b.lon + hw, b.lat - hh], [b.lon + hw, b.lat + hh], [b.lon - hw, b.lat + hh], [b.lon - hw, b.lat - hh]]] }, { rep: w.districts[b.d].rep }))));
  }
}
// small animations on the map: flowing demand lines, pulsing ends, rings where the city grows
const DASH = [[0, 4, 3], [0.5, 4, 2.5], [1, 4, 2], [1.5, 4, 1.5], [2, 4, 1], [2.5, 4, 0.5], [3, 4, 0], [0, 0.5, 3, 3.5], [0, 1, 3, 3], [0, 1.5, 3, 2.5], [0, 2, 3, 2], [0, 2.5, 3, 1.5], [0, 3, 3, 1], [0, 3.5, 3, 0.5]];
let dashStep = -1, rings = [];
let animAt = 0;
function animateMap(now) {
  if (!mapReady) return;
  const tick = now - animAt > 80; if (tick) animAt = now;   // pulses and glows change ~12 times a second; each change redraws the map
  if (tick && mode === "people" && (tool === "wants" || tool === "subs") && motion()) {
    const st = Math.floor(now / 55) % DASH.length; if (st !== dashStep) { dashStep = st; setLayer("desire", "line-dasharray", DASH[st]); }
    const ph = (now % 1500) / 1500; setLayer("dpts-pulse", "circle-radius", 7 + 14 * ph); setLayer("dpts-pulse", "circle-stroke-opacity", 0.6 * (1 - ph));
  }
  if (grow) {
    const u = Math.min(1, (now - grow.t0) / 650), k = 1 - Math.pow(1 - u, 3), r = grow.r, end = r.len * k, pts = [r.coords[0]];
    for (let i = 1; i < r.coords.length && r.cum[i] <= end; i++) pts.push(r.coords[i]);
    if (k < 1) pts.push(w.pointAt(r, end));
    src("grow")?.setData(pts.length > 1 ? feat({ type: "LineString", coordinates: pts }, { color: r.m.color }) : emptyFC());
    if (u >= 1) { grow = null; src("grow")?.setData(emptyFC()); refreshRoutes(); }
  }
  if (tick && sel?.t === "route") setLayer("selroute", "line-opacity", 0.55 + 0.25 * Math.sin(now / 420));   // the chosen line breathes
  if (rings.length) {
    rings = rings.filter((g) => now - g.t0 < 1600);
    src("pulse")?.setData(fc(rings.map((g) => { const u = (now - g.t0) / 1600; return point(g.lon, g.lat, { r: 6 + 46 * Math.sqrt(u), o: 0.8 * (1 - u), color: g.color }); })));
  }
}
function growLine(r) { // a new line draws itself along its route
  if (!motion() || !mapReady) return; grow = { id: r.id, t0: performance.now(), r }; refreshRoutes(); }
function popStop(id) { const s = w.stops[id]; if (s) ring(s.lon, s.lat, THEME[theme].ink); }   // a ring, not a resize: resizing redrew every symbol
/** Is this screen point water on the map itself? true / false, or null when the map can't tell (plain fallback view). */
function waterAt(pt) {
  if (!mapReady || fallback) return null;
  try {
    const ids = (map.getStyle()?.layers || []).filter((l) => l["source-layer"] === "water" && l.type === "fill").map((l) => l.id); if (!ids.length) return null;
    return map.queryRenderedFeatures([[pt.x - 2, pt.y - 2], [pt.x + 2, pt.y + 2]], { layers: ids }).length > 0;
  } catch { return null; }
}
function ring(lon, lat, color) { if (motion()) rings.push({ lon, lat, color, t0: performance.now() }); }
function refreshDraft() {
  let line = emptyFC(), pts = [];
  if (tool === "line") { const color = MODES[lineMode].color;
    pts = draft.map((it) => typeof it === "number" ? point(w.stops[it].lon, w.stops[it].lat, { color, wp: 0 }) : point(it[0], it[1], { color, wp: 1 }));
    if (draftPlan) line = feat({ type: "LineString", coordinates: draftPlan.coords }, { color }); }
  else if (tool === "road") { const ink = THEME[theme].ink;
    if (roadA) pts.push(point(roadA[0], roadA[1], { color: ink }));
    if (roadB) { pts.push(point(roadB[0], roadB[1], { color: ink })); line = feat({ type: "LineString", coordinates: [roadA, roadB] }, { color: ink }); } }
  src("draft")?.setData(line); src("draftpts")?.setData(fc(pts));
}
let lastVeh = 0, vehKey = "", vehN = 0, grow = null, pop = null;
// Vehicles and planes are drawn on their own transparent canvas above the map. Before, every vehicle step was sent
// to the map, which then redrew the whole city (streets, labels, thousands of icons) up to 120 times a second.
// Now the map only redraws when it moves or changes; the moving things redraw about 30 times a second, and in step
// with the map while it is being panned or zoomed.
let vcv = null, vctx = null, vW = 0, vH = 0, vR = 1, planeImg = null, vehFit = null, vehHooked = false;
function setupVehLayer() {
  if (vcv) vcv.remove();
  vcv = document.createElement("canvas"); vcv.id = "vehcv"; map.getCanvasContainer().appendChild(vcv); vctx = vcv.getContext("2d");
  const fit = () => { const c = map.getContainer(); vR = Math.min(devicePixelRatio || 1, 2); vW = c.clientWidth; vH = c.clientHeight;
    vcv.width = Math.round(vW * vR); vcv.height = Math.round(vH * vR); vcv.style.width = vW + "px"; vcv.style.height = vH + "px"; drawMovers(); };
  vehFit = fit; fit(); planeImg = drawPlane();
  if (!vehHooked) { vehHooked = true; map.on("resize", () => vehFit?.()); map.on("render", drawMovers); }   // the map moved: redraw in the same frame
}
const lerpZ = (z, z0, a, z1, b) => a + (b - a) * Math.max(0, Math.min(1, (z - z0) / (z1 - z0)));
function drawMovers() {
  if (!vctx || !w || !mapReady) return;
  const x = vctx; x.setTransform(vR, 0, 0, vR, 0, 0); x.clearRect(0, 0, vW, vH);
  const z = map.getZoom(), k = lerpZ(z, 10, 0.6, 15, 1.3), M = 20, paper = THEME[theme].paper;
  x.lineWidth = 1.4; x.strokeStyle = paper;
  for (const r of w.routes.values()) {
    if (hide[r.mode] || !r.vehicles.length) continue;
    const rad = (r.mode === "BUS" || r.mode === "TRUCK" ? 4 : 6) * k; x.fillStyle = r.m.color; x.beginPath();
    for (const v of r.vehicles) { const p = map.project(w.pointAt(r, v.pos)); if (p.x < -M || p.y < -M || p.x > vW + M || p.y > vH + M) continue;
      x.moveTo(p.x + rad, p.y); x.arc(p.x, p.y, rad, 0, Math.PI * 2); }
    x.fill(); x.stroke();
  }
  if (planeImg && w.planes.length) { const sz = 30 * lerpZ(z, 9, 0.7, 13, 1.1);
    for (const pl of w.planes) { const q = w.planeAt(pl); if (!q) continue; const p = map.project([q[0], q[1]]);
      x.save(); x.translate(p.x, p.y); x.rotate((q[2] || 0) * Math.PI / 180); x.drawImage(planeImg, -sz / 2, -sz / 2, sz, sz); x.restore(); } }
}
let drawnT = -1;
function refreshVehicles(now) {
  if (now - lastVeh < 33) return;   // at most about 30 times a second; while the map moves, every frame (drawMovers on render)
  const key = w.t + "|" + w.log.length + "|" + w.planes.length; if (lastVeh && key === vehKey) return;   // paused: nothing has moved
  if (lastVeh && vehKey.split("|")[1] === String(w.log.length) && !w.planes.length && drawnT >= 0 && mapReady) {
    // nothing built or removed: skip the redraw until the fastest vehicle could have moved a quarter of a pixel on screen
    const mpp = 78271.52 * Math.cos(38.43 * Math.PI / 180) / 2 ** map.getZoom(), fastest = Math.max(1, ...[...w.routes.values()].filter((r) => r.vehicles.length && !hide[r.mode]).map((r) => r.m.speed));
    if ((w.t - drawnT) * fastest / mpp < 0.25) return;
  }
  lastVeh = now; vehKey = key; drawnT = w.t; drawMovers();
}
function padding() {
  const sh = $("sheet"), open = !sh.hidden;
  if (matchMedia(LAND).matches) return { top: 64, bottom: 24, left: open ? Math.min(340, innerWidth * 0.44) + 30 : 30, right: 100 };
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
  for (const o of list) { const p = map.project([o.lon, o.lat]); const d = Math.hypot(p.x - pt.x, p.y - pt.y) - (o.kind && !onRoad(o.kind) ? 6 : 0); if (d < bd) { bd = d; best = o; } }
  return best;
}

// ------------------------------------------------------------------ taps on the map
function onMapClick(e) {
  if (!started) return;
  const at = [e.lngLat.lng, e.lngLat.lat], stop = nearest(w.liveStops, e.point, 22);
  if (tool !== "stop" && tool !== "line") { const ev = nearest(evLive(), e.point, 22); if (ev) { sel = { t: "event", id: ev.id }; return redraw(); } }
  if (tool === "stop") {
    if (stop && stop.kind === stopKind) { sel = { t: "stop", id: stop.id }; return redraw(); }
    const base = stop ? [stop.lon, stop.lat] : at;
    const wet = stopKind === "metro" ? waterAt(e.point) : null, o = wet === null ? undefined : { land: !wet, water: wet };
    let r = w.placeStop(stopKind, base[0], base[1], o); if (r.err && stop) r = w.placeStop(stopKind, at[0], at[1], o);
    if (r.err) return err(r.err);
    lastStop = r.stop.id; sel = { t: "stop", id: r.stop.id }; popStop(r.stop.id); haptic(); sfx("stop", stopKind); changed(true);
    const x = r.stop.walk.map((v) => w.stops[v.to]).find((o) => o.kind !== r.stop.kind);
    toast(x ? t("tXfer", { name: r.stop.name, other: x.name, kind: kindName(x.kind).toLowerCase() }) : t("tStopOk", { name: r.stop.name }));
  } else if (tool === "road") {
    if (!roadA || roadB) { roadA = at; roadB = null; } else { const p = w.roadPlan(roadA, at); if (p.err) return err(p.err); roadB = at; }
    refreshDraft(); renderSheet();
  } else if (tool === "line") {
    const m = MODES[lineMode];
    let s = stop && stop.kind === m.stop ? stop : nearest(w.liveStops.filter((x) => x.kind === m.stop), e.point, 22);
    if (!s && !onRoad(m.stop) && draft.length) return addToDraft([+at[0].toFixed(5), +at[1].toFixed(5)]);
    if (!s) return err(m.stop === "metro" ? "metroTap" : m.stop === "pier" ? "pierTap" : m.stop === "truck" ? "truckTap" : "busTap");
    if (editing && !draft.includes(s.id)) return insertIntoDraft(s.id);   // a new stop on a line being changed slots in where it fits
    addToDraft(s.id);
  } else if (mode === "people" && tool === "districts") {
    const d = w.districtAt(at[0], at[1]); sel = { t: "district", id: d.id }; ring(d.lon, d.lat, THEME[theme].ink); return redraw();
  } else if (mode === "people" && tool === "wants") {
    const hit = map.queryRenderedFeatures([[e.point.x - 12, e.point.y - 12], [e.point.x + 12, e.point.y + 12]], { layers: ["desire"] });
    if (hit.length) { wantSel = hit[0].properties.id; refreshPeople(); return renderSheet(); }
    const d = nearest(w.districts.filter((x) => x.wants && !w.metroOK(x)), e.point, 24); if (d) { sel = { t: "district", id: d.id }; tool = "districts"; return redraw(); }
    if (wantSel) { wantSel = null; refreshPeople(); renderSheet(); }
  } else {
    if (stop) { sel = { t: "stop", id: stop.id }; if (mode === "build") tool = null; return redraw(); }
    const ind = hide.ind ? null : nearest(w.industries.filter((i) => i.active), e.point, 20); if (ind) { sel = { t: "ind", id: ind.id }; return redraw(); }
    const hit = map.queryRenderedFeatures([[e.point.x - 10, e.point.y - 10], [e.point.x + 10, e.point.y + 10]], { layers: ["routes"] });
    if (hit.length) { tool = "list"; sel = { t: "route", id: hit[0].properties.id }; openRoute = sel.id; return redraw(); }
    if (sel) { sel = null; redraw(); }
  }
}
function planDraft() { // a draft that ends on a bend point is drawn but can't be opened yet
  if (draft.length < 2) return null;
  const p = editing ? w.reshapePlan(editing, draft, true) : w.routePlan(lineMode, draft, true);
  return p.err ? p : { ...p, open: typeof draft[draft.length - 1] !== "number" || draft.filter((x) => typeof x === "number").length < 2 };
}
function addToDraft(id) {
  if (draft[draft.length - 1] === id) return;
  if (typeof id !== "number" && draft.length - draft.filter((x) => typeof x === "number").length >= 40) return err("bends");
  const before = draft.slice(); draft.push(id);
  const p = planDraft(); if (p && p.err) { draft = before; return err(p.err); }
  draftUndo.push(before); draftPlan = p; sfx("draft");
  refreshDraft(); renderSheet();
}
// where a stop adds the least detour: between two neighbours, or at either end of a line that isn't a loop
function insertAt(items, id) {
  const P = (it) => (typeof it === "number" ? [w.stops[it].lon, w.stops[it].lat] : it), x = P(id), nums = items.filter((v) => typeof v === "number");
  const ring = nums.length >= 4 && nums[0] === nums[nums.length - 1];
  let best = Infinity, at = items.length;
  for (let i = 0; i + 1 < items.length; i++) { const a = P(items[i]), b = P(items[i + 1]), c = metres(a, x) + metres(x, b) - metres(a, b); if (c < best) { best = c; at = i + 1; } }
  if (!ring && items.length) { const c0 = metres(x, P(items[0])), c1 = metres(P(items[items.length - 1]), x);
    if (c0 < best) { best = c0; at = 0; } if (c1 < best) { best = c1; at = items.length; } }
  return at;
}
function insertIntoDraft(id) {
  const before = draft.slice(); draft.splice(insertAt(draft, id), 0, id);
  const p = planDraft(); if (p && p.err) { draft = before; return err(p.err); }
  draftUndo.push(before); draftPlan = p; sfx("draft"); haptic(8); draftNew = id;
  const st = w.stops[id]; ring(st.lon, st.lat, MODES[lineMode].color);
  toast(t("tInserted", { name: w.stops[id].name }));
  refreshDraft(); renderSheet();
}
function startEdit(r) { // change a line's route: its stops and bends become the draft again
  resetDraft(); tool = "line"; lineMode = r.mode; editing = r.id; sel = null; openRoute = null;
  draft = (r.items || r.shape || r.stops.map((x) => x.stop)).slice(); const p = planDraft(); draftPlan = p && !p.err ? p : null;
}
function resetDraft() { draft = []; draftUndo = []; draftNew = -1; draftPlan = null; editing = null; roadA = roadB = null; refreshDraft(); }
const TOOL_ICON = {
  stop: '<path d="M9 22V3"/><rect x="9" y="3" width="10" height="8" rx="1.5"/><path d="M6 22h6"/>',
  line: '<circle cx="5" cy="18" r="2.4"/><circle cx="19" cy="6" r="2.4"/><path d="M7.2 16.8C11 15 9.5 9 16.8 7.2"/>',
  road: '<path d="M6 22 9.5 2M18 22 14.5 2"/><path d="M12 4v3M12 11v3M12 18v3"/>',
  list: '<path d="M9 6h11M9 12h11M9 18h11"/><path d="M4 6h.5M4 12h.5M4 18h.5" stroke-width="3"/>',
  wants: '<circle cx="5" cy="17" r="2.4"/><circle cx="19" cy="7" r="2.4"/><path d="M7 15.5c3-6 7-8 10-7.5" stroke-dasharray="2.2 2.6"/>',
  districts: '<path d="M3 6l6-2 6 2 6-2v14l-6 2-6-2-6 2z"/><path d="M9 4v14M15 6v14"/>',
  inds: '<path d="M3 21V11l5 3V11l5 3V7l5 3v11z"/><path d="M17 7V3h3v8"/>',
  subs: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5v9M9.5 10a2.5 2 0 0 1 2.5-2h.6a2.2 2 0 0 1 0 4h-1.2a2.2 2 0 0 0 0 4h.6a2.5 2 0 0 0 2.5-2"/>',
};
const MODE_ICON = {
  build: '<path d="M14 4l6 6-3 3-6-6z"/><path d="M11 7l-8 8a2 2 0 0 0 3 3l8-8"/>',
  people: '<circle cx="8" cy="8" r="3"/><circle cx="17" cy="9" r="2.5"/><path d="M2.5 20c.6-4 3-6 5.5-6s4.9 2 5.5 6M14 20c.4-3 1.6-4.6 3-4.6s3.1 1.6 3.5 4.6"/>',
};
const svg = (d) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
function renderTools(animate) {
  $("b-mode").innerHTML = `${svg(MODE_ICON[mode])}<span>${t(mode === "build" ? "modeBuild" : "modePeople")}</span>`;
  $("b-mode").setAttribute("aria-label", t(mode === "build" ? "toPeople" : "toBuild"));
  const ts = $("toolset"); ts.innerHTML = TOOLS[mode].map((k) => `<button data-tool="${k}" class="${tool === k ? "on" : ""}">${svg(TOOL_ICON[k])}<span>${t("t_" + k)}</span></button>`).join("");
  if (animate && motion()) { ts.classList.remove("swap", "swap-back"); void ts.offsetWidth; ts.classList.add(mode === "people" ? "swap" : "swap-back"); }
}
function setMode(m) {
  mode = m; sel = null; openRoute = null; wantSel = null; resetDraft(); lastStop = null;
  tool = null; renderTools(true); refreshPeople(true); redraw();
}
$("b-mode").addEventListener("click", () => sfx("tick"));
$("b-mode").onclick = () => setMode(mode === "build" ? "people" : "build");
$("toolset").addEventListener("click", (e) => { const b = e.target.closest("[data-tool]"); if (b) setTool(b.dataset.tool); });
$("readout").onclick = () => { if (!started) return; tool = tool === "company" ? null : "company"; sel = null; coAt = 0; redraw(); };
function setTool(next) {
  sfx("tick");
  tool = tool === next ? null : next; resetDraft(); lastStop = null; wantSel = null; if (tool === "districts" || tool === "wants" || tool === "subs") refreshPeople(true);
  if (tool !== "list") openRoute = null;
  if (tool === "line" || tool === "road" || tool === "wants" || tool === "subs" || tool === "districts" || tool === "inds") sel = null;
  if (tool === "list" && sel?.t !== "route") sel = null;
  redraw(); $("sheet").scrollTop = 0;
}
function redraw() {
  document.querySelectorAll("#toolset button").forEach((b) => b.classList.toggle("on", b.dataset.tool === tool));
  applyLayers(); refreshRoutes(); refreshStops(); refreshDraft(); renderSheet(); if (goal && !goalAlive()) refreshGoal();
}
function changed(stopsChanged) { // something was built or removed
  w.step(0.001); if (stopsChanged) { refreshCatch(); refreshXfer(); refreshBlocks(); }
  refreshBuilt(); refreshRoutes(); refreshStops(); refreshHud(); renderSheet(); save();
}

// ------------------------------------------------------------------ the sheet
const plate = (r) => `<span class="num" style="background:${r.m.color}" title="${t(r.mode)}">${esc(r.name)}</span>`;
const ends = (r) => r.ring ? `${esc(w.stops[r.stops[0].stop].name)} ↻ ${t("ringTag")}` : `${esc(w.stops[r.stops[0].stop].name)} – ${esc(w.stops[r.stops[r.stops.length - 1].stop].name)}`;
const SVC_ICON = { // one button that steps day → night → 24 hours
  day: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M2 12h2M20 12h2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg>',
  night: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z"/></svg>',
  all: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>' };
const svcOf = (r) => r.svc || (r.night ? "night" : "day");
const head = (title, sub) => `<div class="head"><h2>${title}${sub ? `<small>${sub}</small>` : ""}</h2><button class="shut" data-act="shut" aria-label="${t("cancel")}">${ICON.close}</button></div>`;
const canPay = (c) => w.free || w.money >= c;

function signature() {
  return [lang, terrainState, mode, wantSel, tool, sel?.t, sel?.id, openRoute, stopKind, lineMode, heat, editing, draft.join("."), roadA, roadB, lastStop, w.routes.size, w.liveStops.length, w.free,
    sel?.t === "stop" ? [...(w.stops[sel.id]?.routes || [])].join(".") : ""].join("|");
}
function renderSheet() {
  sheetSig = signature(); const sh = $("sheet"); let h = "";
  if (tool === "stop") {
    const kinds = [["road", "kRoad"], ["truck", "kTruck"], ["metro", "kMetro"], ["pier", "kPier"], ["airport", "kAirport"]];
    h = `<div class="seg">${kinds.map(([k, key]) => `<button data-kind="${k}" class="${k === stopKind ? "on" : ""}">${t(key)}<small>${lira(STOPS[k].cost)}</small></button>`).join("")}</div>`;
    const s = lastStop != null && !w.stops[lastStop].dead ? w.stops[lastStop] : null;
    h += s ? `<p class="big">${esc(t("lastStop", { name: s.name, p: num(s.pop), j: num(s.jobs) }))}</p>` : `<p class="quiet">${t({ road: "hRoad", truck: "hTruck", metro: "hMetro", pier: "hPier", airport: "hAirport" }[stopKind])}</p>`;
  } else if (tool === "line") {
    h = editing ? `<p class="big">${t("editing", { name: esc(w.routes.get(editing)?.name || "") })}</p>` : `<div class="seg modes">${Object.keys(MODES).map((m) => `<button data-mode="${m}" class="${m === lineMode ? "on" : ""}" style="--mc:${MODES[m].color}">${t(m)}</button>`).join("")}</div>`;
    const m = MODES[lineMode];
    if (!draft.length) h += `<p class="quiet">${t("hLine")}</p><p class="quiet">${[m.trackKm ? t("perKm", { c: lira(m.trackKm) }) : "", t("perVeh", { c: lira(m.veh) })].filter(Boolean).join(", ")}</p>`;
    else {
      const nAll = draft.filter((x) => typeof x === "number").length, nS = new Set(draft.filter((x) => typeof x === "number")).size, nB = draft.length - nAll;
      h += `<p class="path">${draft.filter((x) => typeof x === "number").map((id) => id === draftNew ? `<span class="fresh">${esc(w.stops[id].name)}</span>` : esc(w.stops[id].name)).join(" → ")}${typeof draft[draft.length - 1] !== "number" ? " → …" : ""}</p>`;
      if (!onRoad(MODES[lineMode].stop)) h += `<p class="quiet">${t("hBend")}</p>`;
      if (editing) h += `<p class="quiet">${t("hInsert")}</p>`; else if (nS >= 3 && !draftPlan?.ring) h += `<p class="quiet">${t("hRing")}</p>`;
      if (draftPlan) { const tr = draftPlan.terr, bits = [t("lineLen", { n: nS, km: km(draftPlan.len) })];
        if (nB) bits.push(t("bends", { n: nB }));
        if (tr?.sea > 50) bits.push(t(lineMode === "METRO" ? "tunnelSea" : "overSea", { km: km(tr.sea) }));
        if (lineMode === "METRO" && tr?.deep > 40) bits.push(t("tunnelHill", { m: Math.round(tr.deep / 10) * 10 }));
        h += `<p class="quiet">${bits.join(". ")}.</p>`; }
      if (lineMode === "METRO" && terrainState !== "on") h += `<p class="quiet">${t(terrainState === "loading" ? "terrainLoading" : "noTerrain")}</p>`;
      const ready = draftPlan && !draftPlan.open;
      h += `<div class="acts">${ready ? `<button class="primary" data-act="line-ok"${canPay(draftPlan.cost) ? "" : " disabled"}>${t(editing ? "saveShape" : "openLine", { c: lira(draftPlan.cost) })}</button>` : draftPlan?.open && draft.length > 1 ? `<button class="primary" disabled>${t("endAtStop")}</button>` : ""}
        <button class="plain" data-act="undo">${t("undo")}</button><button class="plain" data-act="cancel">${t("cancel")}</button></div>`;
    }
  } else if (tool === "road") {
    if (!roadA || !roadB) h = `<p class="big">${t(roadA ? "hRoadB" : "hRoadA")}</p><p class="quiet">${t("roadPrice", { c: lira(CFG.roadKm) })}</p>`;
    else { const p = w.roadPlan(roadA, roadB);
      h = `<p class="big">${t("roadLen", { km: km(p.len) })}${p.sea > 50 ? `, ${t("bridge", { km: km(p.sea) })}` : ""}</p><div class="acts"><button class="primary" data-act="road-ok"${canPay(p.cost) ? "" : " disabled"}>${t("buildRoad", { c: lira(p.cost) })}</button><button class="plain" data-act="cancel">${t("cancel")}</button></div>`; }
  } else if (tool === "company") {
    h = head(t("tCompany")) + `<div id="co"></div>`;
  } else if (tool === "wants" && !sel) {
    h = wantsHtml();
  } else if (tool === "subs" && !sel) {
    h = head(t("t_subs")) + `<div id="co"></div>`;
  } else if (sel?.t === "event" && w.cityEv.find((x) => x.id === sel.id)) {
    const e = w.cityEv.find((x) => x.id === sel.id), st = e.kind === "storm" ? -1 : w.evStop(e);
    h = head(esc(e.kind === "storm" ? t("ev_storm") : e.name), t("ev_" + e.kind)) + `<p class="big">${e.kind === "storm" ? t("evStormWhen", { h: evWhen(e), n: EVENTS.storm.hours }) : t("evWhen", { h: evWhen(e), n: num(e.crowd) })}</p>`
      + (e.kind === "storm" ? `<p class="quiet">${t("evStormHelp")}</p>` : `<p class="quiet">${st >= 0 ? t("evStop", { s: esc(w.stops[st].name) }) : t("evNoStop")}</p><p class="quiet" id="ev-came"></p>`);
  } else if (sel?.t === "district") {
    h = districtHtml(w.districts[sel.id]);
  } else if (tool === "inds" && sel?.t !== "ind") {
    h = head(t("t_inds")) + chainsHtml();
  } else if (tool === "districts") {
    h = `<p class="big">${t("districtsHint")}</p>` + (w.opt.reputation ? "" : `<p class="quiet">${t("repOff")}</p>`);
  } else if (tool === "list") {
    h = head(t("myLines")) + `<p class="quiet" id="summary"></p>`;
    h += w.routes.size ? `<div class="board"><div class="brow bhead"><span>${t("colLine")}</span><span>${t("colRoute")}</span><span class="r">${t("colFull")}</span><span class="r">${t("colProfit")}</span></div>${[...w.routes.values()].map(routeRow).join("")}</div>` : `<p class="quiet">${t("noLines")}</p>`;
  } else if (sel?.t === "stop" && !w.stops[sel.id].dead) {
    const s = w.stops[sel.id], routes = [...s.routes].map((id) => w.routes.get(id));
    const truck = s.kind === "truck";
    h = head(esc(s.name), kindName(s.kind)) + `<p class="big" id="s-wait"${truck ? " hidden" : ""}></p>` + (w.opt.ratings ? `<div class="meter"><span>${t("rating")}</span><div class="track"><i id="s-rate"></i></div><b id="s-ratev"></b></div><p class="quiet" id="s-ratewhy"></p>` : "")
      + `<p class="quiet">${truck ? t("catchTruck", { j: num(s.jobs) }) : t("catch", { p: num(s.pop), j: num(s.jobs) })}</p><p class="quiet" id="s-cargo"></p>`;
    if (s.kind === "airport") h += airportHtml();
    h += routes.length ? `<div class="board deps" id="s-deps" data-live>${departures(s)}</div>` : `<p class="quiet">${t("noLine")}</p>`;
    const xs = s.walk.map((v) => ({ o: w.stops[v.to], min: Math.round(v.cost) })).sort((a, b) => (a.o.kind === s.kind) - (b.o.kind === s.kind) || a.min - b.min).slice(0, 5);
    if (!truck) h += `<h3>${t("xfer")}</h3>` + (xs.length ? xs.map(({ o, min }) => `<div class="row" data-stop="${o.id}"><div class="what"><b>${esc(o.name)}</b><span>${kindName(o.kind)}, ${t("walkMin", { n: min })}</span></div></div>`).join("") : `<p class="quiet">${t("noXfer")}</p>`);
    if (s.wk?.length) h += `<h3>${t("workInd")}</h3>` + s.wk.map((i) => `<div class="row" data-ind="${i.id}"><div class="what"><b>${esc(indName(i))}</b><span>${t("iWorkers", { n: num(i.jobs) })}</span></div></div>`).join("");
    if (s.ind.length) h += `<h3>${t("nearInd")}</h3>` + s.ind.map((i) => `<div class="row" data-ind="${i.id}"><div class="what"><b>${esc(indName(i))}</b><span>${t("ind_" + i.type)}</span></div></div>`).join("");
    const near = [...w.routes.values()].filter((r) => MODES[r.mode].stop === s.kind && !s.routes.has(r.id))
      .map((r) => ({ r, d: Math.min(...r.coords.filter((_, i) => i % 4 === 0 || i === r.coords.length - 1).map((c) => metres(c, [s.lon, s.lat]))) }))
      .filter((o) => o.d < 4000).sort((a, b) => a.d - b.d).slice(0, 4);
    if (near.length) h += `<h3>${t("joinLine")}</h3>` + near.map(({ r, d }) => `<div class="row" data-act="join" data-id="${r.id}">${plate(r)}<div class="what"><b>${ends(r)}</b><span>${t("joinAway", { km: km(d) })}</span></div></div>`).join("");
    h += `<p class="quiet" id="s-going" style="margin-top:10px"></p><div class="acts"><button class="primary" data-act="line-here">${t("lineHere")}</button><button class="plain danger" data-act="rm-stop">${t("rmStop")}</button></div>`;
  } else if (sel?.t === "ind") {
    const i = w.industries[sel.id];
    const sp = INDUSTRY[i.type];
    h = head(esc(indName(i)), t("cat_" + sp.cat)) + (sp.out ? `<p>${t("iProduces", { x: cargoList(sp.out) })}</p>` : "") + (sp.in ? `<p>${t("iAccepts", { x: cargoList(sp.in) })}</p>` : "") + (sp.out && !sp.rate ? `<p class="need" id="i-need"></p>` : "")
      + (sp.guests ? `<p class="quiet">${t("iHotel")}</p>` : "")
      + (w.opt.workers ? `<div class="meter"><span>${t("staff")}</span><div class="track"><i id="i-staff"></i></div><b id="i-staffv"></b></div><p class="quiet" id="i-work"></p>` : "")
      + `<p class="quiet">${i.stop >= 0 ? t("iStop", { s: esc(w.stops[i.stop].name) }) : t("iNoStop")}</p><p class="quiet" id="i-stock"></p>`;
    const P = partners(i), prow = (x) => `<div class="row" data-ind="${x.o.id}"><span class="dot" style="background:${CAT_COL[INDUSTRY[x.o.type].cat]}"></span><div class="what"><b>${esc(indName(x.o))}</b><span>${t("ind_" + x.o.type)}, ${km(x.d)} km</span></div></div>`;
    if (P.from.length) h += `<h3><span class="key" style="background:#ffb020"></span>${t("pFrom")}</h3>` + P.from.map(prow).join("");
    if (P.to.length) h += `<h3><span class="key" style="background:#7fd49b"></span>${t("pTo")}</h3>` + P.to.map(prow).join("");
  }
  const inList = tool === "list" && (!sel || sel.t === "route");   // opening and closing lines in the list is the same panel: keep its scroll
  const ctx = [mode, tool, inList ? "" : sel?.t, inList ? "" : sel?.id].join("|"), fresh = ctx !== sheetCtx;
  if (fresh) { sheetCtx = ctx; peek = false; }   // something new to show: open it fully
  demandAt = 0;
  if (!h) { closeSheet(); return; }
  h = `<button class="grab" data-act="grab" aria-label="${t(peek ? "sheetOpen" : "sheetPeek")}"></button>` + h;
  const wasHidden = sh.hidden || sh.classList.contains("leaving");
  sh.classList.remove("leaving"); sh.hidden = false;
  if (wasHidden || fresh) { sh.innerHTML = h; sh.scrollTop = 0; } else morph(sh, h);   // same panel: change only what changed
  if (motion() && (wasHidden || fresh)) { const c = wasHidden ? "enter" : "swap"; sh.classList.remove("enter", "swap"); void sh.offsetWidth; sh.classList.add(c); }
  refreshSheetStats(performance.now()); layoutSheet();
}
function closeSheet() {
  const sh = $("sheet"); if (sh.hidden || sh.classList.contains("leaving")) return;
  const done = () => { if (!sh.classList.contains("leaving")) return; sh.classList.remove("leaving"); sh.hidden = true; sh.innerHTML = ""; layoutSheet(); };
  if (!motion()) { sh.classList.add("leaving"); return done(); }
  sh.classList.remove("enter", "swap"); sh.classList.add("leaving"); sh.addEventListener("animationend", done, { once: true }); setTimeout(done, 260);
}
/** Bring `el`'s children in line with `html` without rebuilding them: pressed buttons, running bars and counters stay put. */
function morph(el, html) { const tp = document.createElement("template"); tp.innerHTML = html; patchKids(el, tp.content); }
function patchKids(a, b) {
  const an = [...a.childNodes].filter((n) => !n._ghost), bn = [...b.childNodes];   // a panel that is still folding away isn't part of the page
  for (let i = 0; i < bn.length; i++) {
    const x = an[i], y = bn[i];
    if (!x) { a.appendChild(y); continue; }
    if (x.nodeType !== y.nodeType || x.nodeName !== y.nodeName) { a.replaceChild(y, x); continue; }
    if (x.nodeType === 3) { if (x.nodeValue !== y.nodeValue) x.nodeValue = y.nodeValue; continue; }
    if (x.nodeType !== 1) continue;
    const d = x.dataset, live = !!(x.id || d.live != null || d.load || d.prof || d.rsub || d.stat || d.head || d.lstats);   // filled in by refreshSheetStats: keep what it set
    if (!live) for (const at of [...x.attributes]) if (!y.hasAttribute(at.name)) x.removeAttribute(at.name);
    for (const at of [...y.attributes]) if (x.getAttribute(at.name) !== at.value) x.setAttribute(at.name, at.value);
    if (live && !y.firstChild) continue;
    patchKids(x, y);
  }
  for (let i = an.length - 1; i >= bn.length; i--) a.removeChild(an[i]);
}
// ---- on phones the panel can drop down to its title row, so the map is free to look around
let peek = false, sheetCtx = "";
function layoutSheet() {
  const sh = $("sheet"), p = peek && !wide(); sh.classList.toggle("peek", p);
  // the panel animates its height, so work out where it will end up rather than where it is mid-way
  const h = sh.hidden ? 0 : p ? 84 : wide() ? sh.offsetHeight : Math.min(sh.scrollHeight + 1, Math.round(innerHeight * 0.46));
  document.documentElement.style.setProperty("--sheet-h", h + "px");
  $("map").style.setProperty("--map-bottom", wide() ? "0px" : (61 + h) + "px");
}
function setPeek(v) {
  if (peek === v || wide()) return; peek = v; const sh = $("sheet"); if (!v) sh.scrollTop = 0;
  sh.querySelector(".grab")?.setAttribute("aria-label", t(v ? "sheetOpen" : "sheetPeek")); layoutSheet();
}
{ // drag the panel: it follows the finger, a flick or a long pull tucks it away, and it settles back with a little give
  const sh = $("sheet"); let y0 = null, dy = 0, drag = false, trail = [];
  sh.addEventListener("transitionend", (e) => { if (e.target === sh && e.propertyName === "max-height") layoutSheet(); });
  sh.addEventListener("touchstart", (e) => { if (wide()) return; y0 = peek || sh.scrollTop <= 0 ? e.touches[0].clientY : null; dy = 0; drag = false; trail = [[performance.now(), y0]]; }, { passive: true });
  sh.addEventListener("touchmove", (e) => { if (y0 == null) return; const y = e.touches[0].clientY; dy = y - y0; trail.push([performance.now(), y]); if (trail.length > 6) trail.shift();
    if (!drag && Math.abs(dy) > 6 && (dy > 0 ? !peek : peek)) { drag = true; sh.classList.add("dragging"); }
    if (drag) sh.style.transform = `translateY(${peek ? Math.min(0, dy) * 0.3 : Math.max(0, dy)}px)`; }, { passive: true });
  const end = () => { if (y0 == null) return; y0 = null; if (!drag) return; drag = false;
    const [ta, ya] = trail[0], [tb, yb] = trail[trail.length - 1], v = (yb - ya) / Math.max(1, tb - ta);   // px per ms
    sh.classList.remove("dragging"); sh.style.transform = "";
    if (!peek && (dy > 90 || v > 0.45)) { setPeek(true); haptic(6); } else if (peek && (dy < -25 || v < -0.3)) setPeek(false); };
  sh.addEventListener("touchend", end); sh.addEventListener("touchcancel", end);
  if (window.ResizeObserver) new ResizeObserver(() => layoutSheet()).observe(sh);   // content that fills in later moves the toast and map padding too
}
// ---- numbers that roll to their new value instead of jumping
const tweens = new Set();
function tweenNum(el, v, fmt, flash) {
  if (!el) return; el._fmt = fmt;
  if (el._cur === undefined || !motion()) { el._cur = el._to = v; el.textContent = fmt(v); return; }
  if (el._to === v) return;
  if (flash && Math.abs(v - el._to) >= Math.max(1, Math.abs(el._to) * 0.02)) { el.classList.remove("tick"); void el.offsetWidth; el.classList.add("tick"); }
  el._from = el._cur; el._to = v; el._t0 = performance.now(); tweens.add(el);
}
function runTweens(now) {
  for (const el of tweens) { if (!el.isConnected) { tweens.delete(el); continue; }
    const u = Math.min(1, (now - el._t0) / 450), k = 1 - Math.pow(1 - u, 3);
    el._cur = el._from + (el._to - el._from) * k; el.textContent = el._fmt(el._cur); if (u >= 1) tweens.delete(el); }
}
function bar(v, lo, hi) { return Math.max(2, Math.min(100, ((v - lo) / (hi - lo)) * 100)); }
function wantsHtml() {
  const list = wantList(); let h = head(t("wantsH")) + `<p class="quiet">${t("wantsHelp")}</p>`;
  if (!list.length) h += `<p class="quiet">${t("noWants")}</p>`;
  h += list.map((x) => `<div class="row wrap${wantSel === x.id ? " sel" : ""}" data-want="${x.id}"><i class="dot" style="background:${WANT}"></i><div class="what"><b>${esc(x.a.name)} – ${esc(x.b.name)}</b><span>${t("demandRow", { n: num(x.n) })}</span></div></div>
    ${wantSel === x.id ? `<div class="acts more"><button class="primary" data-act="connect" data-a="${x.a.id}" data-b="${x.b.id}">${t("connect")}</button></div>` : ""}`).join("");
  const wish = w.districts.filter((d) => d.wants && !w.metroOK(d));
  if (w.opt.metroWish && wish.length) h += `<h3>${t("metroWantsH")}</h3><p class="quiet">${t("metroWantsHelp")}</p>` + wish.map((d) => `<div class="row" data-dist="${d.id}"><i class="dot" style="background:${MODES.METRO.color}"></i><div class="what"><b>${esc(d.name)}</b><span>${t("rep_" + repBand(d.rep))}</span></div></div>`).join("");
  return h;
}
function districtHtml(d) {
  const cov = d.blocks.filter((b) => b.stop >= 0).reduce((a, b) => a + b.pop, 0) / (d.pop || 1), band = repBand(d.rep);
  let h = head(esc(d.name), t("district"));
  h += `<div class="meter"><span>${t("repH")}</span><div class="track rep"><i style="width:${bar(d.rep, -1000, 1000)}%"></i></div><b>${t("rep_" + band)}</b></div>`;
  if (!w.opt.reputation) h += `<p class="quiet">${t("repOff")}</p>`;
  h += `<p>${t("dPop", { p: num(d.pop), j: num(d.jobs) })} ${t("dCover", { c: Math.round(cov * 100) })}</p>`;
  if (d.grew > 1) h += `<p class="pos">${t("dGrew", { n: num(d.grew) })}</p>`;
  if (d.wants && w.opt.metroWish) h += `<p class="${w.metroOK(d) ? "pos" : "neg"}">${t(w.metroOK(d) ? "dHasMetro" : "dWantsMetro")}</p>`;
  const why = Object.entries(d.why).filter(([, v]) => Math.abs(v) >= 1).sort((a, b) => Math.abs(b[1]) - Math.abs(a[1]));
  if (w.opt.reputation) h += `<h3>${t("whyH")}</h3>` + (why.length ? `<table class="book why"><tbody>${why.map(([k, v]) => `<tr><th>${t("why_" + k)}</th><td class="${v < 0 ? "neg" : "pos"}">${v > 0 ? "+" : "−"}${num(Math.abs(v))}</td></tr>`).join("")}</tbody></table>` : `<p class="quiet">${t("whyNone")}</p>`);
  if (w.opt.reputation) {
    h += `<h3>${t("adsH")}</h3><p class="quiet">${t("adsHelp")}</p><div class="seg">${Object.entries(ADS).map(([k, a]) => `<button data-ad="${k}"${canPay(a.cost) ? "" : " disabled"}>${t("ad_" + k)}<small>${lira(a.cost)}</small></button>`).join("")}</div>`;
    if (d.rep < CFG.repBuild + 300) h += `<p class="quiet">${t("repLowNote", { b: t("rep_" + repBand(CFG.repBuild)) })}</p>`;
  }
  if (d.wants && w.opt.metroWish && !w.metroOK(d)) h += `<div class="acts"><button class="primary" data-act="build-metro" data-d="${d.id}">${t("buildMetro")}</button></div>`;
  return h;
}
function airportHtml() {
  let h = `<h3>${t("flightsH")}</h3><p class="quiet">${t("flightsHelp")}</p><p id="ap-lounge" class="big"></p>`;
  return h + CITIES.map((c) => { const n = w.planes.filter((p) => p.city === c.id).length, last = w.airLast[c.id];
    return `<div class="row" data-city="${c.id}"><div class="what"><b>${t("city_" + c.id)}</b><span>${num(c.km)} km${last ? ", " + t("lastFlight", { o: num(last.out || 0), i: num(last.in || 0) }) : ""}</span></div>
      <div class="count"><button data-act="plane-rem" aria-label="−"${n ? "" : " disabled"}>−</button><b>${n}</b><button data-act="plane-add" aria-label="+"${canPay(PLANE.price) ? "" : " disabled"}>+</button></div></div>`; }).join("")
    + `<p class="quiet">${t("planeCost", { c: lira(PLANE.price) })}</p>`;
}
function profitText(r) {
  const p = w.lineProfit(r), cls = p.net < 0 ? "neg" : "pos";
  return `<span class="${cls}">${t(p.full ? "profit24" : "profitToday", { c: (p.net >= 0 ? "+" : "") + lira(p.net) })}</span>`;
}
function financeHtml() {
  const week = Object.fromEntries(BOOK.map((k) => [k, w.today[k] + w.hist.reduce((a, d) => a + (d[k] || 0), 0)]));
  const y = w.hist[w.hist.length - 1] || {}, cols = [w.today, y, week];
  const cell = (v) => `<td class="${v < -0.5 ? "neg" : ""}">${v ? lira(v) : "–"}</td>`, sum = (o) => BOOK.reduce((a, k) => a + (o[k] || 0), 0);
  let h = `<div class="money"><div><span>${t("cash")}</span><b>${w.free ? "∞" : lira(w.money)}</b></div><div><span>${t("loan")}</span><b>${lira(w.loan)}</b></div></div>
    <div class="acts" style="margin-top:6px"><button class="plain" data-act="borrow"${w.loan >= CFG.maxLoan ? " disabled" : ""}>${t("borrow", { c: lira(CFG.loanStep) })}</button>
    <button class="plain" data-act="repay"${!w.loan || w.money < Math.min(CFG.loanStep, w.loan) ? " disabled" : ""}>${t("repay", { c: lira(Math.min(CFG.loanStep, w.loan || CFG.loanStep)) })}</button></div>
    <p class="quiet">${t("loanNote", { p: (CFG.interestDay * 100).toLocaleString(lang === "tr" ? "tr-TR" : "en-US"), c: lira(CFG.maxLoan) })}</p>
    <table class="book"><thead><tr><th></th><th>${t("colToday")}</th><th>${t("colYest")}</th><th>${t("colWeek")}</th></tr></thead><tbody>`;
  for (const k of BOOK) h += `<tr><th>${t("b_" + k)}</th>${cols.map((o) => cell(o[k] || 0)).join("")}</tr>`;
  h += `<tr class="net"><th>${t("net")}</th>${cols.map((o) => cell(sum(o))).join("")}</tr></tbody></table>`;
  const rs = [...w.routes.values()].sort((a, b) => w.lineProfit(b).net - w.lineProfit(a).net);
  h += `<h3>${t("lineProfitH")}</h3>`;
  if (!rs.length) return h + `<p class="quiet">${t("noLines")}</p>`;
  if (rs.some((r) => w.lineProfit(r).net < 0)) h += `<p class="quiet">${t("lossHint")}</p>`;
  return h + rs.map((r) => `<div class="row" data-golist="${r.id}">${plate(r)}<div class="what"><b>${ends(r)}</b><span>${t("lineVeh", { n: r.vehicles.length })}</span></div><div class="amt">${profitText(r)}</div></div>`).join("");
}
function subName(x) {
  if (x.kind === "pax") { const P = x.zone ? w.zones : w.districts; return t("subPax", { a: esc(P[x.a].name), b: esc(P[x.b].name) }); }
  const c = t("c_" + x.cargo);
  return t("subCargo", { c: c.charAt(0).toLocaleUpperCase(lang === "tr" ? "tr-TR" : "en-US") + c.slice(1), a: esc(indName(w.industries[x.a])), b: esc(indName(w.industries[x.b])) });
}
function subsHtml() {
  let h = `<p class="quiet">${t("subsHelp", { m: CFG.subMult })}</p>`;
  if (!w.subs.length) return h + `<p class="quiet">${t("noSubs")}</p>`;
  const left = (x) => Math.max(1, Math.round((x.until - w.t) / 60));
  const on = (x) => goal?.kind === "sub" && goal.id === x.id;
  return h + [...w.subs].sort((a, b) => b.won - a.won).map((x) => `<div class="row wrap${on(x) ? " sel" : ""}" data-sub="${x.id}"><div class="what"><b>${subName(x)}</b>
    <span class="${x.won ? "pos" : ""}">${t(x.won ? "subWon" : "subOpen", { m: CFG.subMult, h: left(x) })}, ${km(x.km * 1000)} km</span>${subNeed(x)}</div></div>
    ${on(x) ? `<div class="acts more"><button class="primary" data-act="goal-build">${t("goalBuild")}</button></div>` : ""}`).join("");
}
function subNeed(x) { const i = x.kind === "cargo" && w.industries[x.a]; return i && w.starved(i) ? `<span class="need">${t("subNeed", { x: cargoOr(INDUSTRY[i.type].in), a: esc(indName(i)) })}</span>` : ""; }
// ---- a target the player picked (a subsidy or a request): it stays on the map in both modes until it's done or cleared
let goal = null, goalAt = 0;
function goalFrom(kind, x) {
  if (kind === "want") return { kind, id: x.id, cargo: false, ends: [x.a, x.b].map((z) => [z.lon, z.lat, z.name]), label: `${x.a.name} – ${x.b.name}` };
  const P = x.kind === "pax" ? (x.zone ? w.zones : w.districts) : w.industries, nm = (o) => (x.kind === "pax" ? o.name : indName(o));
  return { kind, id: x.id, cargo: x.kind !== "pax", ends: [P[x.a], P[x.b]].map((o) => [o.lon, o.lat, nm(o)]), label: `${nm(P[x.a])} → ${nm(P[x.b])}` };
}
function setGoal(g) { goal = g; refreshGoal(); }
$("goal-x").onclick = () => { setGoal(null); if (mode === "people") renderSheet(); };
$("goal-t").onclick = () => goal && fit(goal.ends.map((p) => p.slice(0, 2)), 13.5);
function goalAlive() { if (!goal || !w) return false; return goal.kind === "sub" ? w.subs.some((o) => o.id === goal.id && !o.won) : wantList().some((o) => o.id === goal.id); }
function refreshGoal() {
  if (goal && !goalAlive()) goal = null;
  const e = goal?.ends; src("goal")?.setData(fc(e ? [feat({ type: "LineString", coordinates: e.map((p) => p.slice(0, 2)) }, {}), ...e.map((p) => point(p[0], p[1], {}))] : []));
  const c = $("goalchip"); c.hidden = !goal; if (goal) $("goal-t").textContent = t("goalTag", { x: goal.label });
}
function subEnds(x) { const o = x.kind === "pax" ? (x.zone ? [w.zones[x.a], w.zones[x.b]] : [w.districts[x.a], w.districts[x.b]]) : [w.industries[x.a], w.industries[x.b]]; return o.map((q) => [q.lon, q.lat]); }
function routeRow(r) {
  const open = openRoute === r.id;
  return `<button class="brow${open ? " open" : ""}" data-route="${r.id}" aria-expanded="${open}">${plate(r)}<span class="what"><b>${ends(r)}</b><small data-rsub="${r.id}"></small></span><span class="n" data-load="${r.id}"></span><span class="p" data-prof="${r.id}"></span></button>
    ${open ? `<div class="bmore" data-route-more="${r.id}"><p>${t("lineInfo", { mode: t(r.mode), n: r.stops.length - (r.ring ? 1 : 0), km: km(r.len), c: lira(r.m.veh) })} <span data-head="${r.id}"></span></p>
      <div class="lstats" data-lstats="${r.id}"></div>
      <div class="acts"><div class="count"><button data-act="rem" aria-label="−">−</button><b data-veh="${r.id}">${r.vehicles.length}</b><button data-act="add" aria-label="+">+</button></div>
      <button class="plain night${svcOf(r) !== "day" ? " on" : ""}" data-act="svc" aria-label="${t("svcLabel")}: ${t("svcBtn_" + svcOf(r))}">${SVC_ICON[svcOf(r)]}${t("svcBtn_" + svcOf(r))}</button>
      <button class="plain" data-act="reshape" data-id="${r.id}">${t("reshape")}</button><button class="plain danger" data-act="del" data-id="${r.id}">${t("delLine")}</button></div></div>` : ""}`;
}
/** The next vehicle each way on every line through `s`, soonest first: a departure board that counts down. */
/** Money for an open line: the last 24 hours live, per vehicle, the week, and a bar for each day it has run. */
function lineStats(r) {
  const p = w.lineProfit(r), D = w.lineDays(r), n = r.vehicles.length, sg = (v) => (v >= 0 ? "+" : "−") + lira(Math.abs(Math.round(v)));
  const cell = (k, v, sub = "") => `<div><span>${t(k)}</span><b class="${v == null ? "" : v < 0 ? "neg" : "pos"}">${v == null ? "–" : sg(v)}</b>${sub}</div>`;
  const pc = D.week != null && D.prev ? Math.round(100 * (D.week - D.prev) / Math.abs(D.prev)) : null;
  let h = `<div class="lnums">${cell(p.full ? "ls24" : "lsSoFar", p.net)}${cell("lsVeh", n ? p.net / n : null)}${cell("lsWeek", D.week, pc != null && isFinite(pc) ? `<small>${t(pc >= 0 ? "lsUp" : "lsDown", { p: Math.abs(pc) })}</small>` : "")}</div>`;
  if (!D.days.length) return h + `<p class="quiet">${t("lsNoDays")}</p>`;
  const top = Math.max(1, ...D.days.map(Math.abs)), today = w.day, mix = D.days.some((v) => v < 0) && D.days.some((v) => v > 0), full = mix ? 50 : 100;
  h += `<div class="lbars${mix ? " mix" : D.days.every((v) => v <= 0) ? " down" : ""}" role="img" aria-label="${t("lsDays", { n: D.days.length })}">` + D.days.map((v, i) => `<i class="${v < 0 ? "neg" : "pos"}" style="--h:${Math.max(4, Math.round(full * Math.abs(v) / top))}%" title="${t("dayN", { n: today - D.days.length + i })}: ${sg(v)}"></i>`).join("") + `</div><p class="lcap">${t("lsDays", { n: D.days.length })}</p>`;
  return h;
}
function departures(s) {
  const out = [];
  for (const id of s.routes) { const r = w.routes.get(id); if (!r) continue;
    const C = r.ring ? r.len : 2 * r.len, last = r.stops.length - 1;
    r.stops.forEach((x, i) => { if (x.stop !== s.id || (r.ring && i === last)) return;
      for (const dir of r.ring ? [1] : [1, -1]) { if (!r.ring && ((dir > 0 && i === last) || (dir < 0 && i === 0))) continue;
        const target = dir > 0 ? x.s : C - x.s; let best = Infinity, held = 0;
        for (const v of r.vehicles) { const ph = r.ring ? v.pos : v.dir > 0 ? v.pos : C - v.pos; const d = ((target - ph) % C + C) % C; if (d < best) { best = d; held = v.dwell; } }
        const stops = Math.round(best / Math.max(1, r.len / Math.max(1, last))) ;
        const min = best / w.spd(r) + Math.max(0, held) + stops * CFG.dwell;
        out.push({ r, to: r.ring ? t("ringTag") : w.stops[r.stops[dir > 0 ? last : 0].stop].name, min: w.inService(r) ? min : 9999, start: w.inService(r) ? null : svcOf(r) === "night" ? "02:00" : "06:00", storm: r.mode === "FERRY" && w.storm });
      } });
  }
  out.sort((a, b) => a.min - b.min);
  return out.slice(0, 5).map((o) => `<button class="brow dep" data-goto="${o.r.id}">${plate(o.r)}<span class="to">${esc(o.to)}</span><span class="eta">${o.start || (o.storm ? "—" : o.min < 0.6 ? t("depNow") : t("depMin", { n: Math.ceil(o.min) }))}</span></button>`).join("") || `<p class="quiet" style="padding:10px 0">${t("noLine")}</p>`;
}
const liraShort = (v) => (v < 0 ? "−" : "+") + lira(Math.abs(v)).replace("−", "");
function refreshSheetStats(now) {
  const sh = $("sheet"); if (sh.hidden || sh.classList.contains("leaving")) return;   // a closing panel still shows its old content: leave it alone
  const q = (s) => document.querySelectorAll(s);
  for (const e of q("[data-stat]")) { const r = w.routes.get(+e.dataset.stat);
    if (r) e.innerHTML = `${t("lineStat", { p: Math.round(r.loadEma * 100), n: num(r.boardings) })}, ${profitText(r)}`; }
  for (const e of q("[data-rsub]")) { const r = w.routes.get(+e.dataset.rsub); if (!r) continue;
    const idle = w.idleFreight(r); e.classList.toggle("need", !!idle); if (idle) { e.textContent = t("idleFreight", { a: indName(idle), x: cargoOr(INDUSTRY[idle.type].in) }); continue; }
    const loop = 2 * r.len / w.spd(r) + 2 * r.stops.length * CFG.dwell; e.textContent = (w.inService(r) ? t("subRow", { n: r.vehicles.length, m: Math.max(1, Math.round(loop / r.vehicles.length)) }) : t("parked", { h: svcOf(r) === "night" ? "02:00" : "06:00" })) + (svcOf(r) === "night" ? " " + t("nightTag") : svcOf(r) === "all" ? " " + t("allTag") : "") + (w.inService(r) && w.spd(r) < r.m.speed ? " " + t("rushTag") : ""); }
  for (const e of q("[data-load]")) { const r = w.routes.get(+e.dataset.load); if (!r) continue; const pc = Math.round(r.loadEma * 100);
    e.classList.toggle("hot", pc >= 95); tweenNum(e, pc, (n) => String(Math.round(n))); }
  for (const e of q("[data-prof]")) { const r = w.routes.get(+e.dataset.prof); if (!r) continue; const p = w.lineProfit(r).net;
    e.classList.toggle("neg", p < 0); e.classList.toggle("pos", p >= 0); tweenNum(e, p, (n) => liraShort(Math.round(n)), true); }
  const dep = $("s-deps"); if (dep && sel?.t === "stop") morph(dep, departures(w.stops[sel.id]));
  for (const e of q("[data-head]")) { const r = w.routes.get(+e.dataset.head); if (!r) continue;
    const loop = 2 * r.len / w.spd(r) + 2 * r.stops.length * CFG.dwell, hw = Math.max(1, Math.round(loop / r.vehicles.length));
    e.textContent = t(r.vehicles.length > 1 ? "headway" : "headway1", { m: hw, loop: Math.round(loop) }) + (w.opt.timetable && r.vehicles.some((v) => v.held) ? " " + t("holding") : ""); }
  for (const e of q("[data-lstats]")) { const r = w.routes.get(+e.dataset.lstats); if (!r) continue; const h = lineStats(r); if (e._h !== h) { e._h = h; e.innerHTML = h; } }
  for (const e of q("[data-veh]")) { const r = w.routes.get(+e.dataset.veh); if (r) e.textContent = r.vehicles.length; }
  const rid = (e) => +(e.closest("[data-route-more]")?.dataset.routeMore ?? e.closest("[data-route]")?.dataset.route);
  for (const e of q('[data-act="add"]')) { const r = w.routes.get(rid(e)); e.disabled = !r || !canPay(r.m.veh); }
  for (const e of q('[data-act="rem"]')) { const r = w.routes.get(rid(e)); e.disabled = !r || r.vehicles.length <= 1; }
  const ok = document.querySelector('[data-act="line-ok"]'); if (ok && draftPlan && !draftPlan.open) ok.disabled = !canPay(draftPlan.cost);
  if ($("summary")) $("summary").textContent = t("summary", { p: num(w.delivered), c: (w.covered * 100).toFixed(w.covered < 0.1 ? 1 : 0) });
  if ($("s-wait")) {
    const s = w.stops[sel.id]; tweenNum($("s-wait"), s.waitN, (n) => (Math.round(n) ? t("waiting", { n: num(Math.round(n)) }) : t("nobody")));
    if ($("s-rate")) { const pc = Math.round(s.rating * 100); $("s-rate").style.width = Math.max(2, pc) + "%"; $("s-rate").className = pc < 40 ? "low" : pc < 65 ? "mid" : "";
      tweenNum($("s-ratev"), pc, (n) => (lang === "tr" ? "%" + Math.round(n) : Math.round(n) + "%")); const since = w.t - s.lastVisit;
      $("s-ratewhy").textContent = (since > 1e8 ? t("ratingNever") : t("ratingWhy", { m: num(since) })) + (pc < 50 ? " " + t("ratingLow") : ""); }
    if ($("ap-lounge")) $("ap-lounge").textContent = t("lounge", { n: num(w.lounge) });
    const have = Object.entries(s.cargo).filter(([, n]) => n >= 1).map(([c, n]) => `${num(n)} ${t("c_" + c)}`);
    $("s-cargo").textContent = [have.length ? t("store", { x: have.join(", ") }) : "", s.accepts.size ? t("accepts", { x: cargoList([...s.accepts]) }) : ""].filter(Boolean).join(" ");
    const c = new Map(); for (const g of s.wait) c.set(g.dest, (c.get(g.dest) || 0) + 1);
    const top = [...c].sort((a, b) => b[1] - a[1]).slice(0, 4).map(([d, n]) => `${w.stops[d].name} (${n})`);
    $("s-going").textContent = top.length ? t("goingTo", { x: top.join(", ") }) : "";
  }
  if ($("ev-came")) { const e = w.cityEv.find((x) => x.id === sel.id); $("ev-came").textContent = e && e.came ? t("evCame", { n: num(e.came) }) : ""; }
  if ($("i-staff")) { const i = w.industries[sel.id], pc = Math.round(Math.min(1, i.staff) * 100);
    $("i-staff").style.width = Math.max(2, pc) + "%"; $("i-staff").className = pc < 40 ? "low" : pc < 80 ? "mid" : ""; tweenNum($("i-staffv"), pc, (n) => (lang === "tr" ? "%" + Math.round(n) : Math.round(n) + "%"));
    $("i-work").textContent = (i.pstop < 0 ? t("iNoWork") : t("iWork", { n: num(i.jobs), s: w.stops[i.pstop].name })) + " " + t("iOut", { x: w.workF(i).toFixed(2).replace(".", lang === "tr" ? "," : ".") }); }
  if ($("i-need")) { const i = w.industries[sel.id], sp = INDUSTRY[i.type]; $("i-need").textContent = w.starved(i) ? t("iNeedIn", { x: cargoOr(sp.in), y: cargoList(sp.out) }) : ""; }
  if ($("i-stock")) { const i = w.industries[sel.id], sp = INDUSTRY[i.type];
    $("i-stock").textContent = [sp.out && i.lastMade ? t("iLastDay", { n: num(i.lastMade), p: Math.round(100 * Math.min(1, i.lastTaken / i.lastMade)) }) : "",
      sp.in && sp.out ? t("iStock", { n: num(i.stock) }) : ""].filter(Boolean).join(" "); }
  if ($("co") && now - coAt > 900) { coAt = now; $("co").innerHTML = tool === "subs" ? subsHtml() : financeHtml(); }
}
$("sheet").addEventListener("click", (e) => {
  const q = (s) => e.target.closest(s), act = q("[data-act]")?.dataset.act;
  if (act === "grab") return setPeek(!peek);
  const ch = q("[data-chain]"); if (ch) { indFocus = indFocus === ch.dataset.chain ? null : ch.dataset.chain; sfx("tick"); refreshInd(); renderSheet(); return; }
  if (peek && act !== "shut") return setPeek(false);   // a tap on the tucked-away panel opens it
  if (q("[data-kind]")) { stopKind = q("[data-kind]").dataset.kind; lastStop = null; applyLayers(); return renderSheet(); }
  if (q("[data-mode]")) { lineMode = q("[data-mode]").dataset.mode; resetDraft(); applyLayers(); return renderSheet(); }
  if (q("[data-stop]")) { const o = w.stops[+q("[data-stop]").dataset.stop]; sel = { t: "stop", id: o.id }; redraw(); return mapReady && map.easeTo({ center: [o.lon, o.lat], duration: 400 }); }
  if (q("[data-goto]")) { tool = "list"; sel = { t: "route", id: +q("[data-goto]").dataset.goto }; openRoute = sel.id; redraw(); return fit(w.routes.get(sel.id).coords); }
  if (q("[data-need]")) { const [a, b] = q("[data-need]").dataset.need.split(",").map((i) => w.districts[+i]); return fit([[a.lon, a.lat], [b.lon, b.lat]], 13.5); }
  if (q("[data-ind]")) { sel = { t: "ind", id: +q("[data-ind]").dataset.ind }; return redraw(); }
  if (q("[data-want]")) { const id = q("[data-want]").dataset.want, x = wantList().find((o) => o.id === id); wantSel = wantSel === id ? null : id; refreshPeople(); renderSheet();
    setGoal(x && wantSel ? goalFrom("want", x) : goal?.id === id ? null : goal);
    if (x && wantSel) { fit([[x.a.lon, x.a.lat], [x.b.lon, x.b.lat]], 13.5); ring(x.a.lon, x.a.lat, WANT); ring(x.b.lon, x.b.lat, WANT); } return; }
  if (act === "connect") { const a = w.zones[+q("[data-act]").dataset.a], b = w.zones[+q("[data-act]").dataset.b];
    setMode("build"); tool = "line"; renderTools(false); redraw(); fit([[a.lon, a.lat], [b.lon, b.lat]], 14); ring(a.lon, a.lat, WANT); ring(b.lon, b.lat, WANT); return toast(t("connectHint")); }
  if (q("[data-dist]")) { const d = w.districts[+q("[data-dist]").dataset.dist]; sel = { t: "district", id: d.id }; redraw(); return mapReady && map.easeTo({ center: [d.lon, d.lat], zoom: Math.max(map.getZoom(), 13), duration: 500 }); }
  if (q("[data-ad]")) { const d = w.districts[sel.id]; if (!w.advertise(d.id, q("[data-ad]").dataset.ad)) return err("money"); ring(d.lon, d.lat, "#2e9e5b"); refreshPeople(); renderSheet(); return save(); }
  if (act === "build-metro") { const d = w.districts[+q("[data-act]").dataset.d]; setMode("build"); tool = "stop"; stopKind = "metro"; renderTools(false); redraw();
    return mapReady && map.easeTo({ center: [d.lon, d.lat], zoom: 14, duration: 500 }); }
  if (act === "plane-add" || act === "plane-rem") { const c = q("[data-city]").dataset.city; if (act === "plane-add" ? !w.addPlane(c) : !w.removePlane(c)) return err(act === "plane-add" ? "money" : "planeBusy"); renderSheet(); return save(); }
  if (act === "borrow") { w.borrow(); coAt = 0; refreshHud(); save(); return refreshSheetStats(performance.now()); }
  if (act === "repay") { w.repay(); coAt = 0; refreshHud(); save(); return refreshSheetStats(performance.now()); }
  if (act === "goal-build") { const g = goal; if (!g) return; setMode("build"); tool = "stop"; stopKind = g.cargo ? "truck" : "road"; renderTools(false); redraw(); fit(g.ends.map((p) => p.slice(0, 2)), 13.5); return toast(t("goalHint")); }
  if (q("[data-sub]")) { const x = w.subs.find((o) => o.id === +q("[data-sub]").dataset.sub); if (!x) return;
    setGoal(goal?.kind === "sub" && goal.id === x.id || x.won ? null : goalFrom("sub", x)); renderSheet(); return goal && fit(subEnds(x), 13); }
  if (q("[data-golist]")) { const id = +q("[data-golist]").dataset.golist; tool = "list"; sel = { t: "route", id }; openRoute = id; redraw(); return fit(w.routes.get(id).coords); }
  if (act === "shut") { // close a selection first; otherwise close the tool's panel
    if (sel) sel = null; else tool = null;
    openRoute = null; wantSel = null; refreshPeople(); return redraw(); }
  if (act === "cancel") { const ed = editing; resetDraft(); if (ed && w.routes.has(ed)) { tool = "list"; sel = { t: "route", id: ed }; openRoute = ed; return redraw(); } return renderSheet(); }
  if (act === "undo") { if (draftUndo.length) draft = draftUndo.pop(); else draft.pop(); const p = planDraft(); draftPlan = p && !p.err ? p : null; refreshDraft(); return renderSheet(); }
  if (act === "reshape") { const r = w.routes.get(+q("[data-act]").dataset.id); if (!r) return;
    startEdit(r); redraw(); return fit(r.coords); }
  if (act === "join") { const r = w.routes.get(+q("[data-act]").dataset.id), id = sel?.t === "stop" ? sel.id : -1; if (!r || id < 0) return;
    startEdit(r); insertIntoDraft(id); redraw(); return fit([...r.coords, [w.stops[id].lon, w.stops[id].lat]]); }
  if (act === "road-ok") { const r = w.buildRoad(roadA, roadB); if (r.err) return err(r.err); toast(t("tRoadOk")); resetDraft(); return changed(false); }
  if (act === "line-ok") {
    const ed = editing, r = ed ? w.reshapeRoute(ed, draft) : w.createRoute(lineMode, draft); if (r.err) return err(r.err);
    haptic(12); growLine(r.route); ed ? sfx("reshape") : sfx("line", r.route.mode);
    r.route.items = draft.slice(); toast(t(ed ? "tShapeOk" : "tLineOk", { name: r.route.name }));
    const idle = w.idleFreight(r.route); if (idle) toast(t("tIdleFreight", { a: indName(idle), x: cargoOr(INDUSTRY[idle.type].in) }), true);
    resetDraft(); tool = "list"; sel = { t: "route", id: r.route.id }; openRoute = r.route.id; redraw(); return changed(false);
  }
  if (act === "line-here") { const s = w.stops[sel.id];
    lineMode = s.kind === "metro" ? "METRO" : s.kind === "pier" ? "FERRY" : s.kind === "truck" ? "TRUCK" : MODES[lineMode].stop === "road" ? lineMode : "BUS";
    tool = "line"; sel = null; resetDraft(); draft = [s.id]; return redraw(); }
  if (act === "rm-stop") { if (!w.removeStop(sel.id)) return err("inUse"); sel = null; return changed(true); }
  if (act === "del") { w.deleteRoute(+q("[data-act]").dataset.id); sel = null; openRoute = null; return changed(false); }
  const more = q("[data-route-more]"), row = q("[data-route]"); if (!row && !more) return; const id = +(more ? more.dataset.routeMore : row.dataset.route);
  if (act === "add") { if (!w.addVehicle(id)) err("money"); else { haptic(); sfx("vehicle", w.routes.get(id)?.vehicles.length || 0); } changed(false); return bump(id, 1); }
  if (act === "rem") { w.removeVehicle(id); haptic(); sfx("removed"); changed(false); return bump(id, -1); }
  if (act === "svc") { const r = w.routes.get(id); if (r) { const k = { day: "night", night: "all", all: "day" }[svcOf(r)]; w.setService(id, k); sfx("tick"); toast(t("tSvc_" + k, { name: r.name })); } return changed(false); }
  if (more) return;
  toggleLine(id, row);
});

function bump(id, dir) { // the vehicle count hops the way it changed
  const b = document.querySelector(`[data-veh="${id}"]`); if (!b || !motion()) return;
  b.animate([{ transform: `translateY(${dir > 0 ? 7 : -7}px) scale(1.25)`, opacity: 0.4 }, { transform: "none", opacity: 1 }], { duration: 260, easing: "cubic-bezier(.2,.8,.2,1)" });
}
// open or close a line in the list: the tapped row stays where the finger is, the old details fold away, the new ones unfold
function toggleLine(id, row) {
  const sh = $("sheet"), top0 = row.getBoundingClientRect().top, was = openRoute, closing = was === id, anim = motion();
  const old = was != null ? sh.querySelector(`[data-route-more="${was}"]`) : null;
  const ghost = anim && old && (closing || row.compareDocumentPosition(old) & Node.DOCUMENT_POSITION_FOLLOWING) ? old.cloneNode(true) : null, oldH = old?.offsetHeight || 0;   // only below the row: above it would push the row around
  if (closing) { openRoute = null; sel = null; } else { openRoute = id; sel = { t: "route", id }; }
  redraw();
  const nrow = sh.querySelector(`[data-route="${id}"]`); if (!nrow) return;
  sh.scrollTop += nrow.getBoundingClientRect().top - top0;
  const ease = "cubic-bezier(.2,.8,.2,1)";
  if (ghost && oldH) { const h = oldH, at = sh.querySelector(`[data-route="${was}"]`);
    if (at) { ghost._ghost = true; ghost.removeAttribute("data-route-more"); ghost.style.cssText = "overflow:hidden;pointer-events:none;animation:none"; ghost.setAttribute("aria-hidden", "true");
      at.after(ghost); ghost.animate([{ height: h + "px", opacity: 1 }, { height: "0px", opacity: 0, paddingTop: "0px", paddingBottom: "0px" }], { duration: 200, easing: ease }).onfinish = () => ghost.remove(); } }
  if (closing) return;
  fit(w.routes.get(id).coords);
  const more = sh.querySelector(`[data-route-more="${id}"]`); if (!more) return;
  const h = more.offsetHeight;
  if (anim) { more.style.overflow = "hidden"; more.animate([{ height: "0px", opacity: 0 }, { height: h + "px", opacity: 1 }], { duration: 240, easing: ease }).onfinish = () => { more.style.overflow = ""; }; }
  // bring the new details into view without pushing the row off the top
  const box = sh.getBoundingClientRect(), r = nrow.getBoundingClientRect(), over = r.bottom + h + 8 - box.bottom;
  if (over > 0) sh.scrollBy({ top: Math.min(over, r.top - box.top - 40), behavior: anim ? "smooth" : "auto" });
}

// ------------------------------------------------------------------ top bar, toast, screens
const setText = (el, s) => { if (el.textContent !== s) el.textContent = s; };   // an unchanged label still costs a repaint if rewritten
function refreshHud() {
  if (cashShown === null || !motion()) cashShown = w.money;
  setText($("cash"), w.free ? "∞" : lira(cashShown)); $("cash").classList.toggle("neg", !w.free && w.money < 0);
  const [h, m] = w.clock; setText($("when"), t("day", { d: w.day, h: String(h).padStart(2, "0") + ":" + String(m).padStart(2, "0") }));
}
function refreshClock() {
  $("b-play").innerHTML = running ? ICON.pause : ICON.play; $("b-play").setAttribute("aria-label", t(running ? "pause" : "play"));
  $("b-speed").textContent = SPEEDS[speedIdx] + "×";
}
function tickCash() { // the cash figure rolls towards the real amount, and big changes flash a small chip under it
  if (!w || w.free) return;
  if (cashShown === null) cashShown = w.money;
  const d = w.money - cashShown; if (Math.abs(d) < 1) return;
  // a big change rolls smoothly, frame by frame; the small ones that come all the time (fares, running costs) are just written,
  // so the screen isn't redrawn every frame for a counter creeping by a few lira
  cashShown = motion() && Math.abs(d) >= 2000 ? cashShown + d * 0.18 : w.money; setText($("cash"), lira(cashShown));
}
function cashDelta() {
  if (cashSeen === null) { cashSeen = w.money; return; }
  const d = w.money - cashSeen; cashSeen = w.money; if (Math.abs(d) < 20000 || w.free) return;
  const el = $("delta"); el.textContent = (d > 0 ? "+" : "−") + lira(Math.abs(d)).slice(0); el.className = d > 0 ? "up" : "down"; void el.offsetWidth; el.classList.add("show");
}
let toastTimer = 0;
function toast(text, warn = false) {
  const box = $("toast"); box.hidden = false;
  const same = [...box.children].find((x) => !x.classList.contains("out") && x.textContent === text);   // tapping again doesn't stack copies
  if (same) { clearTimeout(same._t); same._t = setTimeout(() => dropToast(same), warn ? 3800 : 2600); same.animate?.([{ transform: "translateY(-3px)" }, { transform: "none" }], 160); return; }
  const el = document.createElement("div"); el.className = "t" + (warn ? " warn" : ""); el.textContent = text; box.appendChild(el);
  if (warn) haptic([10, 40, 10]);
  const live = [...box.children].filter((x) => !x.classList.contains("out"));
  if (live.length > 3) dropToast(live[0]);
  el._t = setTimeout(() => dropToast(el), warn ? 3800 : 2600);
}
function dropToast(el) {
  if (!el.isConnected || el.classList.contains("out")) return;
  const gone = () => { el.remove(); if (!$("toast").children.length) $("toast").hidden = true; };
  if (!motion()) return gone();
  el.classList.add("out"); el.addEventListener("transitionend", gone, { once: true }); setTimeout(gone, 300);
}
$("b-play").onclick = () => { running = !running; refreshClock(); };
$("b-speed").onclick = () => { speedIdx = (speedIdx + 1) % SPEEDS.length; running = true; refreshClock(); };
const screen = (id, on) => $(id).classList.toggle("show", on);
let savedKey = "";
function save() {   // a save is a full copy of the game: skip it when nothing has changed since the last one
  if (!started) return; const k = `${w.t}|${w.log.length}|${w.money}|${w.free}|${JSON.stringify(w.opt)}`; if (k === savedKey) return; savedKey = k;
  store.set("izh-save", JSON.stringify({ ...w.serialize(), free: w.free }));
}
function readSave() { try { const s = JSON.parse(store.get("izh-save")); return s && (s.v === 2 || s.v === 3) && s.log.length ? s : null; } catch { return null; } }
function begin(saved) {
  newWorld(saved); screen("s-title", false); screen("s-menu", false); started = true; running = true; refreshClock();
  const pts = w.liveStops.map((s) => [s.lon, s.lat]); if (pts.length > 1) fit(pts, 13.5);
}
$("b-new").onclick = () => { store.del("izh-save"); begin(null); };
$("b-cont").onclick = () => begin(readSave());
$("b-menu").onclick = () => { running = false; refreshClock(); renderOpts(); screen("s-menu", true);
  try { const e = JSON.parse(store.get("izh-err") || "null"), el = $("last-err"); el.hidden = !e; if (e) el.textContent = t("lastErr", { m: e.msg.split("\n")[0] }); } catch {} };
$("b-menu-x").onclick = () => { screen("s-menu", false); running = true; refreshClock(); };
$("b-restart").onclick = () => { store.del("izh-save"); begin(null); };
$("b-free").onclick = () => { w.free = !w.free; applyTexts(); save(); };
function openCredits(v) { const b = $("b-credits"), x = $("credits-text"); if (!b || x.hidden === !v) return; x.hidden = !v; b.setAttribute("aria-expanded", String(v)); }
$("b-credits").onclick = () => openCredits($("credits-text").hidden);
$("b-sound").onclick = () => { soundOn = !soundOn; store.set("izh-sound", soundOn ? "1" : "0"); soundPrefs(soundVol, soundOn); unlockAudio(); sfx("tick"); applyTexts(); };
$("b-vol").onclick = () => { const S = [0.2, 0.4, 0.6, 0.8, 1]; soundVol = S[(S.indexOf(soundVol) + 1) % S.length] ?? 0.6; store.set("izh-vol", String(soundVol)); soundPrefs(soundVol, soundOn); sfx("vehicle", 3); applyTexts(); };
$("b-haptic").onclick = () => { hapticOn = !hapticOn; store.set("izh-haptic", hapticOn ? "1" : "0"); haptic(10); applyTexts(); };
const OPTS = ["economy", "hours", "events", "workers", "timetable", "ratings", "reputation", "metroWish", "growth", "industryChange", "subsidies", "terrain", "upkeep"];
function renderOpts() {
  $("opts").innerHTML = `<h3>${t("settingsH")}</h3>` + OPTS.map((k) => `<button class="setting" data-opt="${k}">${t("opt_" + k)}<span>${k === "economy" ? t("eco_" + w.opt.economy) : t(w.opt[k] ? "on" : "off")}</span></button>`).join("") + `<p class="quiet" style="margin-top:8px">${t("optNote")}</p>`;
}
$("opts").addEventListener("click", (e) => {
  const b = e.target.closest("[data-opt]"); if (!b) return; const k = b.dataset.opt;
  if (k === "economy") { const L = ["easy", "normal", "hard"]; w.opt.economy = L[(L.indexOf(w.opt.economy) + 1) % 3]; } else w.opt[k] = !w.opt[k];
  optPref = { ...w.opt }; store.set("izh-opt", JSON.stringify(optPref)); w.dirty = true; renderOpts(); applyLayers(); save();
});
document.querySelectorAll(".b-lang").forEach((b) => (b.onclick = () => { lang = lang === "tr" ? "en" : "tr"; store.set("izh-lang", lang); applyTexts(); }));
$("b-look").onclick = () => {
  look = look === "zones" ? "roofs" : "zones"; store.set("izh-look", look);
  applyLayers(); refreshBlocks(); applyTexts();
};
$("b-theme").onclick = () => {
  theme = theme === "light" ? "dark" : "light"; store.set("izh-theme", theme); applyTheme(); applyTexts();
  if (map) { mapReady = false; map.setStyle(fallback ? fallbackStyle() : styleFor(theme), { diff: false }); }
};
addEventListener("keydown", (e) => {
  if (!started || $("s-menu").classList.contains("show")) return;
  if (e.code === "Space") { e.preventDefault(); $("b-play").click(); }
  else if (e.key >= "1" && e.key <= "3") { speedIdx = +e.key - 1; running = true; refreshClock(); }
  else if (e.key === "Escape") { if (draft.length || roadA) { resetDraft(); renderSheet(); } else if (sel || tool) { sel = null; tool = null; openRoute = null; redraw(); } }
});
// ------------------------------------------------------------------ game controller
let pad = null;
function padBack() {
  if ($("s-menu").classList.contains("show")) return $("b-menu-x").click();
  if (!$("finder").hidden) return openFinder(false);
  if (draft.length || roadA) { resetDraft(); return renderSheet(); }
  if (sel || tool) { sel = null; tool = null; openRoute = null; renderTools(true); return redraw(); }
  closeSheet();
}
// Android back button: close what's open; with nothing open, the menu (which pauses). A controller's B can also
// arrive as a back press, so one that comes right after B was handled is ignored.
onBack(() => {
  if (performance.now() - (window.__padB || 0) < 350) return;
  if (!started) return;
  if ($("s-menu").classList.contains("show") || !$("finder").hidden || draft.length || roadA || sel || tool || !$("sheet").hidden) return padBack();
  $("b-menu").click();
});
onPause(() => { if (started) save(); store.flush?.(); });
if (APP) addEventListener("contextmenu", (e) => { if (!e.target.closest?.("input, textarea")) e.preventDefault(); });   // no browser menus on a long press
if (APP) { const b = $("b-exit"); b.hidden = false; b.onclick = () => { save(); store.flush?.(); setTimeout(exitApp, 150); }; }
function setupPad() {
  if (pad || !("getGamepads" in navigator)) return;
  pad = initPad({
    map, t, toast: (m) => toast(m), unlock: unlockAudio,
    tapMap: ([x, y]) => onMapClick({ point: { x, y }, lngLat: map.unproject([x, y]) }),
    back: () => { window.__padB = performance.now(); padBack(); },
    menu: () => { if (!started) return; $("s-menu").classList.contains("show") ? $("b-menu-x").click() : $("b-menu").click(); },
    pause: () => started && $("b-play").click(), speed: () => started && $("b-speed").click(), mode: () => started && $("b-mode").click(),
    cycleTool: (d) => { if (!started || document.querySelector(".screen.show")) return; const b = [...document.querySelectorAll("#toolset [data-tool]")], i = b.findIndex((x) => x.classList.contains("on")); b[((i < 0 ? (d > 0 ? -1 : 0) : i) + d + b.length) % b.length]?.click(); },
    isMenuOpen: () => !!document.querySelector(".screen.show"),
    stopsNear: (pt, r) => { if (!w || !started) return null; const s = nearest(w.liveStops, { x: pt[0], y: pt[1] }, r); if (!s) return null; const p = map.project([s.lon, s.lat]); return [p.x, p.y]; },
  });
}
addEventListener("visibilitychange", () => { if (document.hidden) save(); });
addEventListener("resize", () => { if (w) renderSheet(); });

// ------------------------------------------------------------------ game loop
function newWorld(saved) {
  vehKey = ""; stopsSig = ""; savedKey = ""; drawnT = -1; w = new World(data); w.opt = { ...optPref }; if (saved) { w.restore(saved); w.free = !!saved.free; }
  if (terrainFn) w.setTerrain(terrainFn);
  sel = null; tool = null; openRoute = null; lastStop = null; mode = "build"; wantSel = null; goal = null; cashShown = null; cashSeen = null; resetDraft(); renderTools(false);
  w.step(0.001);
  if (mapReady) { refreshBuilt(); refreshBlocks(); refreshRoutes(); refreshStops(); refreshXfer(); refreshEvents(); }
  refreshGoal();
  redraw(); applyTexts();
}
let prev = 0, slow = 0, saveAt = 0, evAt = 0, owed = 0, lastDay = null;
let errAt = -1e9;
function reportError(e) {
  console.error(e);
  if (/Failed to fetch|NetworkError|Load failed|network/i.test(String(e && (e.message || e)))) return;   // a dropped connection (map tiles, terrain) isn't a game error
  const msg = String(e && (e.stack || e.message) || e).slice(0, 700);
  store.set("izh-err", JSON.stringify({ at: new Date().toISOString(), msg }));
  if (performance.now() - errAt > 30000) { errAt = performance.now(); toast(t("errOops"), true); }
  const el = $("last-err"); if (el) { el.hidden = false; el.textContent = t("lastErr", { m: msg.split("\n")[0] }); }
}
addEventListener("error", (e) => reportError(e.error || e.message));
addEventListener("unhandledrejection", (e) => reportError(e.reason));
function frame(now) {
  try { frameBody(now); } catch (e) { reportError(e); }
  requestAnimationFrame(frame);
}
function frameBody(now) {
  const dt = Math.min(0.1, (now - prev) / 1000 || 0); prev = now;
  if (running && started && !document.hidden) {
    owed = Math.min(owed + dt * SPEEDS[speedIdx] * GAME_MIN_PER_SEC, 6);   // never more than 6 game minutes behind
    const budget = mapReady && map.isMoving?.() ? 3 : 9;   // while a finger moves the map, the map gets the time; the game catches up after
    const t0 = performance.now(); while (owed > 0.01 && performance.now() - t0 < budget) { const h = Math.min(owed, 0.5); w.step(h); owed -= h; }
  }
  refreshVehicles(now); animateMap(now); tickCash(); if (tweens.size) runTweens(now);
  if (goal && mapReady && map.getLayer("goal-ring") && now - animAt < 1) { const k = (now % 1600) / 1600; map.setPaintProperty("goal-ring", "circle-stroke-opacity", 1 - 0.6 * k); map.setPaintProperty("goal-ring", "circle-radius", 13 + 9 * k);
    if (now - goalAt > 1000) { goalAt = now; if (!goalAlive()) refreshGoal(); } }
  if (now - slow > 500) {
    slow = now; refreshHud(); refreshStops(); cashDelta();
    if (mode === "people" && now - peopleAt > 2500) { peopleAt = now; refreshPeople(); }
    let blocks = false, inds = false, evs = now - evAt > 30000;
    if (w.day !== lastDay) { if (lastDay != null && running) sfx("day"); lastDay = w.day; }
    for (const e of w.events.splice(0)) {
      const plain = (x) => x.replace(/&amp;/g, "&");
      if (e.type === "subOffer") toast(t("tSubOffer", { x: plain(subName(e.sub)) }));
      else if (e.type === "subWon") { toast(t("tSubWon", { x: plain(subName(e.sub)) })); sfx("won"); }
      else if (e.type === "grow") { toast(t("tGrow", { d: e.d.name, n: num(e.n) })); ring(e.d.lon, e.d.lat, "#2e9e5b"); blocks = true; }
      else if (e.type === "ad") toast(t("tAd", { d: e.d.name }));
      else if (e.type === "shift") { if (e.h === 1) toast(t("tShift1")); refreshRoutes(); }
      else if (e.type === "evSoon") { const v = e.ev; sfx(v.kind === "storm" ? "stormSoon" : "event"); toast(v.kind === "storm" ? t("tStorm", { h: evWhen(v), n: EVENTS.storm.hours }) : t("tEvSoon", { h: evWhen(v), what: t("ev_" + v.kind), where: v.name, n: num(v.crowd) })); ring(v.lon, v.lat, EV_COL[v.kind]); evs = true; }
      else if (e.type === "evStart") { if (e.ev.kind === "storm") { toast(t("tStormOn"), true); sfx("storm"); } evs = true; }
      else if (e.type === "evEnd") { const v = e.ev; if (v.kind === "storm") toast(t("tStormOff")); else toast(t(v.came ? "tEvDone" : "tEvMissed", { where: v.name, n: num(v.came) }), !v.came); evs = true; }
      else if (e.type.startsWith("ind")) { toast(t("t" + e.type[0].toUpperCase() + e.type.slice(1), { x: indName(e.i) }), e.type === "indClose"); ring(e.i.lon, e.i.lat, e.type === "indClose" || e.type === "indDown" ? "#b3261e" : "#2e9e5b"); inds = true; }
    }
    if (blocks) refreshBlocks(); if (inds) { refreshStatic(); } if (evs) { evAt = now; refreshEvents(); }
    if (signature() !== sheetSig) renderSheet(); else refreshSheetStats(now);
    if (now - saveAt > 15000) { saveAt = now; save(); }
  }
}

// ------------------------------------------------------------------ install as an app
const standalone = () => matchMedia("(display-mode: standalone)").matches || navigator.standalone === true;
const isIOS = /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
let installEvt = null;
function refreshInstall() {
  const can = !APP && !standalone() && (installEvt || isIOS);
  document.querySelectorAll(".b-install").forEach((b) => { b.hidden = !can; b.innerHTML = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 4v11M7 10l5 5 5-5M5 20h14"/></svg>${t("install")}`; });
}
addEventListener("beforeinstallprompt", (e) => { e.preventDefault(); installEvt = e; refreshInstall(); });
addEventListener("appinstalled", () => { installEvt = null; refreshInstall(); toast(t("installed")); });
document.querySelectorAll(".b-install").forEach((b) => (b.onclick = async () => {
  if (installEvt) { installEvt.prompt(); await installEvt.userChoice.catch(() => {}); installEvt = null; refreshInstall(); return; }
  document.querySelectorAll(".ios-tip").forEach((p) => { p.hidden = false; p.textContent = t("iosTip"); });   // iPhone and iPad: Safari has no install prompt
}));
if (!APP && "serviceWorker" in navigator && (location.protocol === "https:" || location.hostname === "localhost")) {
  addEventListener("load", () => navigator.serviceWorker.register("sw.js").catch(() => {}));
  // a newer version just took over: reload once, but only while the title screen is up so no play is lost
  const hadSW = !!navigator.serviceWorker.controller;
  navigator.serviceWorker.addEventListener("controllerchange", () => { if (hadSW && !started) location.reload(); });
}

applyTheme();
data = await (await fetch("data/world.json")).json();
w = new World(data);
loadTerrain(data.bbox).then((fn) => { terrainFn = fn; terrainState = fn ? "on" : "off"; if (fn) w.setTerrain(fn); renderSheet(); });
$("b-cont").hidden = !readSave(); $("b-new").disabled = false;
applyTexts(); refreshClock(); redraw(); initMap();
requestAnimationFrame(frame);
window.__game = { get world() { return w; }, CFG, MODES, metres, drawStop, drawLabel, drawBuilding, drawRoof, drawIndustry, drawPlane, drawWish, setMode, get mode() { return mode; } };
