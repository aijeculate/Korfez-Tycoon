// Körfez Tycoon — sandbox simulation core. No DOM and no map, so it also runs in Node for tests.
// Units: game minutes, metres, ₺. Coordinates are [lon, lat].

export const MODES = {
  BUS:   { color: "#D71920", cap: 50,  speed: 400, veh: 9000,   run: 45,  stop: "road",  trackKm: 0,      prefix: "" },
  TRAM:  { color: "#3DA548", cap: 160, speed: 430, veh: 45000,  run: 120, stop: "road",  trackKm: 35000,  prefix: "T" },
  METRO: { color: "#2A52A3", cap: 500, speed: 750, veh: 120000, run: 300, stop: "metro", trackKm: 90000, prefix: "M" },
  FERRY: { color: "#1D3C8F", cap: 300, speed: 380, veh: 60000,  run: 220, stop: "pier",  trackKm: 0,      prefix: "V" },
  TRUCK: { color: "#8A5A1F", cap: 30,  speed: 450, veh: 11000,  run: 70,  stop: "road",  trackKm: 0,      prefix: "K", cargo: true },
};
export const STOPS = {
  road:  { cost: 3000,  radius: 450 },
  metro: { cost: 60000, radius: 800 },
  pier:  { cost: 25000, radius: 600 },
};
export const CFG = {
  startMoney: 1500000, startTime: 6 * 60,
  trips: 700,                // trip wishes sampled per game minute across the whole city at peak factor 1
  patience: 90, fareBase: 16, fareKm: 3.4,
  roadKm: 28000, roadSnap: 90, walk: 350, dwell: 0.4,
  goodsJobs: 600,            // a stop whose catchment has this many jobs is a market that accepts goods and food
  processRate: 1.2, storeCap: 300,
  maxLoan: 2000000, loanStep: 100000, interestDay: 0.004,   // bank loan: 0.4% interest per game day
  upkeepDay: { road: 300, metro: 4000, pier: 2000 },          // per stop per game day
  trackUpkeepKm: { METRO: 3000, TRAM: 1200 }, roadUpkeepKm: 500,   // per km per game day
  subMult: 3, subOffer: 2 * 1440, subLast: 3 * 1440, subEvery: 240, subMax: 3,   // subsidies: 3x pay, offers last 2 days, awards 3 days
  metroGrade: 0.07, metroDeep: 220,   // steepest climb between two stations, deepest tunnel under a hill (m)
  roadGrade: 0.14, bridge: 6,         // steepest road, cost of bridge per km relative to road
};
// what each cargo pays: [₺ per unit, ₺ per unit and km]
export const CARGO = {
  produce: [10, 1.5], olives: [11, 1.6], grapes: [12, 1.7], wood: [7, 1.2], stone: [6, 1.0], coal: [6, 1.0], ore: [7, 1.1],
  steel: [14, 2.0], food: [16, 2.2], goods: [16, 2.2],
};
// industry chains, after OpenTTD's: primaries make cargo, secondaries turn what they accept into new cargo
export const INDUSTRY = {
  farm: { out: ["produce"], rate: 1.0 }, olive: { out: ["olives"], rate: 0.8 }, vineyard: { out: ["grapes"], rate: 0.8 },
  forest: { out: ["wood"], rate: 1.0 }, quarry: { out: ["stone"], rate: 1.2 }, coalmine: { out: ["coal"], rate: 1.5 }, oremine: { out: ["ore"], rate: 1.2 },
  power: { in: ["coal"] }, sawmill: { in: ["wood"], out: ["goods"] }, steel: { in: ["ore"], out: ["steel"] },
  factory: { in: ["produce", "steel"], out: ["goods"] }, food: { in: ["produce", "olives", "grapes"], out: ["food"] },
  toys: { in: ["wood", "steel"], out: ["goods"] }, cement: { in: ["stone", "coal"], out: ["goods"] },
  port: { in: ["goods", "food", "steel"] }, hotel: { in: ["food"], guests: true },
};
export const BOOK = ["fares", "cargo", "subsidy", "build", "vehicles", "running", "upkeep", "interest"];
const zeroBook = () => Object.fromEntries(BOOK.map((k) => [k, 0]));
const SEA = 0.5;   // below this many metres a point counts as sea
const HOUR = [0.12, 0.08, 0.06, 0.06, 0.1, 0.3, 0.7, 1.35, 1.5, 1.2, 0.9, 0.85, 0.95, 0.95, 0.9, 0.95, 1.15, 1.45, 1.5, 1.2, 0.9, 0.7, 0.5, 0.3];
const KX = Math.cos(38.4 * Math.PI / 180) * 111320, KY = 110540;
export const metres = (a, b) => Math.hypot((a[0] - b[0]) * KX, (a[1] - b[1]) * KY);

export function decodePolyline(s) {
  const out = []; let i = 0, lat = 0, lon = 0;
  while (i < s.length) {
    for (let w = 0; w < 2; w++) {
      let shift = 0, res = 0, b;
      do { b = s.charCodeAt(i++) - 63; res |= (b & 31) << shift; shift += 5; } while (b >= 32);
      const d = res & 1 ? ~(res >> 1) : res >> 1;
      if (w === 0) lat += d; else lon += d;
    }
    out.push([lon / 1e5, lat / 1e5]);
  }
  return out;
}
const pathLen = (pts) => { let l = 0; for (let i = 1; i < pts.length; i++) l += metres(pts[i - 1], pts[i]); return l; };
function pickCum(cum, r) { // first index whose cumulative weight exceeds r
  let lo = 0, hi = cum.length - 1;
  while (lo < hi) { const m = (lo + hi) >> 1; if (cum[m] > r) hi = m; else lo = m + 1; }
  return lo;
}

export class World {
  constructor(data, rng = Math.random) {
    this.rng = rng; this.bbox = data.bbox;
    // ---- street network
    this.gn = data.nodes.map(([lon, lat]) => ({ lon, lat, adj: [] }));
    this.ge = []; this.cells = new Map();
    for (const [a, b, poly] of data.edges) this._addEdge(a, b, decodePolyline(poly), false);
    // ---- people
    this.districts = data.districts.map(([name, lon, lat], id) => ({ id, name, lon, lat, pop: 0, jobs: 0, blocks: [] }));
    this.blocks = data.blocks.map(([lon, lat, pop, jobs, d, name], id) => ({ id, lon, lat, pop, jobs, d, name, stop: -1 }));
    this.industries = data.industries.map(([type, town, lon, lat], id) => ({ id, type, town, lon, lat, stop: -1, stock: 0, made: 0, taken: 0, lastMade: 0, lastTaken: 0 }));
    for (const ind of this.industries) if (INDUSTRY[ind.type]?.guests) { // a hotel brings visitors and staff to its block
      let b = null, bd = Infinity; for (const x of this.blocks) { const d = metres([x.lon, x.lat], [ind.lon, ind.lat]); if (d < bd) { bd = d; b = x; } }
      b.jobs += 500; b.pop += 250;
    }
    let cp = 0, cj = 0; this.cumPop = new Float64Array(this.blocks.length); this.cumJobs = new Float64Array(this.blocks.length);
    this.totalPop = 0;
    this.blocks.forEach((b, i) => { const d = this.districts[b.d]; d.pop += b.pop; d.jobs += b.jobs; d.blocks.push(b);
      this.cumPop[i] = cp += b.pop; this.cumJobs[i] = cj += b.jobs; this.totalPop += b.pop; });
    const ND = this.districts.length; this.ND = ND;
    for (const d of this.districts) {
      let p = 0, j = 0; d.cumPop = d.blocks.map((b) => (p += b.pop)); d.cumJobs = d.blocks.map((b) => (j += b.jobs));
      d.toJobs = new Float64Array(ND); d.toHomes = new Float64Array(ND); let a = 0, h = 0;
      this.districts.forEach((o, k) => { const f = Math.exp(-metres([d.lon, d.lat], [o.lon, o.lat]) / 7000);
        d.toJobs[k] = a += o.jobs * f; d.toHomes[k] = h += o.pop * f; });
    }
    this.need = new Float32Array(ND * ND);
    this.piers = data.piers.map(([name, lon, lat], id) => ({ id, name, lon, lat, stop: -1 }));
    this.real = data.real;
    // ---- player state
    this.stops = []; this.routes = new Map(); this.routeSeq = 0; this.counters = {};
    this.money = CFG.startMoney; this.t = CFG.startTime;
    this.delivered = 0; this.lost = 0; this.sat = 0.8; this.cargoDelivered = 0; this.covered = 0;
    this.spawnAcc = 0; this.minuteAcc = 0; this.dirty = true; this.version = 0; this.free = false;
    this.log = []; this.events = []; this.dcache = new Map(); this.adjS = [];
    this.elev = null; this.replaying = false;   // elev(lon, lat) in metres, set once terrain has loaded
    this.loan = 0; this.today = zeroBook(); this.hist = []; this.dayNo = Math.floor(this.t / 1440);
    this.subs = []; this.subSeq = 0; this.subAcc = CFG.subEvery - 30;
  }

  // ================================================================ street graph
  _addEdge(a, b, pts, built) {
    const e = { id: this.ge.length, a, b, pts, len: pathLen(pts), built, dead: false };
    this.ge.push(e); this.gn[a].adj.push(e.id); this.gn[b].adj.push(e.id);
    const seen = new Set();
    for (let i = 1; i < pts.length; i++) { // register every 250 m cell the segment passes through
      const n = Math.max(1, Math.ceil(metres(pts[i - 1], pts[i]) / 180));
      for (let k = 0; k <= n; k++) {
        const key = Math.floor((pts[i - 1][0] + (pts[i][0] - pts[i - 1][0]) * k / n) * KX / 250) + "," + Math.floor((pts[i - 1][1] + (pts[i][1] - pts[i - 1][1]) * k / n) * KY / 250);
        if (!seen.has(key)) { seen.add(key); let c = this.cells.get(key); if (!c) this.cells.set(key, (c = [])); c.push(e.id); }
      }
    }
    return e;
  }
  nearestRoad(lon, lat, maxM) {
    const px = lon * KX, py = lat * KY, r = Math.ceil(maxM / 250), cx = Math.floor(px / 250), cy = Math.floor(py / 250);
    let best = null; const done = new Set();
    for (let dx = -r; dx <= r; dx++) for (let dy = -r; dy <= r; dy++) {
      const c = this.cells.get((cx + dx) + "," + (cy + dy)); if (!c) continue;
      for (const id of c) {
        if (done.has(id)) continue; done.add(id);
        const e = this.ge[id]; if (e.dead) continue;
        for (let i = 1; i < e.pts.length; i++) {
          const ax = e.pts[i - 1][0] * KX, ay = e.pts[i - 1][1] * KY, bx = e.pts[i][0] * KX, by = e.pts[i][1] * KY;
          const vx = bx - ax, vy = by - ay, l2 = vx * vx + vy * vy;
          const f = l2 ? Math.max(0, Math.min(1, ((px - ax) * vx + (py - ay) * vy) / l2)) : 0;
          const d = Math.hypot(px - ax - f * vx, py - ay - f * vy);
          if (d <= maxM && (!best || d < best.d)) best = { d, e, i, f, lon: (ax + f * vx) / KX, lat: (ay + f * vy) / KY };
        }
      }
    }
    return best;
  }
  _splitAt(nr) { // turn a point on an edge into a graph node
    const e = nr.e, p = [nr.lon, nr.lat];
    if (metres(p, e.pts[0]) < 12) return e.a;
    if (metres(p, e.pts[e.pts.length - 1]) < 12) return e.b;
    const id = this.gn.length; this.gn.push({ lon: p[0], lat: p[1], adj: [] });
    e.dead = true;
    this.gn[e.a].adj = this.gn[e.a].adj.filter((x) => x !== e.id); this.gn[e.b].adj = this.gn[e.b].adj.filter((x) => x !== e.id);
    this._addEdge(e.a, id, [...e.pts.slice(0, nr.i), p], e.built);
    this._addEdge(id, e.b, [p, ...e.pts.slice(nr.i)], e.built);
    return id;
  }
  findPath(from, to) { // A* over the street graph; returns the coordinates or null
    if (from === to) return [[this.gn[from].lon, this.gn[from].lat]];
    const n = this.gn.length, g = new Float64Array(n).fill(Infinity), via = new Int32Array(n).fill(-1), closed = new Uint8Array(n);
    const goal = [this.gn[to].lon, this.gn[to].lat], h = (i) => metres([this.gn[i].lon, this.gn[i].lat], goal);
    const heap = [[h(from), from]]; g[from] = 0;
    const push = (it) => { let i = heap.push(it) - 1; while (i > 0) { const p = (i - 1) >> 1; if (heap[p][0] <= heap[i][0]) break; [heap[p], heap[i]] = [heap[i], heap[p]]; i = p; } };
    const pop = () => { const top = heap[0], last = heap.pop(); if (heap.length) { heap[0] = last; let i = 0;
      for (;;) { const l = 2 * i + 1, r = l + 1; let m = i; if (l < heap.length && heap[l][0] < heap[m][0]) m = l; if (r < heap.length && heap[r][0] < heap[m][0]) m = r; if (m === i) break; [heap[m], heap[i]] = [heap[i], heap[m]]; i = m; } } return top; };
    while (heap.length) {
      const u = pop()[1]; if (closed[u]) continue; closed[u] = 1;
      if (u === to) break;
      for (const id of this.gn[u].adj) { const e = this.ge[id], v = e.a === u ? e.b : e.a, nd = g[u] + e.len;
        if (nd < g[v]) { g[v] = nd; via[v] = id; push([nd + h(v), v]); } }
    }
    if (!isFinite(g[to])) return null;
    const out = []; let u = to;
    while (u !== from) { const e = this.ge[via[u]], fwd = e.b === u; const pts = fwd ? e.pts : [...e.pts].reverse();
      for (let i = pts.length - 1; i > 0; i--) out.push(pts[i]); u = fwd ? e.a : e.b; }
    out.push([this.gn[from].lon, this.gn[from].lat]);
    return out.reverse();
  }

  // ================================================================ player actions
  _pay(cost, cat = "build") { if (this.free) return true; if (this.money < cost) return false; this._book(cat, -cost); return true; }
  _book(cat, amt, route) { this.money += amt; this.today[cat] += amt; if (route) { if (amt > 0) route.today.inc += amt; else route.today.cost -= amt; } }
  borrow() { const a = Math.min(CFG.loanStep, CFG.maxLoan - this.loan); if (a <= 0) return false; this.loan += a; this.money += a; return true; }
  repay() { const a = Math.min(CFG.loanStep, this.loan); if (a <= 0 || this.money < a) return false; this.loan -= a; this.money -= a; return true; }
  setTerrain(fn) { this.elev = fn; }
  get terrainOn() { return !!this.elev && !this.replaying; }
  /** Height profile of a straight line, for tunnels, ferries and new roads. */
  profile(a, b, step = 50) {
    const len = metres(a, b), n = Math.max(2, Math.ceil(len / step)), out = [];
    for (let i = 0; i <= n; i++) { const f = i / n; out.push({ f, d: f * len, e: this.elev(a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f) }); }
    return { len, pts: out };
  }
  // straight underground or ferry leg: how much is under the sea, crosses land, or sits under high ground
  _leg(a, b) {
    const { len, pts } = this.profile(a, b), ea = pts[0].e, eb = pts[pts.length - 1].e, seg = len / (pts.length - 1);
    let sea = 0, land = 0, deep = 0, mult = 0;
    for (const p of pts) {
      if (!isFinite(p.e)) { mult += 1; continue; }
      const under = p.e < SEA;
      if (under) sea += seg; else if (p.e > 3 && p.d > 150 && len - p.d > 150) land += seg;
      const h = p.e - (ea + (eb - ea) * p.f); if (h > deep) deep = h;   // rock above a tunnel running straight between the stations
      mult += 1 + (under ? 2 : 0) + Math.max(0, h - 40) / 80;
    }
    return { len, sea, land, deep, mult: mult / pts.length, grade: isFinite(ea) && isFinite(eb) ? Math.abs(eb - ea) / len : 0 };
  }
  inBox(lon, lat) { const b = this.bbox; return lon >= b[0] && lon <= b[2] && lat >= b[1] && lat <= b[3]; }
  get liveStops() { return this.stops.filter((s) => !s.dead); }

  /** Where a stop of this kind would go if the player taps here: { lon, lat, ... } or { err }. */
  stopSite(kind, lon, lat) {
    if (!this.inBox(lon, lat)) return { err: "outside" };
    if (kind === "metro" && this.terrainOn && this.elev(lon, lat) < SEA) return { err: "sea" };
    let site = { lon, lat };
    if (kind === "road") { const nr = this.nearestRoad(lon, lat, CFG.roadSnap); if (!nr) return { err: "noRoad" }; site = { lon: nr.lon, lat: nr.lat, nr }; }
    else if (kind === "pier") {
      let best = null, bd = 700; for (const p of this.piers) { const d = metres([lon, lat], [p.lon, p.lat]); if (d < bd) { bd = d; best = p; } }
      if (!best) return { err: "noPier" }; if (best.stop >= 0) return { err: "tooClose" };
      site = { lon: best.lon, lat: best.lat, pier: best };
    }
    for (const s of this.stops) if (!s.dead && s.kind === kind && metres([s.lon, s.lat], [site.lon, site.lat]) < 80) return { err: "tooClose" };
    return site;
  }
  placeStop(kind, lon, lat) {
    const site = this.stopSite(kind, lon, lat); if (site.err) return site;
    if (!this._pay(STOPS[kind].cost)) return { err: "money" };
    let near = null, bd = Infinity;
    for (const b of this.blocks) { const d = metres([b.lon, b.lat], [site.lon, site.lat]); if (d < bd) { bd = d; near = b; } }
    let name = site.pier ? site.pier.name : near.name, k = 1; const base = name;
    while (this.stops.some((s) => !s.dead && s.kind === kind && s.name === name)) name = `${base} ${++k}`;
    const stop = { id: this.stops.length, kind, lon: site.lon, lat: site.lat, name, node: kind === "road" ? this._splitAt(site.nr) : -1,
      wait: [], waitN: 0, pop: 0, jobs: 0, cargo: {}, accepts: new Set(), walk: [], routes: new Set(), dead: false, ind: [], d: near.d };
    if (stop.node >= 0) { stop.lon = this.gn[stop.node].lon; stop.lat = this.gn[stop.node].lat; }
    if (site.pier) site.pier.stop = stop.id;
    this.stops.push(stop); this.log.push(["stop", kind, lon, lat]); this._catchments(); this.dirty = true;
    return { stop };
  }
  removeStop(id) {
    const s = this.stops[id]; if (!s || s.dead || s.routes.size) return false;
    s.dead = true; s.wait = []; s.waitN = 0; for (const p of this.piers) if (p.stop === id) p.stop = -1;
    this.log.push(["rmstop", id]); this._catchments(); this.dirty = true; return true;
  }
  roadPlan(a, b) { // a, b: [lon, lat]
    const len = metres(a, b); if (len < 30) return { err: "tooShort" };
    if (!this.inBox(a[0], a[1]) || !this.inBox(b[0], b[1])) return { err: "outside" };
    let sea = 0;
    if (this.terrainOn) { // roads can't climb cliffs; over water they become bridges, which cost far more
      const { pts } = this.profile(a, b, 100), seg = len / (pts.length - 1);
      for (let i = 1; i < pts.length; i++) {
        if (pts[i].e < SEA) sea += seg;
        else if (pts[i - 1].e >= SEA && Math.abs(pts[i].e - pts[i - 1].e) / seg > CFG.roadGrade) return { err: "roadSteep" };
      }
    }
    return { len, sea, cost: Math.round(((len - sea) + sea * CFG.bridge) / 1000 * CFG.roadKm / 100) * 100 };
  }
  buildRoad(a, b) {
    const plan = this.roadPlan(a, b); if (plan.err) return plan;
    if (!this._pay(plan.cost)) return { err: "money" };
    const end = (p) => { const nr = this.nearestRoad(p[0], p[1], 70); if (nr) return this._splitAt(nr);
      this.gn.push({ lon: p[0], lat: p[1], adj: [] }); return this.gn.length - 1; };
    const na = end(a), nb = end(b);
    if (na === nb) { if (!this.free) this._book("build", plan.cost); return { err: "tooShort" }; }
    const e = this._addEdge(na, nb, [[this.gn[na].lon, this.gn[na].lat], [this.gn[nb].lon, this.gn[nb].lat]], true);
    this.log.push(["road", a[0], a[1], b[0], b[1]]); this.version++;
    return { edge: e };
  }
  /** Geometry and price of a route through these stops, or { err }. */
  routePlan(mode, ids) {
    const m = MODES[mode]; if (!m) return { err: "mode" };
    const stops = ids.map((i) => this.stops[i]);
    if (stops.some((s) => !s || s.dead || s.kind !== m.stop)) return { err: "kind" };
    if (new Set(ids).size !== ids.length) return { err: "repeat" };
    const coords = [[stops[0].lon, stops[0].lat]], at = [0]; let len = 0;
    for (let i = 1; i < stops.length; i++) {
      const leg = m.stop === "road" ? this.findPath(stops[i - 1].node, stops[i].node) : [[stops[i - 1].lon, stops[i - 1].lat], [stops[i].lon, stops[i].lat]];
      if (!leg) return { err: "noPath", at: i };
      for (let k = 1; k < leg.length; k++) { len += metres(leg[k - 1], leg[k]); coords.push(leg[k]); }
      at.push(len);
    }
    let track = Math.round(len / 1000 * m.trackKm / 100) * 100, terr = null;
    if (this.terrainOn && (mode === "METRO" || mode === "FERRY")) {
      terr = { sea: 0, deep: 0 }; let w = 0;
      for (let i = 1; i < stops.length; i++) {
        const r = this._leg([stops[i - 1].lon, stops[i - 1].lat], [stops[i].lon, stops[i].lat]);
        if (mode === "FERRY" && r.land > 200) return { err: "land", at: i };
        if (mode === "METRO" && r.grade > CFG.metroGrade) return { err: "steep", at: i };
        if (mode === "METRO" && r.deep > CFG.metroDeep) return { err: "mountain", at: i };
        terr.sea += r.sea; terr.deep = Math.max(terr.deep, r.deep); w += r.mult * r.len;
      }
      track = Math.round(len / 1000 * m.trackKm * (w / Math.max(1, len)) / 100) * 100;
    }
    return { coords, at, len, track, cost: track + m.veh, terr };
  }
  createRoute(mode, ids) {
    if (ids.length < 2) return { err: "few" };
    const plan = this.routePlan(mode, ids); if (plan.err) return plan;
    if (!this.free && this.money < plan.cost) return { err: "money" };
    this._pay(plan.track, "build"); this._pay(MODES[mode].veh, "vehicles");
    const m = MODES[mode], n = (this.counters[mode] = (this.counters[mode] || 0) + 1);
    const cum = new Float64Array(plan.coords.length);
    for (let i = 1; i < cum.length; i++) cum[i] = cum[i - 1] + metres(plan.coords[i - 1], plan.coords[i]);
    const route = { id: ++this.routeSeq, mode, m, name: m.prefix + n, coords: plan.coords, cum, len: plan.len,
      stops: ids.map((id, i) => ({ stop: id, s: plan.at[i] })), vehicles: [], boardings: 0, loadEma: 0, income: 0, memo: new Map(), pen: 5, takes: {},
      today: { inc: 0, cost: 0 }, hist: [] };
    this.routes.set(route.id, route); for (const id of ids) this.stops[id].routes.add(route.id);
    this._spawnVehicle(route); this.log.push(["route", mode, ids.slice()]); this.dirty = true;
    return { route };
  }
  addVehicle(id) {
    const r = this.routes.get(id); if (!r || !this._pay(r.m.veh, "vehicles")) return false;
    this._spawnVehicle(r); this.log.push(["addv", id]); this.dirty = true; return true;
  }
  removeVehicle(id) {
    const r = this.routes.get(id); if (!r || r.vehicles.length <= 1) return false;
    this._unload(r, r.vehicles.pop()); if (!this.free) this._book("vehicles", r.m.veh * 0.5);
    this.log.push(["remv", id]); this.dirty = true; return true;
  }
  deleteRoute(id) {
    const r = this.routes.get(id); if (!r) return false;
    for (const v of r.vehicles) { this._unload(r, v); if (!this.free) this._book("vehicles", r.m.veh * 0.5); }
    this.routes.delete(id); for (const s of r.stops) this.stops[s.stop].routes.delete(id);
    this.log.push(["rmroute", id]); this.dirty = true; return true;
  }
  _unload(r, v) {
    let best = r.stops[0]; for (const s of r.stops) if (Math.abs(s.s - v.pos) < Math.abs(best.s - v.pos)) best = s;
    const stop = this.stops[best.stop];
    for (const g of v.load) { stop.wait.push({ dest: g.dest, org: g.org, t0: this.t }); stop.waitN++; }
    v.load = []; v.n = 0;
  }
  _spawnVehicle(r) {
    const v = { pos: 0, dir: 1, load: [], n: 0, dwell: 0, c: {}, from: {} };
    const C = 2 * r.len;
    if (r.vehicles.length) { // drop it into the widest gap of the loop
      const ph = r.vehicles.map((u) => (u.dir > 0 ? u.pos : C - u.pos)).sort((x, y) => x - y);
      let gap = ph[0] + C - ph[ph.length - 1], at = (ph[ph.length - 1] + gap / 2) % C;
      for (let i = 1; i < ph.length; i++) if (ph[i] - ph[i - 1] > gap) { gap = ph[i] - ph[i - 1]; at = ph[i - 1] + gap / 2; }
      if (at <= r.len) v.pos = at; else { v.pos = C - at; v.dir = -1; }
    }
    r.vehicles.push(v);
  }

  // ================================================================ who lives and works near which stop
  _catchments() {
    const live = this.liveStops;
    for (const s of live) { s.pop = 0; s.jobs = 0; s.walk = []; s.ind = []; }
    let cov = 0;
    for (const b of this.blocks) {
      let best = -1, bd = Infinity;
      for (const s of live) { const d = metres([b.lon, b.lat], [s.lon, s.lat]); if (d < STOPS[s.kind].radius && d < bd) { bd = d; best = s.id; } }
      b.stop = best; if (best >= 0) { this.stops[best].pop += b.pop; this.stops[best].jobs += b.jobs; cov += b.pop; }
    }
    this.covered = cov / this.totalPop;
    for (const ind of this.industries) {
      let best = -1, bd = 600;
      for (const s of live) if (s.kind === "road") { const d = metres([ind.lon, ind.lat], [s.lon, s.lat]); if (d < bd) { bd = d; best = s.id; } }
      ind.stop = best; if (best >= 0) this.stops[best].ind.push(ind);
    }
    for (const s of live) { // a stop accepts what its industries take in; busy job areas are markets for goods and food
      s.accepts = new Set(s.ind.flatMap((i) => INDUSTRY[i.type].in || []));
      if (s.kind === "road" && s.jobs >= CFG.goodsJobs) { s.accepts.add("goods"); s.accepts.add("food"); }
      for (const c of s.ind.flatMap((i) => INDUSTRY[i.type].out || [])) s.accepts.delete(c);
    }
    for (let i = 0; i < live.length; i++) for (let j = i + 1; j < live.length; j++) {
      const d = metres([live[i].lon, live[i].lat], [live[j].lon, live[j].lat]);
      if (d <= CFG.walk) { const c = 3 + d / 75; live[i].walk.push({ to: live[j].id, cost: c }); live[j].walk.push({ to: live[i].id, cost: c }); }
    }
  }

  // ================================================================ passenger routing over the player's network
  _reroute() {
    this.dirty = false; this.version++; this.dcache.clear();
    const adj = (this.adjS = this.stops.map(() => []));
    for (const s of this.stops) if (!s.dead) for (const w of s.walk) adj[s.id].push(w.to, w.cost);
    for (const r of this.routes.values()) {
      r.memo.clear(); const st = r.stops, k = st.length, sp = r.m.speed;
      r.pen = Math.max(2, Math.min(25, (2 * r.len / sp) / (2 * r.vehicles.length))) + 1;
      if (r.m.cargo) { r.takes = new Set(st.flatMap((x) => [...this.stops[x.stop].accepts])); continue; }
      for (let i = 0; i < k; i++) for (let j = 0; j < k; j++) if (i !== j)
        adj[st[i].stop].push(st[j].stop, r.pen + Math.abs(st[i].s - st[j].s) / sp + CFG.dwell * (Math.abs(i - j) - 1));
    }
  }
  /** Travel minutes from every stop to `dest` (computed on demand, cached until the network changes). */
  distTo(dest) {
    let D = this.dcache.get(dest); if (D) return D;
    const n = this.stops.length; D = new Float32Array(n).fill(Infinity); D[dest] = 0;
    const done = new Uint8Array(n), adj = this.adjS;
    for (;;) {
      let u = -1, bd = Infinity;
      for (let i = 0; i < n; i++) if (!done[i] && D[i] < bd) { bd = D[i]; u = i; }
      if (u < 0) break; done[u] = 1;
      const e = adj[u]; for (let x = 0; x < e.length; x += 2) { const nd = bd + e[x + 1]; if (nd < D[e[x]]) D[e[x]] = nd; }
    }
    this.dcache.set(dest, D); return D;
  }
  _plan(r, i, dir, dest) { // stop index to get off at, or -1 for "don't board"
    const key = (i * 2 + (dir > 0 ? 1 : 0)) * 100000 + dest;
    let res = r.memo.get(key); if (res !== undefined) return res;
    const st = r.stops, D = this.distTo(dest), sp = r.m.speed, now = D[st[i].stop];
    res = -1;
    if (isFinite(now)) {
      let best = Infinity;
      for (let j = i + dir; j >= 0 && j < st.length; j += dir) {
        const rest = D[st[j].stop]; if (!(rest < now - 1e-3)) continue;
        const c = Math.abs(st[j].s - st[i].s) / sp + rest; if (c < best) { best = c; res = j; }
      }
      if (res >= 0 && r.pen + best > now * 1.2 + 3) res = -1;
    }
    r.memo.set(key, res); return res;
  }
  _settle(g, stop, route) { // a passenger is on foot at `stop`: finished, walks on to a nearby stop, or waits here
    const D = this.distTo(g.dest);
    for (let hop = 0; hop < 4 && stop.id !== g.dest; hop++) {
      let next = null;
      for (const w of stop.walk) if (w.cost + D[w.to] <= D[stop.id] + 1e-3 && D[w.to] < D[stop.id]) { next = this.stops[w.to]; break; }
      if (!next) break; stop = next;
    }
    if (stop.id === g.dest) {
      const a = this.stops[g.org], f = CFG.fareBase + CFG.fareKm * metres([a.lon, a.lat], [stop.lon, stop.lat]) / 1000;
      this._book("fares", f, route); this.delivered++; this.sat += (1 - this.sat) * 0.004; if (route) route.income += f;
      const sub = this._subFor("pax", null, a, stop); if (sub) this._book("subsidy", f * (CFG.subMult - 1), route);
    } else { stop.wait.push({ dest: g.dest, org: g.org, t0: this.t }); stop.waitN++; }
  }

  // ================================================================ time
  get day() { return Math.floor(this.t / 1440) + 1; }
  get clock() { const m = Math.floor(this.t % 1440); return [Math.floor(m / 60), m % 60]; }
  pointAt(r, pos) {
    const cum = r.cum; let lo = 1, hi = cum.length - 1;
    while (lo < hi) { const mid = (lo + hi) >> 1; if (cum[mid] < pos) lo = mid + 1; else hi = mid; }
    const a = r.coords[lo - 1], b = r.coords[lo], span = cum[lo] - cum[lo - 1];
    const f = span > 0 ? Math.max(0, Math.min(1, (pos - cum[lo - 1]) / span)) : 0;
    return [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f];
  }
  step(dt) { while (dt > 0) { const h = Math.min(dt, 0.5); this._tick(h); dt -= h; } }
  _tick(dt) {
    if (this.dirty) this._reroute();
    this.t += dt;
    const hr = Math.floor((this.t % 1440) / 60);
    this.spawnAcc += CFG.trips * HOUR[hr] * dt;
    while (this.spawnAcc >= 1) { this.spawnAcc--; this._trip(hr); }
    for (const r of this.routes.values()) for (const v of r.vehicles) this._move(r, v, dt);
    this.minuteAcc += dt;
    if (this.minuteAcc >= 1) {
      const m = this.minuteAcc; this.minuteAcc = 0;
      for (const r of this.routes.values()) this._book("running", -r.vehicles.length * r.m.run / 60 * m, r);
      let up = 0;
      for (const s of this.stops) if (!s.dead) up += CFG.upkeepDay[s.kind];
      for (const r of this.routes.values()) up += (CFG.trackUpkeepKm[r.mode] || 0) * r.len / 1000;
      for (const e of this.ge) if (e.built && !e.dead) up += CFG.roadUpkeepKm * e.len / 1000;
      if (!this.free) { this._book("upkeep", -up / 1440 * m); this._book("interest", -this.loan * CFG.interestDay / 1440 * m); }
      for (const s of this.stops) {
        if (s.dead || !s.wait.length || this.t - s.wait[0].t0 <= CFG.patience) continue;
        let k = 0; while (k < s.wait.length && this.t - s.wait[k].t0 > CFG.patience) k++;
        s.wait.splice(0, k); s.waitN -= k; this.lost += k; this.sat *= Math.pow(0.996, k);
      }
      for (const ind of this.industries) { // primaries make cargo; secondaries turn delivered cargo into new cargo
        if (ind.stop < 0) continue; const spec = INDUSTRY[ind.type], c = this.stops[ind.stop].cargo;
        let q = 0;
        if (spec.rate) q = spec.rate * m;
        else if (spec.out && ind.stock > 0) { q = Math.min(ind.stock, CFG.processRate * m); ind.stock -= q; }
        else if (!spec.out) ind.stock = 0;   // power stations, the port and hotels simply use it up
        for (const o of spec.out || []) { const add = Math.min(q / spec.out.length, CFG.storeCap - (c[o] || 0)); if (add > 0) { c[o] = (c[o] || 0) + add; ind.made += add; } }
      }
      this._subsidies(m);
      const dn = Math.floor(this.t / 1440); if (dn !== this.dayNo) this._newDay(dn);
      const decay = Math.pow(0.995, m); for (let i = 0; i < this.need.length; i++) this.need[i] *= decay;
    }
  }
  _trip(hr) { // one person somewhere in the city wants to travel: can the player's network take them?
    const toWork = this.rng() < (hr >= 5 && hr < 11 ? 0.82 : hr >= 15 && hr < 21 ? 0.18 : 0.5);
    const cum = toWork ? this.cumPop : this.cumJobs;
    const o = this.blocks[pickCum(cum, this.rng() * cum[cum.length - 1])], od = this.districts[o.d];
    const dc = toWork ? od.toJobs : od.toHomes, dd = this.districts[pickCum(dc, this.rng() * dc[dc.length - 1])];
    const bc = toWork ? dd.cumJobs : dd.cumPop; if (!bc.length || !bc[bc.length - 1]) return;
    const d = dd.blocks[pickCum(bc, this.rng() * bc[bc.length - 1])];
    if (d === o || (o.stop >= 0 && o.stop === d.stop)) return;
    if (o.stop < 0 || d.stop < 0) { this.need[o.d * this.ND + d.d]++; return; }
    const T = this.distTo(d.stop)[o.stop];
    if (!isFinite(T)) { this.need[o.d * this.ND + d.d]++; return; }
    const car = metres([o.lon, o.lat], [d.lon, d.lat]) / 550 + 6;     // slow service loses riders to the car
    if (this.rng() > Math.max(0.1, Math.min(1, 2.2 * car / T))) return;
    this._settle({ dest: d.stop, org: o.stop, t0: this.t }, this.stops[o.stop], null);
  }
  _newDay(dn) { // close the books for the day
    this.dayNo = dn; this.hist.push({ day: dn - 1, ...this.today }); if (this.hist.length > 7) this.hist.shift(); this.today = zeroBook();
    for (const r of this.routes.values()) { r.hist.push(r.today); if (r.hist.length > 7) r.hist.shift(); r.today = { inc: 0, cost: 0 }; }
    for (const i of this.industries) { i.lastMade = i.made; i.lastTaken = i.taken; i.made = 0; i.taken = 0; }
  }
  /** Profit of a line: yesterday's if there was one, else today's so far. */
  lineProfit(r) { const d = r.hist[r.hist.length - 1] || r.today; return { inc: d.inc, cost: d.cost, net: d.inc - d.cost, full: !!r.hist.length }; }
  // ---- subsidies, after OpenTTD: the city offers a bonus for a link nobody serves yet; the first to deliver gets 3x pay for a while
  _subsidies(m) {
    for (const x of this.subs) if (this.t > x.until) { x.gone = true; if (x.won) this.events.push({ type: "subEnd", sub: x }); }
    this.subs = this.subs.filter((x) => !x.gone);
    this.subAcc += m; if (this.subAcc < CFG.subEvery || this.replaying) return; this.subAcc = 0;
    if (this.subs.filter((x) => !x.won).length >= CFG.subMax) return;
    const x = this.rng() < 0.5 ? this._paxOffer() : this._cargoOffer(); if (!x) return;
    x.id = ++this.subSeq; x.until = this.t + CFG.subOffer; x.won = false; this.subs.push(x); this.events.push({ type: "subOffer", sub: x });
  }
  _paxOffer() {
    const cand = this.needs(12).filter((n) => metres([n.a.lon, n.a.lat], [n.b.lon, n.b.lat]) > 3500 && !this.subs.some((x) => x.kind === "pax" && x.a === n.a.id && x.b === n.b.id));
    if (!cand.length) return null; const n = cand[Math.floor(this.rng() * cand.length)];
    return { kind: "pax", a: n.a.id, b: n.b.id, km: metres([n.a.lon, n.a.lat], [n.b.lon, n.b.lat]) / 1000 };
  }
  _cargoOffer() {
    const src = this.industries.filter((i) => INDUSTRY[i.type].out), pick = src[Math.floor(this.rng() * src.length)];
    for (const c of INDUSTRY[pick.type].out) {
      const dst = this.industries.filter((i) => (INDUSTRY[i.type].in || []).includes(c)).map((i) => ({ i, d: metres([i.lon, i.lat], [pick.lon, pick.lat]) })).filter((o) => o.d > 3000 && o.d < 30000);
      if (!dst.length || this.subs.some((x) => x.kind === "cargo" && x.a === pick.id && x.cargo === c)) continue;
      const to = dst.sort((p, q) => p.d - q.d)[Math.floor(this.rng() * Math.min(3, dst.length))];
      return { kind: "cargo", cargo: c, a: pick.id, b: to.i.id, km: to.d / 1000 };
    }
    return null;
  }
  _subFor(kind, cargo, from, to) { // a delivery from stop `from` to stop `to`: does it claim or use a subsidy?
    for (const x of this.subs) {
      const hit = kind === "pax" && x.kind === "pax" ? (from.d === x.a && to.d === x.b) || (from.d === x.b && to.d === x.a)
        : kind === "cargo" && x.kind === "cargo" && x.cargo === cargo && from.ind.some((i) => i.id === x.a) && to.ind.some((i) => i.id === x.b);
      if (!hit) continue;
      if (!x.won) { x.won = true; x.until = this.t + CFG.subLast; this.events.push({ type: "subWon", sub: x }); }
      return x;
    }
    return null;
  }
  /** Biggest travel wishes the network cannot serve yet, as district pairs. */
  needs(n = 8) {
    const ND = this.ND, out = [];
    for (let a = 0; a < ND; a++) for (let b = a + 1; b < ND; b++) { const v = this.need[a * ND + b] + this.need[b * ND + a]; if (v > 1.5) out.push({ a: this.districts[a], b: this.districts[b], perHour: v * 0.3 }); }
    return out.sort((x, y) => y.perHour - x.perHour).slice(0, n);
  }
  _move(r, v, dt) {
    const st = r.stops, sp = r.m.speed, last = st.length - 1;
    let rem = dt, guard = 0;
    while (rem > 1e-9 && guard++ < 50) {
      if (v.dwell > 0) { const u = Math.min(v.dwell, rem); v.dwell -= u; rem -= u; continue; }
      let ti = -1;
      if (v.dir > 0) { for (let i = 0; i <= last; i++) if (st[i].s > v.pos + 0.5) { ti = i; break; } }
      else { for (let i = last; i >= 0; i--) if (st[i].s < v.pos - 0.5) { ti = i; break; } }
      if (ti < 0) { v.dir = -v.dir; this._arrive(r, v, v.dir > 0 ? 0 : last); if (v.dwell <= 0) v.dwell = 0.2; continue; }
      const need = Math.abs(st[ti].s - v.pos) / sp;
      if (need <= rem) { v.pos = st[ti].s; rem -= need; if (ti === 0) v.dir = 1; else if (ti === last) v.dir = -1; this._arrive(r, v, ti); }
      else { v.pos += v.dir * sp * rem; rem = 0; }
    }
  }
  _arrive(r, v, i) {
    const stop = this.stops[r.stops[i].stop], cap = r.m.cap; let moved = false;
    if (r.m.cargo) {
      for (const t of Object.keys(v.c)) { // deliver what this stop accepts
        if (!(v.c[t] > 0) || !stop.accepts.has(t)) continue;
        const a = this.stops[v.from[t]], q = v.c[t], pay = q * (CARGO[t][0] + CARGO[t][1] * metres([a.lon, a.lat], [stop.lon, stop.lat]) / 1000);
        this._book("cargo", pay, r); r.income += pay; this.cargoDelivered += q; r.boardings += q;
        const sub = this._subFor("cargo", t, a, stop); if (sub) this._book("subsidy", pay * (CFG.subMult - 1), r);
        const ind = stop.ind.find((x) => (INDUSTRY[x.type].in || []).includes(t)); if (ind) ind.stock += q;
        v.c[t] = 0; moved = true;
      }
      for (const [t, have] of Object.entries(stop.cargo)) { // load what another stop on the line accepts
        const room = cap - Object.values(v.c).reduce((x, y) => x + y, 0);
        if (room <= 0 || have < 1 || !r.takes.has(t) || stop.accepts.has(t)) continue;
        const q = Math.min(room, Math.floor(have)); stop.cargo[t] -= q; v.c[t] = (v.c[t] || 0) + q; v.from[t] = stop.id; moved = true;
        for (const ind of stop.ind) if ((INDUSTRY[ind.type].out || []).includes(t)) { ind.taken += q; break; }
      }
      v.n = Object.values(v.c).reduce((x, y) => x + y, 0);
    } else {
      if (v.n) {
        const keep = [];
        for (const g of v.load) { if (g.off !== stop.id) { keep.push(g); continue; } moved = true; this._settle(g, stop, r); }
        v.load = keep; v.n = keep.length;
      }
      if (stop.waitN && v.n < cap) {
        const w = stop.wait; let k = 0;
        for (let x = 0; x < w.length; x++) {
          const g = w[x];
          if (v.n < cap) { const j = this._plan(r, i, v.dir, g.dest);
            if (j >= 0) { v.load.push({ dest: g.dest, org: g.org, off: r.stops[j].stop }); v.n++; r.boardings++; moved = true; continue; } }
          w[k++] = g;
        }
        w.length = k; stop.waitN = k;
      }
    }
    r.loadEma += (v.n / cap - r.loadEma) * 0.08;
    v.dwell = moved ? CFG.dwell : 0.05;
  }

  // ================================================================ save and load (the build history is replayed)
  serialize() {
    const lines = {}; for (const r of this.routes.values()) lines[r.id] = { hist: r.hist, today: r.today, income: r.income, boardings: r.boardings };
    return { v: 2, log: this.log, money: Math.round(this.money), t: this.t, delivered: this.delivered, lost: this.lost, cargo: this.cargoDelivered, sat: this.sat,
      loan: this.loan, today: this.today, hist: this.hist, subs: this.subs, subSeq: this.subSeq, lines };
  }
  restore(save) {
    this.free = true; this.replaying = true;   // a saved network is rebuilt as it was, whatever the terrain says
    for (const a of save.log) {
      if (a[0] === "stop") this.placeStop(a[1], a[2], a[3]); else if (a[0] === "rmstop") this.removeStop(a[1]);
      else if (a[0] === "road") this.buildRoad([a[1], a[2]], [a[3], a[4]]); else if (a[0] === "route") this.createRoute(a[1], a[2]);
      else if (a[0] === "addv") this.addVehicle(a[1]); else if (a[0] === "remv") this.removeVehicle(a[1]); else if (a[0] === "rmroute") this.deleteRoute(a[1]);
    }
    this.free = false; this.replaying = false; this.log = save.log.slice(); this.money = save.money; this.t = save.t; this.delivered = save.delivered || 0; this.lost = save.lost || 0;
    this.cargoDelivered = save.cargo || 0; this.sat = save.sat ?? 0.8;
    this.loan = save.loan || 0; this.today = { ...zeroBook(), ...(save.today || {}) }; this.hist = save.hist || []; this.dayNo = Math.floor(this.t / 1440);
    this.subs = save.subs || []; this.subSeq = save.subSeq || 0;
    for (const [id, st] of Object.entries(save.lines || {})) { const r = this.routes.get(+id); if (r) Object.assign(r, st); }
  }
}
