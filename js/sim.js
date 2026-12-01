// Körfez Tycoon — sandbox simulation core. No DOM and no map, so it also runs in Node for tests.
// Units: game minutes, metres, ₺. Coordinates are [lon, lat].

// capacities are real ones, standing passengers included: a 12 m ESHOT bus about 90, an İzmir Citadis tram about 285,
// a four-car İzmir Metro train about 1,000, a city ferry about 400, a lorry about 25 t
export const MODES = {
  BUS:   { color: "#D71920", cap: 90,   speed: 330, veh: 14000,  run: 300,  stop: "road",  trackKm: 0,      prefix: "" },
  TRAM:  { color: "#3DA548", cap: 285,  speed: 430, veh: 70000,  run: 800,  stop: "road",  trackKm: 35000,  prefix: "T" },
  METRO: { color: "#2A52A3", cap: 1000, speed: 750, veh: 200000, run: 2200, stop: "metro", trackKm: 90000,  prefix: "M" },
  FERRY: { color: "#1D3C8F", cap: 400,  speed: 380, veh: 80000,  run: 1000, stop: "pier",  trackKm: 0,      prefix: "V" },
  TRUCK: { color: "#8A5A1F", cap: 25,   speed: 380, veh: 11000,  run: 70,   stop: "truck", trackKm: 0,      prefix: "K", cargo: true },
};
export const STOPS = {
  road:  { cost: 3000,  radius: 450 },
  truck: { cost: 4000,  radius: 600 },     // loading bay: serves industries and markets, never passengers
  metro: { cost: 60000, radius: 800 },
  pier:  { cost: 25000, radius: 600 },
  airport: { cost: 400000, radius: 1000 },
};
// how far people walk to change from one stop to another: further to a ferry pier or metro station than between two bus stops
export const WALK = { road: 350, metro: 600, pier: 900, airport: 900 };
export const onRoad = (kind) => kind === "road" || kind === "truck";
export const AIRPORT = { lon: 27.15695, lat: 38.29239 };   // Adnan Menderes, ADB
// flights leave the map along the real bearing of each city
export const CITIES = [
  { id: "ist", km: 330, deg: 15 }, { id: "ank", km: 520, deg: 75 }, { id: "ayt", km: 300, deg: 125 },
  { id: "tzx", km: 1060, deg: 70 }, { id: "diy", km: 1050, deg: 100 }, { id: "ber", km: 1880, deg: 330 },
];
export const PLANE = { cap: 180, price: 600000, run: 3000, speed: 800, board: 120, visible: 14, slow: 3 };   // slow: flights take longer than real ones so a plane makes a few trips a game day
// what players can switch off in Settings
export const DEFAULT_OPT = { economy: "normal", events: true, hours: true, workers: true, timetable: true, ratings: true, reputation: true, metroWish: true, growth: true, industryChange: true, subsidies: true, terrain: true, upkeep: true };
const INCOME = { easy: 3.5, normal: 2, hard: 1 };
export const CFG = {
  startMoney: 1500000, startTime: 6 * 60,
  trips: 700,                // trip wishes sampled per game minute across the whole city at peak factor 1
  patience: 90, fareBase: 1.0, fareKm: 0.25,   // paid on every ride: a boarding fare, then per km on the vehicle
  group: 8,                  // each sampled travel wish stands for this many people
  served: 0.6,               // share of people living near a stop who pick a destination the network reaches
  roadKm: 28000, roadSnap: 90, walk: 350, dwell: 0.4,
  goodsJobs: 600, staffPerJob: 0.8,    // a fully staffed industry gets this many commuters a day per job
  holdMax: 12,               // longest a vehicle waits at a stop to keep to its timetable (minutes)
             // a stop whose catchment has this many jobs is a market that accepts goods and food
  processRate: 1.2, storeCap: 300,
  maxLoan: 2000000, loanStep: 100000, interestDay: 0.004,   // bank loan: 0.4% interest per game day
  upkeepDay: { road: 300, truck: 300, metro: 4000, pier: 2000, airport: 15000 },          // per stop per game day
  trackUpkeepKm: { METRO: 3000, TRAM: 1200 }, roadUpkeepKm: 500,   // per km per game day
  repBuild: -200,                 // below this a district refuses new stops and roads
  wishPop: 3600,                  // a block this crowded makes its district want a metro
  subMult: 3, subOffer: 2 * 1440, subLast: 3 * 1440, subEvery: 240, subMax: 3,   // subsidies: 3x pay, offers last 2 days, awards 3 days
  metroGrade: 0.07, metroDeep: 220,   // steepest climb between two stations, deepest tunnel under a hill (m)
  roadGrade: 0.14, bridge: 6,         // steepest road, cost of bridge per km relative to road
};
// what each cargo pays: [₺ per unit, ₺ per unit and km]
export const CARGO = {
  produce: [10, 1.5], olives: [11, 1.6], grapes: [12, 1.7], wood: [7, 1.2], stone: [6, 1.0], coal: [6, 1.0], ore: [7, 1.1],
  steel: [14, 2.0], food: [16, 2.2], goods: [16, 2.2],
  cotton: [11, 1.6], milk: [12, 1.8], fish: [13, 1.9], scrap: [6, 1.0],
};
// industry chains, after OpenTTD's: primaries make cargo, secondaries turn what they accept into new cargo
// cat: agri, mine, make, trade. jobs: people who work there; they need your passenger lines to get in
export const INDUSTRY = {
  farm: { cat: "agri", out: ["produce"], rate: 1.0, jobs: 120 }, greenhouse: { cat: "agri", out: ["produce"], rate: 1.3, jobs: 160 },
  olive: { cat: "agri", out: ["olives"], rate: 0.8, jobs: 80 }, vineyard: { cat: "agri", out: ["grapes"], rate: 0.8, jobs: 90 },
  cotton: { cat: "agri", out: ["cotton"], rate: 1.0, jobs: 110 }, dairy: { cat: "agri", out: ["milk"], rate: 1.0, jobs: 100 },
  fishery: { cat: "agri", out: ["fish"], rate: 0.8, jobs: 70 }, forest: { cat: "agri", out: ["wood"], rate: 1.0, jobs: 80 },
  quarry: { cat: "mine", out: ["stone"], rate: 1.2, jobs: 150 }, coalmine: { cat: "mine", out: ["coal"], rate: 1.5, jobs: 300 },
  oremine: { cat: "mine", out: ["ore"], rate: 1.2, jobs: 250 }, scrapyard: { cat: "mine", out: ["scrap"], rate: 1.0, jobs: 120 },
  power: { cat: "make", in: ["coal"], jobs: 250 }, sawmill: { cat: "make", in: ["wood"], out: ["goods"], jobs: 150 },
  steel: { cat: "make", in: ["ore", "scrap"], out: ["steel"], jobs: 800 }, factory: { cat: "make", in: ["produce", "steel"], out: ["goods"], jobs: 900 },
  food: { cat: "make", in: ["produce", "olives", "grapes", "milk", "fish"], out: ["food"], jobs: 500 },
  textile: { cat: "make", in: ["cotton"], out: ["goods"], jobs: 700 }, toys: { cat: "make", in: ["wood", "steel"], out: ["goods"], jobs: 400 },
  cement: { cat: "make", in: ["stone", "coal"], out: ["goods"], jobs: 300 },
  port: { cat: "trade", in: ["goods", "food", "steel"], jobs: 1500 }, logistics: { cat: "trade", in: ["goods", "food"], jobs: 600 },
  hotel: { cat: "trade", in: ["food", "fish"], guests: true, jobs: 500 },
};
// city events at real venues (positions checked against Wikipedia and the city's transit stops); crowd: people expected, hours: how long it runs
export const EVENTS = {
  match:   { crowd: 18000, hours: 2, venues: [["Gürsel Aksel Stadyumu", 27.0760, 38.3968], ["İzmir Atatürk Stadyumu", 27.1781, 38.4350], ["Alsancak Mustafa Denizli Stadyumu", 27.1513, 38.4372]], at: [17, 19, 20] },
  fair:    { crowd: 30000, hours: 10, venues: [["Kültürpark, İzmir Enternasyonal Fuarı", 27.1447, 38.4278], ["Fuar İzmir, Gaziemir", 27.1239, 38.3481]], at: [11] },
  concert: { crowd: 9000, hours: 3, venues: [["Kültürpark Açıkhava Tiyatrosu", 27.1468, 38.4314], ["Gündoğdu Meydanı", 27.1393, 38.4357], ["Karşıyaka Çarşı", 27.1176, 38.4566]], at: [20, 21] },
  storm:   { hours: 8, venues: [["İzmir Körfezi", 27.06, 38.45]], at: [5, 13, 18] },
};
export const BOOK = ["fares", "cargo", "air", "subsidy", "build", "vehicles", "running", "upkeep", "ads", "interest"];
// district reputation bands, after OpenTTD's local authority ratings (-1000 to 1000, start 500)
export const REP_BANDS = [[-400, "atrocious"], [-200, "veryPoor"], [0, "poor"], [200, "mediocre"], [400, "good"], [600, "veryGood"], [800, "excellent"], [1001, "outstanding"]];
export const repBand = (r) => REP_BANDS.find(([max]) => r < max)[1];
export const ADS = { small: { cost: 25000, gain: 120, reach: 0 }, medium: { cost: 70000, gain: 260, reach: 3000 }, large: { cost: 180000, gain: 450, reach: 6000 } };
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
    this.rng = rng; this.bbox = data.bbox; this.dv = data.dv || 1; this.bp0 = data.bp0; this.bj0 = data.bj0;   // dv: map data version
    // ---- street network
    this.gn = data.nodes.map(([lon, lat]) => ({ lon, lat, adj: [] }));
    this.ge = []; this.cells = new Map();
    for (const [a, b, poly, hw] of data.edges) this._addEdge(a, b, decodePolyline(poly), false, hw === 1);   // hw: motorway, no stops
    // ---- people
    this.districts = data.districts.map(([name, lon, lat], id) => ({ id, name, lon, lat, pop: 0, jobs: 0, blocks: [] }));
    this.blocks = data.blocks.map(([lon, lat, pop, jobs, d, name], id) => ({ id, lon, lat, pop, jobs, d, name, stop: -1 }));
    this.industries = data.industries.filter(([type]) => INDUSTRY[type]).map(([type, town, lon, lat, active = 1], id) => ({ id, type, town, lon, lat, stop: -1, pstop: -1, stock: 0, made: 0, taken: 0, lastMade: 0, lastTaken: 0,
      active: !!active, prod: 1, jobs: INDUSTRY[type].jobs || 0, staff: 0.5, workDay: 0 }));
    for (const b of this.blocks) { b.pop0 = b.pop; b.jobs0 = b.jobs; b.ij = 0; }
    for (const ind of this.industries) { // each industry's workplace is the nearest block
      let b = null, bd = Infinity; for (const x of this.blocks) { const d = metres([x.lon, x.lat], [ind.lon, ind.lat]); if (d < bd) { bd = d; b = x; } }
      ind.block = b.id; if (INDUSTRY[ind.type].guests && ind.active) b.pop += 250;   // a hotel's guests
    }
    this._indJobs();
    this.ND = this.districts.length; const ND = this.ND;
    this._zones(); this._pull();
    this._demand();
    for (const d of this.districts) { d.rep = 500; d.adUntil = -1; d.grew = 0; d.why = {}; d.wants = d.blocks.some((b) => b.pop >= CFG.wishPop); }
    this.need = new Map(); this.needK = 1;   // unmet travel wishes between zones, key za * NZ + zb, stored times needK so fading them is one multiply
    this.piers = data.piers.map(([name, lon, lat], id) => ({ id, name, lon, lat, stop: -1 }));
    this.real = data.real;
    // ---- player state
    this.stops = []; this.routes = new Map(); this.routeSeq = 0; this.counters = {};
    this.money = CFG.startMoney; this.t = CFG.startTime;
    this.delivered = 0; this.lost = 0; this.sat = 0.8; this.cargoDelivered = 0; this.covered = 0;
    this.spawnAcc = 0; this.minuteAcc = 0; this.dirty = true; this.version = 0; this.free = false;
    this.log = []; this.events = []; this.dcache = new Map(); this.adjS = [];
    this.elev = null; this.replaying = false;   // elev(lon, lat) in metres, set once terrain has loaded
    this.opt = { ...DEFAULT_OPT }; this.planes = []; this.lounge = 0; this.flyAcc = 0; this.airLast = {};
    this.loan = 0; this.today = zeroBook(); this.hist = []; this.dayNo = Math.floor(this.t / 1440);
    this.subs = []; this.subSeq = 0; this.subAcc = CFG.subEvery - 30;
    this.cityEv = []; this.evSeq = 0; this.evNext = this.t + 600 + this.rng() * 900;
  }

  _indJobs() { for (const b of this.blocks) b.ij = 0; for (const i of this.industries) if (i.active) this.blocks[i.block].ij += i.jobs; }
  /** A processing industry with nothing delivered to it makes nothing. */
  starved(i) { const sp = INDUSTRY[i.type]; return !!(i.active && sp.in && sp.out && !sp.rate && i.stock < 1 && i.made < 1 && i.lastMade < 1); }
  /** For a lorry line whose only sources are starved processors: the first of them, else null. */
  idleFreight(r) {
    if (r.mode !== "TRUCK") return null; const ids = new Set(r.stops.map((x) => x.stop));
    const src = this.industries.filter((i) => i.active && i.stop >= 0 && ids.has(i.stop) && INDUSTRY[i.type].out);
    return src.length && src.every((i) => this.starved(i)) ? src[0] : null;
  }
  workF(ind) { return this.opt.workers ? 0.5 + 0.7 * Math.min(1, ind.staff) : 1; }   // output: half with nobody coming in, 1.2x fully staffed
  /** Travel wishes are counted between zones of equal size (about 1.5 km), not districts, which range from 5 blocks in the centre to 70 outside it. */
  _zones() {
    const cell = 1500, KXm = Math.cos(38.4 * Math.PI / 180) * 111320, KYm = 110540, key = new Map();
    this.zones = [];
    for (const b of this.blocks) {
      const k = Math.floor(b.lon * KXm / cell) + ":" + Math.floor(b.lat * KYm / cell);
      let z = key.get(k); if (z == null) { z = this.zones.length; key.set(k, z); this.zones.push({ id: z, blocks: [], lon: 0, lat: 0, name: "" }); }
      b.z = z; this.zones[z].blocks.push(b);
    }
    for (const z of this.zones) { // centred on where people are, named after its busiest block
      let wt = 0, lon = 0, lat = 0, top = null;
      for (const b of z.blocks) { const v = b.pop + b.jobs + 1; wt += v; lon += b.lon * v; lat += b.lat * v; if (!top || v > top.pop + top.jobs + 1) top = b; }
      z.lon = lon / wt; z.lat = lat / wt; z.name = top.name; z.d = top.d;
    }
    this.NZ = this.zones.length;
  }
  /** Each game the city leans differently: some areas draw more people (a new campus, a mall, a hospital), some fewer. */
  _pull(saved) {
    if (saved && saved.length === this.NZ) { this.zones.forEach((z, i) => { z.pull = saved[i]; }); return; }
    if (saved && saved.length < this.NZ) { this._pull(); saved.forEach((v, i) => { this.zones[i].pull = v; }); return; }   // newer map data added areas: keep the old ones as they were
    const gauss = () => { let u = 0; for (let k = 0; k < 6; k++) u += this.rng(); return (u - 3) / Math.sqrt(0.5); };
    for (const z of this.zones) z.pull = Math.exp(0.4 * gauss());
    const busy = this.zones.filter((z) => z.blocks.reduce((a, b) => a + b.jobs + b.pop, 0) > 4000);
    for (let k = 0; k < 4 && busy.length; k++) busy.splice(Math.floor(this.rng() * busy.length), 1)[0].pull *= 2;   // a few hot spots
    for (const z of this.zones) z.pull = Math.round(z.pull * 100) / 100;
  }
  _pruneWishes() { // forget faded wishes; on a huge map keep only the strongest
    const K = this.needK, cut = 1.5 * K;
    for (const [k, v] of this.need) if (v < cut) this.need.delete(k);
    if (this.need.size > 20000) { const keep = [...this.need].sort((a, b) => b[1] - a[1]).slice(0, 15000); this.need = new Map(keep); }
  }
  _want(za, zb, n) { // short hops are mostly walked, so they count for less as wishes for a line
    const A = this.zones[za], B = this.zones[zb], f = Math.max(0, Math.min(1, (metres([A.lon, A.lat], [B.lon, B.lat]) - 1000) / 5000)); if (!f) return;
    const k = za * this.NZ + zb; this.need.set(k, (this.need.get(k) || 0) + n * f * this.needK); }
  /** Cumulative weights for picking homes and workplaces; rerun whenever districts grow. */
  _demand() {
    const ND = this.ND; let cp = 0, cj = 0; this.cumPop = new Float64Array(this.blocks.length); this.cumJobs = new Float64Array(this.blocks.length); this.totalPop = 0;
    for (const d of this.districts) { d.pop = 0; d.jobs = 0; d.blocks = []; }
    this.blocks.forEach((b, i) => { const d = this.districts[b.d], J = (b.jobs + b.ij) * this.zones[b.z].pull; d.pop += b.pop; d.jobs += J; d.blocks.push(b); this.cumPop[i] = cp += b.pop; this.cumJobs[i] = cj += J; this.totalPop += b.pop; });
    for (const d of this.districts) {
      let p = 0, j = 0; d.cumPop = d.blocks.map((b) => (p += b.pop)); d.cumJobs = d.blocks.map((b) => (j += (b.jobs + b.ij) * this.zones[b.z].pull));
      d.toJobs = new Float64Array(ND); d.toHomes = new Float64Array(ND); let a = 0, h = 0;
      this.districts.forEach((o, k) => { const f = Math.exp(-metres([d.lon, d.lat], [o.lon, o.lat]) / 7000); d.toJobs[k] = a += o.jobs * f; d.toHomes[k] = h += o.pop * f; });
    }
  }
  get incMult() { return INCOME[this.opt.economy] || 2; }
  districtAt(lon, lat) { let best = null, bd = Infinity; for (const b of this.blocks) { const d = metres([b.lon, b.lat], [lon, lat]); if (d < bd) { bd = d; best = b; } } return this.districts[best.d]; }
  _rep(d, delta, why) { if (!d || !this.opt.reputation || this.replaying) return; d.rep = Math.max(-1000, Math.min(1000, d.rep + delta)); if (why) d.why[why] = (d.why[why] || 0) + delta; }
  /** Does a stop here have what this district wants (a metro station when it is crowded)? */
  metroOK(d) { return this.stops.some((s) => !s.dead && s.kind === "metro" && s.routes.size && (s.d === d.id || metres([s.lon, s.lat], [d.lon, d.lat]) < 900)); }
  _appeal(stop) { // 0..1: how readily people use this stop
    let a = 1; const d = this.districts[stop.d];
    if (this.opt.ratings) a *= 0.35 + 0.65 * stop.rating;
    if (this.opt.reputation && d) a *= 0.8 + 0.2 * (d.rep + 1000) / 2000;
    if (this.opt.metroWish && d?.wants && stop.kind === "road" && !this.metroOK(d)) a *= 0.75;
    return a;
  }

  // ================================================================ street graph
  _addEdge(a, b, pts, built, hw = false) {
    const e = { id: this.ge.length, a, b, pts, len: pathLen(pts), built, hw, dead: false };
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
  nearestRoad(lon, lat, maxM, forStop = false) {   // forStop: leave out motorways, where nothing can stop
    const px = lon * KX, py = lat * KY, r = Math.ceil(maxM / 250), cx = Math.floor(px / 250), cy = Math.floor(py / 250);
    let best = null; const done = new Set();
    for (let dx = -r; dx <= r; dx++) for (let dy = -r; dy <= r; dy++) {
      const c = this.cells.get((cx + dx) + "," + (cy + dy)); if (!c) continue;
      for (const id of c) {
        if (done.has(id)) continue; done.add(id);
        const e = this.ge[id]; if (e.dead || forStop && e.hw) continue;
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
    this._addEdge(e.a, id, [...e.pts.slice(0, nr.i), p], e.built, e.hw);
    this._addEdge(id, e.b, [p, ...e.pts.slice(nr.i)], e.built, e.hw);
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
  _book(cat, amt, route) { this.money += amt; this.today[cat] += amt;
    if (route) { const h = this._hr(route); if (amt > 0) { route.today.inc += amt; h.inc[h.at % 24] += amt; } else { route.today.cost -= amt; h.cost[h.at % 24] -= amt; } } }
  /** A line's hourly books for the last 24 hours, rolled forward to the current hour. */
  _hr(r) {
    const now = Math.floor(this.t / 60); let h = r.hr;
    if (!h) { const y = r.hist?.[r.hist.length - 1];   // an older save: spread yesterday over the last 24 hours
      h = r.hr = { at: now, inc: new Array(24).fill(y ? y.inc / 24 : 0), cost: new Array(24).fill(y ? y.cost / 24 : 0), born: y ? now - 24 : now }; }
    for (let k = h.at + 1; k <= Math.min(now, h.at + 24); k++) { h.inc[k % 24] = 0; h.cost[k % 24] = 0; }
    h.at = Math.max(h.at, now); return h;
  }
  /** Rush hours slow buses and lorries; trams, metro and ferries have their own way. */
  spd(r, t = this.t) {
    if (r.mode !== "BUS" && r.mode !== "TRUCK" || !this.opt.hours) return r.m.speed;
    const h = (t % 1440) / 60; return h >= 7.5 && h < 9.5 || h >= 17 && h < 19.5 ? r.m.speed * 0.72 : r.m.speed;
  }
  rush(t = this.t) { const h = (t % 1440) / 60; return !!this.opt.hours && (h >= 7.5 && h < 9.5 || h >= 17 && h < 19.5); }
  borrow() { const a = Math.min(CFG.loanStep, CFG.maxLoan - this.loan); if (a <= 0) return false; this.loan += a; this.money += a; return true; }
  repay() { const a = Math.min(CFG.loanStep, this.loan); if (a <= 0 || this.money < a) return false; this.loan -= a; this.money -= a; return true; }
  /** Elevation from the terrain tiles, corrected on the shore: the tiles put reclaimed flat land such as Alsancak's port
   * at sea level or a little below, so a point at -2..0.5 m counts as land when streets or people are right there. */
  setTerrain(fn) {
    this.elevRaw = fn; if (!fn) { this.elev = null; return; }
    if (!this.landMask) this._buildLandMask();
    this.elev = (lon, lat) => { const e = fn(lon, lat); return e < SEA && e > -2 && this._landAt(lon, lat) ? SEA + 0.5 : e; };
  }
  _buildLandMask() {
    const b = this.bbox, cell = 60, nx = Math.ceil((b[2] - b[0]) * KX / cell) + 1, ny = Math.ceil((b[3] - b[1]) * KY / cell) + 1, m = new Uint8Array(nx * ny);
    const mark = (lon, lat, r) => { const cx = Math.floor((lon - b[0]) * KX / cell), cy = Math.floor((lat - b[1]) * KY / cell);
      for (let dy = -r; dy <= r; dy++) for (let dx = -r; dx <= r; dx++) { const x = cx + dx, y = cy + dy; if (x >= 0 && y >= 0 && x < nx && y < ny) m[y * nx + x] = 1; } };
    for (const e of this.ge) for (let i = 1; i < e.pts.length; i++) { // within about 150 m of a street
      const a = e.pts[i - 1], c = e.pts[i], n = Math.max(1, Math.ceil(metres(a, c) / 40));
      for (let k = 0; k <= n; k++) mark(a[0] + (c[0] - a[0]) * k / n, a[1] + (c[1] - a[1]) * k / n, 2); }
    for (const bl of this.blocks) if (bl.pop0 + bl.jobs0 > 300) mark(bl.lon, bl.lat, 4);   // and around busy neighbourhoods
    this.landMask = { m, nx, ny, cell };
  }
  _landAt(lon, lat) { const L = this.landMask, b = this.bbox, x = Math.floor((lon - b[0]) * KX / L.cell), y = Math.floor((lat - b[1]) * KY / L.cell);
    return x >= 0 && y >= 0 && x < L.nx && y < L.ny && L.m[y * L.nx + x] === 1; }
  get terrainOn() { return !!this.elev && !this.replaying && this.opt.terrain; }
  /** Height profile of a straight line, for tunnels, ferries and new roads. */
  profile(a, b, step = 50) {
    const len = metres(a, b), n = Math.max(2, Math.ceil(len / step)), out = [];
    for (let i = 0; i <= n; i++) { const f = i / n; out.push({ f, d: f * len, e: this.elev(a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f) }); }
    return { len, pts: out };
  }
  // straight underground or ferry leg: how much is under the sea, crosses land, or sits under high ground
  _leg(a, b) {
    const { len, pts } = this.profile(a, b), ea = pts[0].e, eb = pts[pts.length - 1].e, seg = len / (pts.length - 1);
    const ta = Math.max(0, isFinite(ea) ? ea : 0), tb = Math.max(0, isFinite(eb) ? eb : 0), g = CFG.metroGrade;   // a station is never below sea level
    let sea = 0, land = 0, deep = 0, mult = 0;
    // brushing past the shore isn't going under the sea: only stretches of water longer than about 160 m count
    const wet = pts.map((p) => isFinite(p.e) && p.e < SEA);
    for (let i = 0; i < wet.length;) { if (!wet[i]) { i++; continue; } let j = i; while (j < wet.length && wet[j]) j++; if ((j - i) * seg < 160) wet.fill(false, i, j); i = j; }
    for (const [k, p] of pts.entries()) {
      if (!isFinite(p.e)) { mult += 1; continue; }
      const under = wet[k];
      if (under) sea += seg; else if (p.e > 3 && p.d > 150 && len - p.d > 150) land += seg;
      // rock above the tunnel, which may climb or dip at the metro's grade from either end, as real tunnels do under a hill
      const h = p.e - Math.min(ta + g * p.d, tb + g * (len - p.d), Math.max(p.e, ta + (tb - ta) * p.f)); if (h > deep) deep = h;
      mult += 1 + (under ? 2 : 0) + Math.max(0, h - 40) / 80;
    }
    return { len, sea, land, deep, mult: mult / pts.length, grade: isFinite(ea) && isFinite(eb) ? Math.abs(eb - ea) / len : 0 };
  }
  inBox(lon, lat) { const b = this.bbox; return lon >= b[0] && lon <= b[2] && lat >= b[1] && lat <= b[3]; }
  get liveStops() { return this.stops.filter((s) => !s.dead); }

  /** Where a stop of this kind would go if the player taps here: { lon, lat, ... } or { err }. */
  stopSite(kind, lon, lat, opt = {}) {
    if (!this.inBox(lon, lat)) return { err: "outside" };
    if (kind === "metro" && this.terrainOn && !opt.land && (opt.water || this.elev(lon, lat) < SEA)) return { err: "sea" };   // the map's own water shapes win when the player taps
    let site = { lon, lat };
    if (onRoad(kind)) { const nr = this.nearestRoad(lon, lat, CFG.roadSnap, !this.replaying);   // a saved stop on a motorway still loads
      if (!nr) return { err: this.nearestRoad(lon, lat, CFG.roadSnap) ? "highway" : "noRoad" }; site = { lon: nr.lon, lat: nr.lat, nr }; }
    else if (kind === "airport") {
      if (metres([lon, lat], [AIRPORT.lon, AIRPORT.lat]) > 2500) return { err: "noAirport" };
      if (this.stops.some((s) => !s.dead && s.kind === "airport")) return { err: "tooClose" };
      site = { lon: AIRPORT.lon, lat: AIRPORT.lat };
    }
    else if (kind === "pier") {
      let best = null, bd = 700; for (const p of this.piers) { const d = metres([lon, lat], [p.lon, p.lat]); if (d < bd) { bd = d; best = p; } }
      if (!best) return { err: "noPier" }; if (best.stop >= 0) return { err: "tooClose" };
      site = { lon: best.lon, lat: best.lat, pier: best };
    }
    for (const s of this.stops) if (!s.dead && s.kind === kind && metres([s.lon, s.lat], [site.lon, site.lat]) < 80) return { err: "tooClose" };
    if (this.opt.reputation && !this.replaying) { const d = this.districtAt(site.lon, site.lat); if (d.rep < CFG.repBuild) return { err: "repLow", d }; }
    return site;
  }
  placeStop(kind, lon, lat, opt) {
    const site = this.stopSite(kind, lon, lat, opt); if (site.err) return site;
    if (!this._pay(STOPS[kind].cost)) return { err: "money" };
    let near = null, bd = Infinity;
    for (const b of this.blocks) { const d = metres([b.lon, b.lat], [site.lon, site.lat]); if (d < bd) { bd = d; near = b; } }
    let name = site.pier ? site.pier.name : kind === "airport" ? "Adnan Menderes" : near.name, k = 1; const base = name;
    while (this.stops.some((s) => !s.dead && s.kind === kind && s.name === name)) name = `${base} ${++k}`;
    const stop = { id: this.stops.length, kind, lon: site.lon, lat: site.lat, name, node: onRoad(kind) ? this._splitAt(site.nr) : -1,
      wait: [], waitN: 0, pop: 0, jobs: 0, cargo: {}, accepts: new Set(), walk: [], routes: new Set(), dead: false, ind: [], d: near.d, z: near.z, rating: 0.6, lastVisit: -1e9 };
    if (stop.node >= 0) { stop.lon = this.gn[stop.node].lon; stop.lat = this.gn[stop.node].lat; }
    if (site.pier) site.pier.stop = stop.id;
    this.stops.push(stop); this.log.push(["stop", kind, lon, lat]); this._catchments(); this.dirty = true; this._rep(this.districts[stop.d], 10, "build");
    return { stop };
  }
  removeStop(id) {
    const s = this.stops[id]; if (!s || s.dead || s.routes.size) return false;
    s.dead = true; this.lost += s.waitN; s.wait = []; s.waitN = 0; for (const p of this.piers) if (p.stop === id) p.stop = -1;
    this._rep(this.districts[s.d], -60, "removed"); if (s.kind === "airport") this.planes = [];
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
    const dm = this.districtAt((a[0] + b[0]) / 2, (a[1] + b[1]) / 2);
    if (this.opt.reputation && !this.replaying && dm.rep < CFG.repBuild) return { err: "repLow", d: dm };
    if (!this._pay(plan.cost)) return { err: "money" };
    const end = (p) => { const nr = this.nearestRoad(p[0], p[1], 70); if (nr) return this._splitAt(nr);
      this.gn.push({ lon: p[0], lat: p[1], adj: [] }); return this.gn.length - 1; };
    const na = end(a), nb = end(b);
    if (na === nb) { if (!this.free) this._book("build", plan.cost); return { err: "tooShort" }; }
    const e = this._addEdge(na, nb, [[this.gn[na].lon, this.gn[na].lat], [this.gn[nb].lon, this.gn[nb].lat]], true);
    this.log.push(["road", a[0], a[1], b[0], b[1]]); this.version++; this._rep(dm, -Math.min(250, 40 + plan.len / 40), "roads");
    return { edge: e };
  }
  /** Geometry and price of a route through these stops, or { err }. */
  /**
   * Geometry and price of a line. `items` are stop ids and, for metro and ferry lines, bend points [lon, lat] the player tapped.
   * Metro tunnels look for a cheaper way round the sea or a hill; ferries look for a way round land.
   * `shape` is the same list with any detour written out as bend points, so a saved game rebuilds exactly the same line.
   */
  routePlan(mode, items, open = false) {
    const m = MODES[mode]; if (!m) return { err: "mode" };
    const pts = items.map((it) => (typeof it === "number" ? this.stops[it] : { lon: it[0], lat: it[1], wp: true }));
    const ids = items.filter((it) => typeof it === "number");
    const fits = (p) => p.kind === m.stop || (this.replaying && mode === "TRUCK" && p.kind === "road");   // very old saves ran lorries from bus stops
    if (pts.some((p) => !p || (!p.wp && (p.dead || !fits(p))))) return { err: "kind" };
    if (onRoad(m.stop) && pts.some((p) => p.wp)) return { err: "kind" };
    const ring = ids.length >= 4 && ids[0] === ids[ids.length - 1] && new Set(ids).size === ids.length - 1;   // back to where it started: a ring
    if (!ring && new Set(ids).size !== ids.length) return { err: "repeat" };
    if (pts[0].wp || (!open && pts[pts.length - 1].wp)) return { err: "endsAtStop" };
    const coords = [[pts[0].lon, pts[0].lat]], at = [0], shape = [items[0]]; let len = 0;
    for (let i = 1; i < pts.length; i++) {
      const a = [pts[i - 1].lon, pts[i - 1].lat], b = [pts[i].lon, pts[i].lat];
      const leg = onRoad(m.stop) ? this.findPath(pts[i - 1].node, pts[i].node) : this._legPath(mode, a, b);
      if (!leg) return { err: "noPath", at: i };
      for (let k = 1; k < leg.length; k++) {
        len += metres(leg[k - 1], leg[k]); coords.push(leg[k]);
        if (!onRoad(m.stop) && k < leg.length - 1) shape.push([+leg[k][0].toFixed(5), +leg[k][1].toFixed(5)]);
      }
      shape.push(items[i]); if (!pts[i].wp) at.push(len);
    }
    let track = Math.round(len / 1000 * m.trackKm / 100) * 100, terr = null;
    if (this.terrainOn && (mode === "METRO" || mode === "FERRY")) {
      terr = { sea: 0, deep: 0 }; let w = 0;
      for (let j = 1; j < coords.length; j++) {
        const r = this._leg(coords[j - 1], coords[j]);
        if (mode === "FERRY" && r.land > 200) return { err: "land", at: j };
        if (mode === "METRO" && r.deep > CFG.metroDeep) return { err: "mountain", at: j };
        terr.sea += r.sea; terr.deep = Math.max(terr.deep, r.deep); w += r.mult * r.len;
      }
      if (mode === "METRO") for (let i = 1; i < at.length; i++) { // the climb between two stations, measured along the tunnel
        const sa = this.stops[ids[i - 1]], sb = this.stops[ids[i]], ea = this.elev(sa.lon, sa.lat), eb = this.elev(sb.lon, sb.lat);
        if (isFinite(ea) && isFinite(eb) && Math.abs(eb - ea) / Math.max(1, at[i] - at[i - 1]) > CFG.metroGrade) return { err: "steep", at: i };
      }
      track = Math.round(len / 1000 * m.trackKm * (w / Math.max(1, len)) / 100) * 100;
    }
    return { coords, at, len, track, cost: track + m.veh, terr, shape, ids, ring, bends: items.length - ids.length };
  }
  // one leg of a metro or ferry line: straight, unless a detour is cheaper (metro) or needed (ferry)
  _legPath(mode, a, b) {
    if (!this.terrainOn || metres(a, b) < 200) return [a, b];
    const st = this._leg(a, b);
    if (mode === "METRO" && st.sea < 1 && st.deep <= 40) return [a, b];
    if (mode === "FERRY" && st.land <= 200) return [a, b];
    const ea = this.elev(a[0], a[1]), eb = this.elev(b[0], b[1]), top = Math.max(isFinite(ea) ? ea : 0, isFinite(eb) ? eb : 0);
    const cost = mode === "METRO"
      ? (lon, lat) => { const e = this.elev(lon, lat); if (!isFinite(e)) return 1; return e < SEA ? 3 : 1 + Math.max(0, e - top - 40) / 80 + (e - top > CFG.metroDeep ? 50 : 0); }
      : (lon, lat, nearEnd) => { const e = this.elev(lon, lat); return !isFinite(e) || e < SEA + 1 || nearEnd ? 1 : Infinity; };
    const path = this._gridPath(a, b, cost, 0.5) || this._gridPath(a, b, cost, 1.5); if (!path) return [a, b];
    if (mode === "FERRY") return path;
    let pc = 0; for (let k = 1; k < path.length; k++) { const r = this._leg(path[k - 1], path[k]); pc += r.mult * r.len; }
    const sc = st.deep > CFG.metroDeep ? Infinity : st.mult * st.len;
    return pc < sc * 0.97 ? path : [a, b];
  }
  // cheapest way across a coarse grid (about 150 m cells) between two points, simplified to a few bends
  _gridPath(a, b, cellCost, spread = 0.5) {
    const L = metres(a, b), pad = Math.max(1500, spread * L);
    const x0 = Math.min(a[0], b[0]) - pad / KX, x1 = Math.max(a[0], b[0]) + pad / KX, y0 = Math.min(a[1], b[1]) - pad / KY, y1 = Math.max(a[1], b[1]) + pad / KY;
    let step = 150; const area = (x1 - x0) * KX * (y1 - y0) * KY; if (area / (step * step) > 40000) step = Math.sqrt(area / 40000);
    const nx = Math.ceil((x1 - x0) * KX / step) + 1, ny = Math.ceil((y1 - y0) * KY / step) + 1, N = nx * ny;
    const lonOf = (i) => x0 + (i % nx) * step / KX, latOf = (i) => y0 + Math.floor(i / nx) * step / KY;
    const cellOf = (p) => Math.round((p[1] - y0) * KY / step) * nx + Math.round((p[0] - x0) * KX / step);
    const s0 = cellOf(a), s1 = cellOf(b), cc = new Float32Array(N);
    for (let i = 0; i < N; i++) { const p = [lonOf(i), latOf(i)]; cc[i] = cellCost(p[0], p[1], metres(p, a) < 300 || metres(p, b) < 300); }
    const g = new Float64Array(N).fill(Infinity), via = new Int32Array(N).fill(-1), done = new Uint8Array(N), heap = [[0, s0]]; g[s0] = 0;
    const hx = (i) => Math.hypot((i % nx) - (s1 % nx), Math.floor(i / nx) - Math.floor(s1 / nx)) * step;
    const push = (it) => { let i = heap.push(it) - 1; while (i > 0) { const q = (i - 1) >> 1; if (heap[q][0] <= heap[i][0]) break; [heap[q], heap[i]] = [heap[i], heap[q]]; i = q; } };
    const pop = () => { const top = heap[0], last = heap.pop(); if (heap.length) { heap[0] = last; let i = 0;
      for (;;) { const l = 2 * i + 1, r = l + 1; let m = i; if (l < heap.length && heap[l][0] < heap[m][0]) m = l; if (r < heap.length && heap[r][0] < heap[m][0]) m = r; if (m === i) break; [heap[m], heap[i]] = [heap[i], heap[m]]; i = m; } } return top; };
    while (heap.length) {
      const u = pop()[1]; if (done[u]) continue; done[u] = 1; if (u === s1) break;
      const ux = u % nx, uy = Math.floor(u / nx);
      for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
        if (!dx && !dy) continue; const vx = ux + dx, vy = uy + dy; if (vx < 0 || vy < 0 || vx >= nx || vy >= ny) continue;
        const v = vy * nx + vx, c = (cc[u] + cc[v]) / 2; if (!isFinite(c)) continue;
        const nd = g[u] + Math.hypot(dx, dy) * step * c; if (nd < g[v]) { g[v] = nd; via[v] = u; push([nd + hx(v), v]); }
      }
    }
    if (!isFinite(g[s1])) return null;
    const raw = []; for (let u = s1; u >= 0; u = via[u]) raw.push([lonOf(u), latOf(u)]); raw.reverse(); raw[0] = a; raw[raw.length - 1] = b;
    // simplify: drop bends that stay within a cell of the straight line between their neighbours
    const keep = new Uint8Array(raw.length); keep[0] = keep[raw.length - 1] = 1; const stack = [[0, raw.length - 1]];
    while (stack.length) {
      const [i, j] = stack.pop(); let worst = -1, wd = step * 0.7;
      for (let k = i + 1; k < j; k++) {
        const P = raw[k], A = raw[i], B = raw[j], ax = (B[0] - A[0]) * KX, ay = (B[1] - A[1]) * KY, px = (P[0] - A[0]) * KX, py = (P[1] - A[1]) * KY;
        const l2 = ax * ax + ay * ay, f = l2 ? Math.max(0, Math.min(1, (px * ax + py * ay) / l2)) : 0, d = Math.hypot(px - f * ax, py - f * ay);
        if (d > wd) { wd = d; worst = k; }
      }
      if (worst > 0) { keep[worst] = 1; stack.push([i, worst], [worst, j]); }
    }
    return raw.filter((_, k) => keep[k]);
  }
  createRoute(mode, items) {
    if (items.filter((it) => typeof it === "number").length < 2) return { err: "few" };
    const plan = this.routePlan(mode, items); if (plan.err) return plan;
    if (!this.free && this.money < plan.cost) return { err: "money" };
    this._pay(plan.track, "build"); this._pay(MODES[mode].veh, "vehicles");
    const m = MODES[mode], n = (this.counters[mode] = (this.counters[mode] || 0) + 1);
    const route = { id: ++this.routeSeq, mode, m, name: m.prefix + n, vehicles: [], boardings: 0, loadEma: 0, income: 0, memo: new Map(), pen: 5, takes: {}, today: { inc: 0, cost: 0 }, hist: [] };
    this._applyShape(route, plan);
    this.routes.set(route.id, route);
    this._spawnVehicle(route); this.log.push(["route", mode, plan.shape]); this.dirty = true;
    return { route };
  }
  _applyShape(r, plan) {
    const cum = new Float64Array(plan.coords.length);
    for (let i = 1; i < cum.length; i++) cum[i] = cum[i - 1] + metres(plan.coords[i - 1], plan.coords[i]);
    for (const x of r.stops || []) this.stops[x.stop].routes.delete(r.id);
    Object.assign(r, { coords: plan.coords, cum, len: plan.len, shape: plan.shape, track: plan.track, ring: !!plan.ring, stops: plan.ids.map((id, i) => ({ stop: id, s: plan.at[i] })) });
    if (r.ring) for (const v of r.vehicles || []) { v.dir = 1; v.pos = Math.min(v.pos, r.len - 1); }
    for (const id of plan.ids) this.stops[id].routes.add(r.id);
  }
  /** Reshaping a line: you pay for new track beyond what the old track was worth; vehicles and their stats stay. */
  reshapePlan(id, items, open = false) {
    const r = this.routes.get(id); if (!r) return { err: "mode" };
    const plan = this.routePlan(r.mode, items, open); if (plan.err) return plan;
    return { ...plan, cost: Math.max(0, plan.track - Math.round((r.track || 0) * 0.75 / 100) * 100) };
  }
  reshapeRoute(id, items) {
    const r = this.routes.get(id); if (!r) return { err: "mode" };
    if (items.filter((it) => typeof it === "number").length < 2) return { err: "few" };
    const plan = this.reshapePlan(id, items); if (plan.err) return plan;
    if (!this._pay(plan.cost, "build")) return { err: "money" };
    for (const v of r.vehicles) this._unload(r, v);
    this._applyShape(r, plan);
    for (const v of r.vehicles) { v.pos = Math.max(0, Math.min(r.len, v.pos)); }
    this.log.push(["reshape", id, plan.shape]); this.dirty = true; return { route: r };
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
    this.log.push(["rmroute", id]); this.dirty = true; this._rep(this.districts[this.stops[r.stops[0].stop].d], -40, "removed"); return true;
  }
  _unload(r, v) {
    let best = r.stops[0]; for (const s of r.stops) if (Math.abs(s.s - v.pos) < Math.abs(best.s - v.pos)) best = s;
    const stop = this.stops[best.stop];
    for (const g of v.load) { stop.wait.push({ dest: g.dest, org: g.org, t0: this.t }); stop.waitN++; }
    v.load = []; v.n = 0;
  }
  _spawnVehicle(r) {
    const v = { pos: 0, dir: 1, load: [], n: 0, dwell: 0, c: {}, from: {}, parked: r.svcOn === false };
    const C = r.ring ? r.len : 2 * r.len;
    if (r.vehicles.length) { // drop it into the widest gap of the loop
      const ph = r.vehicles.map((u) => (u.dir > 0 ? u.pos : C - u.pos)).sort((x, y) => x - y);
      let gap = ph[0] + C - ph[ph.length - 1], at = (ph[ph.length - 1] + gap / 2) % C;
      for (let i = 1; i < ph.length; i++) if (ph[i] - ph[i - 1] > gap) { gap = ph[i] - ph[i - 1]; at = ph[i - 1] + gap / 2; }
      // halfway round the widest gap; exactly halfway on a fresh line is the far end, heading back (it used to wrap to the start,
      // so every new vehicle landed on top of the first one and only the timetable slowly spread them out)
      if (r.ring) v.pos = at % r.len; else if (at < r.len) v.pos = at; else { v.pos = Math.max(0, C - at); v.dir = -1; }
      if (v.parked) { v.pos = 0; v.dir = 1; }
    }
    r.vehicles.push(v);
  }

  // ================================================================ who lives and works near which stop
  _catchments() {
    const live = this.liveStops, pax = live.filter((s) => s.kind !== "truck"), trucks = live.filter((s) => s.kind === "truck");
    for (const s of live) { s.pop = 0; s.jobs = 0; s.walk = []; s.ind = []; s.wk = []; }
    let cov = 0;
    for (const b of this.blocks) {
      let best = -1, bd = Infinity;
      for (const s of pax) { const d = metres([b.lon, b.lat], [s.lon, s.lat]); if (d < STOPS[s.kind].radius && d < bd) { bd = d; best = s.id; } }
      b.stop = best; if (best >= 0) { this.stops[best].pop += b.pop; this.stops[best].jobs += b.jobs + b.ij; cov += b.pop; }
      for (const s of trucks) if (metres([b.lon, b.lat], [s.lon, s.lat]) < STOPS.truck.radius) s.jobs += b.jobs + b.ij;   // shops and offices a loading bay can deliver to
    }
    for (const ind of this.industries) { // a stop close to a workplace serves it, even if the block's middle is out of reach
      const b = this.blocks[ind.block]; if (!ind.active || b.stop >= 0) continue;
      let best = -1, bd = 600; for (const s of pax) { const d = metres([ind.lon, ind.lat], [s.lon, s.lat]); if (d < bd) { bd = d; best = s.id; } }
      if (best >= 0) { b.stop = best; this.stops[best].pop += b.pop; this.stops[best].jobs += b.jobs + b.ij; cov += b.pop; }
    }
    this.covered = cov / this.totalPop;
    this.reach = this.blocks.filter((b) => b.stop >= 0); let cj = 0, cp = 0;
    this.reachJobs = this.reach.map((b) => (cj += b.jobs + b.ij)); this.reachPop = this.reach.map((b) => (cp += b.pop));
    for (const ind of this.industries) {
      ind.stop = -1; ind.pstop = -1; if (!ind.active) continue;
      let best = -1, bd = STOPS.truck.radius;
      for (const s of trucks) { const d = metres([ind.lon, ind.lat], [s.lon, s.lat]); if (d < bd) { bd = d; best = s.id; } }
      ind.stop = best; if (best >= 0) this.stops[best].ind.push(ind);
      ind.pstop = this.blocks[ind.block].stop; if (ind.pstop >= 0) this.stops[ind.pstop].wk.push(ind);
    }
    for (const s of live) { // a loading bay accepts what its industries take in; busy job areas are markets for goods and food
      s.accepts = new Set(s.ind.flatMap((i) => INDUSTRY[i.type].in || []));
      if (s.kind === "truck" && s.jobs >= CFG.goodsJobs) { s.accepts.add("goods"); s.accepts.add("food"); }
      for (const c of s.ind.flatMap((i) => INDUSTRY[i.type].out || [])) s.accepts.delete(c);
    }
    for (let i = 0; i < pax.length; i++) for (let j = i + 1; j < pax.length; j++) {
      const live = pax; const d = metres([live[i].lon, live[i].lat], [live[j].lon, live[j].lat]);
      if (d <= Math.max(WALK[live[i].kind] ?? CFG.walk, WALK[live[j].kind] ?? CFG.walk)) { const c = 3 + d / 75; live[i].walk.push({ to: live[j].id, cost: c }); live[j].walk.push({ to: live[i].id, cost: c }); }
    }
  }

  // ================================================================ passenger routing over the player's network
  _reroute() {
    this.dirty = false; this.version++; this.dcache.clear();
    const adj = (this.adjS = this.stops.map(() => []));
    for (const s of this.stops) if (!s.dead) for (const w of s.walk) adj[s.id].push(w.to, w.cost);
    for (const r of this.routes.values()) {
      r.memo.clear(); if (!this.inService(r)) { r.takes = new Set(); continue; }   // a parked line isn't part of anyone's trip
      const st = r.stops, k = st.length, sp = r.m.speed;
      r.pen = Math.max(2, Math.min(25, (2 * r.len / sp) / (2 * r.vehicles.length))) + 1;
      if (r.m.cargo) { r.takes = new Set(st.flatMap((x) => [...this.stops[x.stop].accepts])); continue; }
      if (r.ring) { const n = k - 1; for (let i = 0; i < n; i++) for (let d = 1; d < n; d++) { const j = (i + d) % n;
        adj[st[i].stop].push(st[j].stop, r.pen + ((st[j].s - st[i].s) % r.len + r.len) % r.len / sp + CFG.dwell * (d - 1)); } continue; }
      for (let i = 0; i < k; i++) for (let j = 0; j < k; j++) if (i !== j)
        adj[st[i].stop].push(st[j].stop, r.pen + Math.abs(st[i].s - st[j].s) / sp + CFG.dwell * (Math.abs(i - j) - 1));
    }
  }
  /** Travel minutes from every stop to `dest` (computed on demand, cached until the network changes). */
  distTo(dest) {
    let D = this.dcache.get(dest); if (D) { this.dcache.delete(dest); this.dcache.set(dest, D); return D; }   // most recently used last
    const n = this.stops.length; D = new Float32Array(n).fill(Infinity); D[dest] = 0;
    const adj = this.adjS, hk = [0], hv = [dest];   // binary heap of (minutes, stop)
    while (hk.length) {
      const u = hv[0], du = hk[0], lk = hk.pop(), lv = hv.pop();
      if (hk.length) { let i = 0; for (;;) { const l = 2 * i + 1, r = l + 1; let m = -1, mk = lk;
          if (l < hk.length && hk[l] < mk) { m = l; mk = hk[l]; } if (r < hk.length && hk[r] < mk) { m = r; mk = hk[r]; }
          if (m < 0) break; hk[i] = hk[m]; hv[i] = hv[m]; i = m; } hk[i] = lk; hv[i] = lv; }
      if (du > D[u] + 1e-3) continue;   // D is float32, the heap keys are not
      const e = adj[u]; for (let x = 0; x < e.length; x += 2) { const v = e[x], nd = du + e[x + 1]; if (nd < D[v]) { D[v] = nd;
        let i = hk.length; hk.push(nd); hv.push(v); while (i > 0) { const q = (i - 1) >> 1; if (hk[q] <= nd) break; hk[i] = hk[q]; hv[i] = hv[q]; i = q; } hk[i] = nd; hv[i] = v; } }
    }
    this.dcache.set(dest, D); if (this.dcache.size > 400) this.dcache.delete(this.dcache.keys().next().value);   // keep memory bounded on big networks
    return D;
  }
  _plan(r, i, dir, dest) { // stop index to get off at, or -1 for "don't board"
    const key = (i * 2 + (dir > 0 ? 1 : 0)) * 100000 + dest;
    let res = r.memo.get(key); if (res !== undefined) return res;
    const st = r.stops, D = this.distTo(dest), sp = r.m.speed, now = D[st[i].stop];
    res = -1;
    if (isFinite(now) && r.ring) { // get off at whichever stop ahead on the loop leaves the least to go
      const n = st.length - 1; let best = Infinity;
      for (let k = 1; k < n; k++) { const j = (i + k) % n, rest = D[st[j].stop]; if (!(rest < now - 1e-3)) continue;
        const c = ((st[j].s - st[i].s) % r.len + r.len) % r.len / sp + rest; if (c < best) { best = c; res = j; } }
      if (res >= 0 && r.pen + best > now * 1.2 + 3) res = -1;
    } else if (isFinite(now)) {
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
      const a = this.stops[g.org], fm = this.incMult * (CFG.fareBase + CFG.fareKm * metres([a.lon, a.lat], [stop.lon, stop.lat]) / 1000);
      this.delivered++; this.sat += (1 - this.sat) * 0.0005;
      this._rep(this.districts[a.d], 0.0015); this._rep(this.districts[stop.d], 0.0015);
      if (stop.kind === "airport") this.lounge++;
      for (const ind of stop.wk || []) ind.workDay += ind.jobs / Math.max(ind.jobs, stop.jobs);
      if (g.ev) { const ev = this.cityEv.find((e) => e.id === g.ev); if (ev) ev.came++; }
      const sub = this._subFor("pax", null, a, stop); if (sub) this._book("subsidy", fm * (CFG.subMult - 1), route);
    } else { stop.wait.push({ dest: g.dest, org: g.org, t0: this.t, ev: g.ev }); stop.waitN++; }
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
  /** Day lines run 06:00-01:00, night lines 02:00-06:00; parked vehicles cost no running money. */
  inService(r, t = this.t) {
    if (!this.opt.hours) return true;
    const h = (t % 1440) / 60;
    const svc = r.svc || (r.night ? "night" : "day");
    return svc === "all" ? true : svc === "night" ? h >= 2 && h < 6 : h >= 6 || h < 1;
  }
  _service() { // at a change of shift: park vehicles that go off, drop their riders at the nearest stop, redo the passenger network
    const key = [...this.routes.values()].map((r) => (this.inService(r) ? 1 : 0)).join("");
    if (key === this.svcKey) return; const first = this.svcKey == null; this.svcKey = key;
    for (const r of this.routes.values()) {
      const on = this.inService(r); if (r.svcOn === on) continue; r.svcOn = on;
      if (!on) { for (const v of r.vehicles) { if (v.n) this._unload(r, v); v.parked = false; v.home = true; } continue; }   // head back to the first stop
      const loop = (r.ring ? r.len : 2 * r.len) / r.m.speed, gap = Math.min(15, loop / Math.max(1, r.vehicles.length));
      r.vehicles.forEach((v, k) => { if (v.parked || v.home) { v.parked = v.home = false; v.pos = 0; v.dir = 1; v.dwell = k * gap; } });   // leave the depot one by one
    }
    this.dirty = true;
    if (!first && this.routes.size) { const h = Math.floor((this.t % 1440) / 60); if (h === 1 || h === 6 || h === 2) this.events.push({ type: "shift", h }); }
  }
  setNight(id, v) { this.setService(id, v ? "night" : "day"); }
  setService(id, svc) { const r = this.routes.get(id); if (!r || (r.svc || (r.night ? "night" : "day")) === svc) return;
    r.svc = svc; r.night = svc === "night"; this.log.push(["svc", id, svc]); this.svcKey = null; this._service(); this.dirty = true; }
  _home(r, v, dt) { // off duty: drive empty back to the first stop, then park there
    if (v.parked) return; const d = this.spd(r) * dt;
    if (r.ring) { v.pos += d; if (v.pos >= r.len) { v.pos = 0; v.parked = true; } return; }
    v.dir = -1; v.pos -= d; if (v.pos <= 0) { v.pos = 0; v.dir = 1; v.parked = true; }
  }
  step(dt) { while (dt > 0) { const h = Math.min(dt, 0.5); this._tick(h); dt -= h; } }
  _tick(dt) {
    if (this.dirty) this._reroute();
    this.t += dt;
    const hr = Math.floor((this.t % 1440) / 60);
    this.spawnAcc += CFG.trips * HOUR[hr] * dt;
    while (this.spawnAcc >= 1) { this.spawnAcc--; this._trip(hr); }
    if (this.cityEv.length) this._eventTick(dt);
    const storm = this.cityEv.length && this.storm;
    for (const r of this.routes.values()) { if (storm && r.mode === "FERRY") continue;   // ferries stay in port in a storm
      if (this.inService(r)) { for (const v of r.vehicles) this._move(r, v, dt); } else for (const v of r.vehicles) this._home(r, v, dt); }
    this.minuteAcc += dt;
    if (this.minuteAcc >= 1) {
      const m = this.minuteAcc; this.minuteAcc = 0;
      this._service();
      for (const r of this.routes.values()) if (this.inService(r)) this._book("running", -r.vehicles.length * r.m.run / 60 * m, r);
      let up = 0;
      for (const s of this.stops) if (!s.dead) up += CFG.upkeepDay[s.kind];
      for (const r of this.routes.values()) up += (CFG.trackUpkeepKm[r.mode] || 0) * r.len / 1000;
      if (this.roadKmV !== this.version) { this.roadKmV = this.version; this.roadKm = 0; for (const e of this.ge) if (e.built && !e.dead) this.roadKm += e.len / 1000; }
      up += CFG.roadUpkeepKm * this.roadKm;
      for (const p of this.planes) this._book("running", -PLANE.run / 60 * m);
      if (!this.free && this.opt.upkeep) this._book("upkeep", -up / 1440 * m);
      if (!this.free) this._book("interest", -this.loan * CFG.interestDay / 1440 * m);
      this._ratings(m); this._air(m);
      this.hourAcc = (this.hourAcc || 0) + m; if (this.hourAcc >= 60) { this.hourAcc -= 60; this._hourly(); this._pruneWishes(); }
      for (const s of this.stops) {
        if (s.dead || !s.wait.length || this.t - s.wait[0].t0 <= CFG.patience) continue;
        let k = 0; while (k < s.wait.length && this.t - s.wait[k].t0 > CFG.patience) k++;
        s.wait.splice(0, k); s.waitN -= k; this.lost += k; this.sat *= Math.pow(0.996, k); this._rep(this.districts[s.d], -0.003 * k, "lost");
      }
      for (const ind of this.industries) { // primaries make cargo; secondaries turn delivered cargo into new cargo
        if (ind.stop < 0 || !ind.active) continue; const spec = INDUSTRY[ind.type], st = this.stops[ind.stop], c = st.cargo;
        let q = 0;
        if (spec.rate) { q = spec.rate * ind.prod * this.workF(ind) * m; ind.made += q; if (this.opt.ratings) q *= st.rating; }   // a poorly rated stop gets less of the output
        else if (spec.out && ind.stock > 0) { q = Math.min(ind.stock, CFG.processRate * this.workF(ind) * m); ind.stock -= q; }
        else if (!spec.out) ind.stock = 0;   // power stations, the port and hotels simply use it up
        for (const o of spec.out || []) { const add = Math.min(q / spec.out.length, CFG.storeCap - (c[o] || 0)); if (add > 0) { c[o] = (c[o] || 0) + add; if (!spec.rate) ind.made += add; } }
      }
      if (this.opt.subsidies) this._subsidies(m); else this.subs = [];
      this._eventPlan();
      const dn = Math.floor(this.t / 1440); if (dn !== this.dayNo) this._newDay(dn);
      this.needK /= Math.pow(0.995, m);   // older wishes fade: new ones simply count for more
      if (this.needK > 1e4) { for (const [k, v] of this.need) { const x = v / this.needK; if (x < 0.5) this.need.delete(k); else this.need.set(k, x); } this.needK = 1; }
    }
  }
  _trip(hr) { // one person somewhere in the city wants to travel: can the player's network take them?
    const toWork = this.rng() < (hr >= 5 && hr < 11 ? 0.82 : hr >= 15 && hr < 21 ? 0.18 : 0.5);
    const cum = toWork ? this.cumPop : this.cumJobs;
    const o = this.blocks[pickCum(cum, this.rng() * cum[cum.length - 1])], od = this.districts[o.d];
    const dc = toWork ? od.toJobs : od.toHomes, dd = this.districts[pickCum(dc, this.rng() * dc[dc.length - 1])];
    const bc = toWork ? dd.cumJobs : dd.cumPop; if (!bc.length || !bc[bc.length - 1]) return;
    let d = dd.blocks[pickCum(bc, this.rng() * bc[bc.length - 1])];
    if (o.stop >= 0 && this.reach?.length > 1 && this.rng() < CFG.served) { // people near a stop mostly go where the network can take them
      const rc = toWork ? this.reachJobs : this.reachPop; if (rc[rc.length - 1] > 0) d = this.reach[pickCum(rc, this.rng() * rc[rc.length - 1])]; }
    if (d === o || (o.stop >= 0 && o.stop === d.stop)) return;
    if (o.stop < 0 || d.stop < 0) { this._want(o.z, d.z, CFG.group); return; }
    const T = this.distTo(d.stop)[o.stop];
    if (!isFinite(T)) { this._want(o.z, d.z, CFG.group); return; }
    const car = metres([o.lon, o.lat], [d.lon, d.lat]) / 550 + 6;     // slow service loses some riders to the car
    if (this.rng() > Math.max(0.3, Math.min(1, 3 * car / T)) * this._appeal(this.stops[o.stop])) return;
    for (let k = 0; k < CFG.group; k++) this._settle({ dest: d.stop, org: o.stop, t0: this.t }, this.stops[o.stop], null);
  }
  // ---- station ratings, after OpenTTD: frequent, fast service with little waiting rates high
  _ratings(m) {
    for (const s of this.stops) {
      if (s.dead) continue;
      const served = s.routes.size || (s.kind === "airport" && this.planes.length);
      if (!served) { s.rating += (0 - s.rating) * (1 - Math.pow(0.99, m)); continue; }
      if (s.kind !== "airport" && ![...s.routes].some((id) => this.inService(this.routes.get(id)))) continue;   // closed for the night: nobody expects a bus
      const since = this.t - s.lastVisit, d = this.districts[s.d];
      let r = since < 8 ? 0.42 : since < 20 ? 0.3 : since < 45 ? 0.16 : since < 90 ? 0.08 : 0;
      r += s.waitN < 200 ? 0.16 : s.waitN < 500 ? 0.1 : s.waitN < 1000 ? 0.03 : s.waitN < 2000 ? -0.05 : -0.2;
      r += { METRO: 0.17, TRAM: 0.12, FERRY: 0.1, BUS: 0.06, TRUCK: 0.06, AIR: 0.17 }[s.lastMode] || 0.06;
      r += 0.2; if (d && d.adUntil > this.t) r += 0.15;
      r = Math.max(0, Math.min(1, r));
      s.rating += (r - s.rating) * (1 - Math.pow(0.985, m));
    }
  }
  _hourly() { // reputation drifts with the quality of service; crowded districts without a metro grumble
    if (!this.opt.reputation) return;
    for (const d of this.districts) {
      const st = this.stops.filter((s) => !s.dead && s.d === d.id && s.routes.size);
      if (st.length) this._rep(d, (st.reduce((a, s) => a + s.rating, 0) / st.length - 0.5) * 8, "service");
      if (this.opt.metroWish && d.wants && !this.metroOK(d)) this._rep(d, -4, "wish");
      else if (d.wants) this._rep(d, 3, "wish");
    }
  }
  advertise(did, size) {
    const ad = ADS[size], d0 = this.districts[did]; if (!ad || !d0 || !this._pay(ad.cost, "ads")) return false;
    for (const d of this.districts) {
      const dist = metres([d.lon, d.lat], [d0.lon, d0.lat]); if (d !== d0 && dist > ad.reach) continue;
      const f = d === d0 ? 1 : 0.5; this._rep(d, ad.gain * f, "ads"); d.adUntil = Math.max(d.adUntil, this.t + 1440 * (d === d0 ? 1 : 0.5));
    }
    this.events.push({ type: "ad", d: d0, size }); return true;
  }
  // ---- growth and decline: well-served districts with a good opinion of you grow; industries react to service
  _growth() {
    if (!this.opt.growth) return;
    let changed = false;
    for (const d of this.districts) {
      d.grew = 0; const cov = d.blocks.filter((b) => b.stop >= 0), pop = d.pop || 1;
      const cf = cov.reduce((a, b) => a + b.pop, 0) / pop;
      const st = this.stops.filter((s) => !s.dead && s.d === d.id && s.routes.size), r = st.length ? st.reduce((a, s) => a + s.rating, 0) / st.length : 0;
      let g = 0;
      if (cf > 0.25 && d.rep >= 0) g = 0.045 * cf * (0.4 + r) * (0.6 + d.rep / 1000);
      else if (this.opt.reputation && d.rep < -400) g = -0.015;
      if (!g) continue;
      for (const b of g > 0 ? cov : d.blocks) { const p0 = b.pop; b.pop = Math.max(b.pop0 * 0.5, Math.min(b.pop0 * 3, b.pop * (1 + g))); b.jobs = Math.max(b.jobs0 * 0.5, Math.min(b.jobs0 * 3, b.jobs * (1 + g / 2))); d.grew += b.pop - p0; }
      changed = true;
    }
    if (!changed) return;
    this._demand(); this._catchments();
    for (const d of [...this.districts].sort((a, b) => b.grew - a.grew).slice(0, 2)) if (d.grew > 150) this.events.push({ type: "grow", d, n: Math.round(d.grew) });
  }
  _industries() {
    for (const i of this.industries) { // yesterday's commuters set today's staffing
      i.staff = i.active ? Math.min(1.2, i.workDay / Math.max(1, i.jobs * CFG.staffPerJob)) : 0.5; i.workDay = 0; }
    if (!this.opt.industryChange) return;
    let changed = false;
    const close = (i) => { i.active = false; changed = true; this.events.push({ type: "indClose", i }); };
    for (const i of this.industries) {
      if (!i.active) continue;
      const spec = INDUSTRY[i.type], staffed = !this.opt.workers || i.staff > 0.5;
      if (spec.rate) { // primaries: grow when most of the output leaves and people come to work, shrink when nobody collects
        const tp = i.lastMade ? i.lastTaken / i.lastMade : 0;
        if (i.stop >= 0 && tp > 0.6 && staffed && this.rng() < 0.3 && i.prod < 4) { i.prod = Math.min(4, i.prod * 1.3); this.events.push({ type: "indUp", i }); }
        else if ((i.stop < 0 || tp < 0.15) && this.rng() < (i.stop < 0 ? 0.04 : 0.1)) {
          i.prod *= 0.75; if (i.stop >= 0) this.events.push({ type: "indDown", i });
          if (i.prod < 0.35) close(i);
        }
      } else if (spec.out) { // processors: busy ones expand, ones that get nothing slowly give up
        if (i.lastMade > 300 && staffed && this.rng() < 0.25 && i.prod < 4) { i.prod = Math.min(4, i.prod * 1.25); this.events.push({ type: "indUp", i }); }
        else if (i.lastMade < 1 && this.rng() < 0.03) { i.prod *= 0.8; if (i.prod < 0.4) close(i); }
      }
    }
    // new firms open: more likely where a loading bay is already waiting, as in OpenTTD's prospecting
    const empty = this.industries.filter((i) => !i.active);
    if (empty.length && this.rng() < 0.45) {
      const near = (i) => this.liveStops.some((s) => s.kind === "truck" && metres([s.lon, s.lat], [i.lon, i.lat]) < STOPS.truck.radius);
      const wts = empty.map((i) => (near(i) ? 4 : 1)); let r = this.rng() * wts.reduce((x, y) => x + y, 0), k = 0;
      while (r > wts[k]) r -= wts[k++];
      const i = empty[k]; i.active = true; i.prod = 1; i.stock = 0; i.staff = 0.5; changed = true; this.events.push({ type: "indOpen", i });
    }
    if (changed) { this._indJobs(); this._demand(); this._catchments(); this.dirty = true; }
  }
  // ---- events: announced a few hours ahead; crowds arrive before the start and go home after it
  _evBlock(ev) { let bz = null, bd = Infinity; for (const b of this.blocks) { const d = metres([b.lon, b.lat], [ev.lon, ev.lat]); if (d < bd) { bd = d; bz = b; } } ev.z = bz.z; ev.d = bz.d; }
  _eventPlan() {
    if (!this.opt.events || this.t < this.evNext) return;
    this.evNext = this.t + 900 + this.rng() * 1800;   // one every 15 to 45 game hours
    const kinds = Object.keys(EVENTS).filter((k) => k !== "storm" || this.routes.size && [...this.routes.values()].some((r) => r.mode === "FERRY"));
    const kind = kinds[Math.floor(this.rng() * kinds.length)], E = EVENTS[kind];
    if (this.cityEv.some((e) => e.kind === kind && e.end > this.t)) return;
    const [name, lon, lat] = E.venues[Math.floor(this.rng() * E.venues.length)];
    const day = Math.floor(this.t / 1440), hr = E.at[Math.floor(this.rng() * E.at.length)];
    let start = day * 1440 + hr * 60; if (start < this.t + 240) start += 1440;
    const ev = { id: ++this.evSeq, kind, name, lon, lat, start, end: start + E.hours * 60, crowd: E.crowd || 0, came: 0, left: 0, acc: 0, done: false };
    this._evBlock(ev); this.cityEv.push(ev); this.events.push({ type: "evSoon", ev });
  }
  evStop(ev) { // your nearest passenger stop within 900 m of the venue
    let best = -1, bd = 900; for (const s of this.stops) if (!s.dead && s.kind !== "truck") { const d = metres([s.lon, s.lat], [ev.lon, ev.lat]); if (d < bd) { bd = d; best = s.id; } }
    return best;
  }
  get storm() { return this.cityEv.some((e) => e.kind === "storm" && this.t >= e.start && this.t < e.end); }
  _eventTick(dt) {
    for (const ev of this.cityEv) {
      if (ev.kind === "storm") { if (!ev.on && this.t >= ev.start) { ev.on = true; this.events.push({ type: "evStart", ev }); } if (!ev.done && this.t >= ev.end) { ev.done = true; this.events.push({ type: "evEnd", ev }); } continue; }
      const goIn = this.t >= ev.start - 120 && this.t < ev.start, goOut = this.t >= ev.end && this.t < ev.end + 90;
      if (!ev.on && this.t >= ev.start - 120) { ev.on = true; this.events.push({ type: "evStart", ev }); }
      if (!ev.done && this.t >= ev.end + 90) { ev.done = true; this.events.push({ type: "evEnd", ev }); }
      if (!goIn && !goOut) continue;
      ev.acc += ev.crowd * 0.45 / CFG.group / (goIn ? 120 : 90) * dt;   // a bit under half come by public transport if they can
      const st = this.evStop(ev);
      while (ev.acc >= 1) { ev.acc--;
        const b = this.blocks[pickCum(this.cumPop, this.rng() * this.cumPop[this.cumPop.length - 1])];
        if (st < 0 || b.stop < 0 || b.stop === st || !isFinite(this.distTo(st)[b.stop])) { goIn ? this._want(b.z, ev.z, CFG.group) : this._want(ev.z, b.z, CFG.group); continue; }
        for (let k = 0; k < CFG.group; k++) goIn ? this._settle({ dest: st, org: b.stop, t0: this.t, ev: ev.id }, this.stops[b.stop], null)
          : this._settle({ dest: b.stop, org: st, t0: this.t }, this.stops[st], null);
        if (goOut) ev.left += CFG.group;
      }
    }
    if (this.cityEv.length > 6) this.cityEv = this.cityEv.filter((e) => !e.done || e.end > this.t - 1440);
  }
  // ---- the airport: flights to other cities bring travellers in and take those your network delivers
  get airport() { return this.stops.find((s) => !s.dead && s.kind === "airport"); }
  addPlane(city) {
    const ap = this.airport; if (!ap || !CITIES.find((c) => c.id === city) || !this._pay(PLANE.price, "vehicles")) return false;
    const n = this.planes.filter((p) => p.city === city).length;
    this.planes.push({ city, phase: "board", until: this.t + PLANE.board * (1 + n * 0.5), load: 0 }); this.log.push(["addplane", city]); return true;
  }
  removePlane(city) {
    const i = this.planes.findIndex((p) => p.city === city && p.phase === "board"); if (i < 0) return false;
    this.planes.splice(i, 1); if (!this.free) this._book("vehicles", PLANE.price * 0.5); this.log.push(["remplane", city]); return true;
  }
  _ticket(c) { return this.incMult * (40 + 0.25 * c.km); }
  _air(m) {
    const ap = this.airport; if (!ap) return;
    // travellers heading for the airport appear across the city in proportion to the seats on offer
    let seats = 0; for (const p of this.planes) { const c = CITIES.find((x) => x.id === p.city); seats += PLANE.cap / (PLANE.slow * 2 * c.km / PLANE.speed * 60 + PLANE.board); }
    this.flyAcc += seats * 0.9 * m;
    while (this.flyAcc >= 1) {
      this.flyAcc--; const o = this.blocks[pickCum(this.cumPop, this.rng() * this.cumPop[this.cumPop.length - 1])];
      if (o.stop < 0 || !isFinite(this.distTo(ap.id)[o.stop])) { this._want(o.z, ap.z, 1); continue; }
      if (this.rng() > this._appeal(this.stops[o.stop])) continue;
      this._settle({ dest: ap.id, org: o.stop, t0: this.t }, this.stops[o.stop], null);
    }
    for (const p of this.planes) {
      if (this.t < p.until) continue;
      const c = CITIES.find((x) => x.id === p.city), away = Math.max(10, PLANE.slow * 2 * c.km / PLANE.speed * 60 - 2 * PLANE.visible);
      if (p.phase === "board") { // take off with whoever is waiting in the terminal
        p.load = Math.min(PLANE.cap, this.lounge); this.lounge -= p.load; this._book("air", p.load * this._ticket(c));
        this.airLast[p.city] = { out: p.load, t: this.t }; ap.lastVisit = this.t; ap.lastMode = "AIR"; p.phase = "out"; p.until = this.t + PLANE.visible;
      } else if (p.phase === "out") { p.phase = "away"; p.until = this.t + away; }
      else if (p.phase === "away") { p.phase = "in"; p.until = this.t + PLANE.visible; }
      else { // land: arriving travellers want to get into the city
        const n = Math.round(PLANE.cap * (0.5 + 0.45 * (this.opt.ratings ? ap.rating : 0.7))); this._book("air", n * this._ticket(c));
        for (let k = 0; k < n; k++) {
          const b = this.blocks[pickCum(this.cumJobs, this.rng() * this.cumJobs[this.cumJobs.length - 1])];
          if (b.stop >= 0 && b.stop !== ap.id) this._settle({ dest: b.stop, org: ap.id, t0: this.t }, ap, null); else this._want(ap.z, b.z, 1);
        }
        this.airLast[p.city] = { ...(this.airLast[p.city] || {}), in: n }; ap.lastVisit = this.t; p.phase = "board"; p.until = this.t + PLANE.board;
      }
    }
  }
  /** Where a plane is drawn: [lon, lat, heading] while it is in sight, else null. */
  planeAt(p) {
    if (p.phase !== "out" && p.phase !== "in") return null;
    const c = CITIES.find((x) => x.id === p.city), f0 = 1 - (p.until - this.t) / PLANE.visible, f = p.phase === "out" ? f0 : 1 - f0, d = f * 45000, rad = c.deg * Math.PI / 180;
    return [AIRPORT.lon + Math.sin(rad) * d / KX, AIRPORT.lat + Math.cos(rad) * d / KY, p.phase === "out" ? c.deg : (c.deg + 180) % 360];
  }
  _newDay(dn) { // close the books for the day
    this.dayNo = dn; this.hist.push({ day: dn - 1, ...this.today }); if (this.hist.length > 7) this.hist.shift(); this.today = zeroBook();
    for (const r of this.routes.values()) { r.hist.push(r.today); if (r.hist.length > 28) r.hist.shift(); r.today = { inc: 0, cost: 0 }; }
    for (const i of this.industries) { i.lastMade = i.made; i.lastTaken = i.taken; i.made = 0; i.taken = 0; }
    for (const d of this.districts) d.why = {};
    this._growth(); this._industries();
  }
  /** Profit of a line: yesterday's if there was one, else today's so far. */
  /** The last 24 hours, rolling: updates as money comes in. full: the line has run a whole day. */
  lineProfit(r) { const h = this._hr(r), inc = h.inc.reduce((a, b) => a + b, 0), cost = h.cost.reduce((a, b) => a + b, 0);
    return { inc, cost, net: inc - cost, full: h.at - h.born >= 24 }; }
  /** Net for each whole day the line has run, oldest first (up to 28), and the last 7 and the 7 before that. */
  lineDays(r) { const d = r.hist.map((x) => x.inc - x.cost), sum = (a) => a.reduce((x, y) => x + y, 0);
    return { days: d, week: d.length ? sum(d.slice(-7)) : null, prev: d.length >= 14 ? sum(d.slice(-14, -7)) : null }; }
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
    return { kind: "pax", zone: true, a: n.a.id, b: n.b.id, km: metres([n.a.lon, n.a.lat], [n.b.lon, n.b.lat]) / 1000 };
  }
  _cargoOffer() {
    const src = this.industries.filter((i) => i.active && INDUSTRY[i.type].out && !this.starved(i)); if (!src.length) return null; const pick = src[Math.floor(this.rng() * src.length)];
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
      const fa = x.zone ? from.z : from.d, ta = x.zone ? to.z : to.d;
      const hit = kind === "pax" && x.kind === "pax" ? (fa === x.a && ta === x.b) || (fa === x.b && ta === x.a)
        : kind === "cargo" && x.kind === "cargo" && x.cargo === cargo && from.ind.some((i) => i.id === x.a) && to.ind.some((i) => i.id === x.b);
      if (!hit) continue;
      if (!x.won) { x.won = true; x.until = this.t + CFG.subLast; this.events.push({ type: "subWon", sub: x }); }
      return x;
    }
    return null;
  }
  /** Biggest travel wishes the network cannot serve yet, as zone pairs. */
  needs(n = 8) {
    const NZ = this.NZ, both = new Map();
    for (const [k, v] of this.need) { const a = Math.floor(k / NZ), b = k % NZ; if (a === b) continue; const kk = a < b ? a * NZ + b : b * NZ + a; both.set(kk, (both.get(kk) || 0) + v / this.needK); }
    const out = [];
    for (const [k, v] of both) if (v > 1.5 * CFG.group) out.push({ a: this.zones[Math.floor(k / NZ)], b: this.zones[k % NZ], perHour: v * 0.3 });
    return out.sort((x, y) => y.perHour - x.perHour).slice(0, n);
  }
  _moveRing(r, v, dt) {
    const st = r.stops, sp = this.spd(r), n = st.length - 1;   // the last entry is the first stop again, at s = len
    let rem = dt, guard = 0; v.dir = 1;
    while (rem > 1e-9 && guard++ < 50) {
      if (v.dwell > 0) { const u = Math.min(v.dwell, rem); v.dwell -= u; rem -= u; continue; }
      let ti = n; for (let i = 0; i <= n; i++) if (st[i].s > v.pos + 0.5) { ti = i; break; }
      const need = (st[ti].s - v.pos) / sp;
      if (need <= rem) { rem -= need; v.pos = ti === n ? 0 : st[ti].s; this._arrive(r, v, ti === n ? 0 : ti); }
      else { v.pos += sp * rem; rem = 0; }
    }
  }
  _move(r, v, dt) {
    if (r.ring) return this._moveRing(r, v, dt);
    const st = r.stops, sp = this.spd(r), last = st.length - 1;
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
    const stop = this.stops[r.stops[i].stop], cap = r.m.cap; let moved = false; stop.lastVisit = this.t; stop.lastMode = r.mode;
    if (r.m.cargo) {
      for (const t of Object.keys(v.c)) { // deliver what this stop accepts
        if (!(v.c[t] > 0) || !stop.accepts.has(t)) continue;
        const a = this.stops[v.from[t]], q = v.c[t], pay = this.incMult * q * (CARGO[t][0] + CARGO[t][1] * metres([a.lon, a.lat], [stop.lon, stop.lat]) / 1000);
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
        for (const g of v.load) { if (g.off !== stop.id) { keep.push(g); continue; } moved = true;
          const rode = r.ring ? ((r.stops[i].s - g.onS) % r.len + r.len) % r.len : Math.abs(r.stops[i].s - g.onS), pay = this.incMult * CFG.fareKm * rode / 1000; this._book("fares", pay, r); r.income += pay;   // the distance part of the fare
          this._settle(g, stop, r); }
        v.load = keep; v.n = keep.length;
      }
      if (stop.waitN && v.n < cap) {
        const w = stop.wait; let k = 0;
        for (let x = 0; x < w.length; x++) {
          const g = w[x];
          if (v.n < cap) { const j = this._plan(r, i, v.dir, g.dest);
            if (j >= 0) { v.load.push({ dest: g.dest, org: g.org, off: r.stops[j].stop, onS: r.stops[i].s, ev: g.ev }); v.n++; r.boardings++; moved = true;
              const pay = this.incMult * CFG.fareBase; this._book("fares", pay, r); r.income += pay; continue; } }   // the boarding fare
          w[k++] = g;
        }
        w.length = k; stop.waitN = k;
      }
    }
    r.loadEma += (v.n / cap - r.loadEma) * 0.08;
    v.dwell = moved ? CFG.dwell : 0.05; v.held = false;
    if (this.opt.timetable && r.vehicles.length > 1) {
      const C = r.ring ? r.len : 2 * r.len, ph = (u) => (r.ring ? u.pos : u.dir > 0 ? u.pos : C - u.pos) % C, me = ph(v), vi = r.vehicles.indexOf(v);
      let ahead = C, behind = C;
      r.vehicles.forEach((u, ui) => { if (u === v || u.parked) return;   // a vehicle in the depot isn't on the timetable
        let d = ((ph(u) - me) % C + C) % C; if (d < 1 && ui > vi) d = C;   // two at the same spot: the older one leads
        ahead = Math.min(ahead, d || C); behind = Math.min(behind, C - d || C); });
      const hold = (behind - ahead) / 2 / r.m.speed;
      if (ahead < 0.8 * behind && hold > 0.3) { v.dwell = Math.max(v.dwell, Math.min(hold, CFG.holdMax)); v.held = true; }
    }
  }

  // ================================================================ save and load (the build history is replayed)
  serialize() {
    const lines = {}; for (const r of this.routes.values()) lines[r.id] = { hist: r.hist, today: r.today, income: r.income, boardings: r.boardings, hr: r.hr,
      vp: r.vehicles.map((v) => [+v.pos.toFixed(1), v.dir, +v.dwell.toFixed(2), v.parked ? 1 : 0, v.home ? 1 : 0]) };   // where each vehicle is, so a loaded game carries on as it was
    return { v: 3, dv: this.dv, log: this.log, money: Math.round(this.money), t: this.t, delivered: this.delivered, lost: this.lost, cargo: this.cargoDelivered, sat: this.sat,
      loan: this.loan, today: this.today, hist: this.hist, subs: this.subs, subSeq: this.subSeq, lines, opt: this.opt,
      rep: this.districts.map((d) => Math.round(d.rep)), bp: this.blocks.map((b) => Math.round(b.pop)), bj: this.blocks.map((b) => Math.round(b.jobs)),
      ind: this.industries.map((i) => [i.active ? 1 : 0, +i.prod.toFixed(3), Math.round(i.stock), +i.staff.toFixed(2), Math.round(i.workDay)]), lounge: this.lounge, cityEv: this.cityEv, evSeq: this.evSeq, evNext: this.evNext, pull: this.zones.map((z) => z.pull),
      st: this.stops.map((s) => +(s.rating ?? 0.6).toFixed(3)) };
  }
  restore(save) {
    this.opt = { ...DEFAULT_OPT, ...(save.opt || {}) };
    if (save.pull) { this._pull(save.pull); this._demand(); }
    if (save.bp && (save.dv || 1) === this.dv) { this.blocks.forEach((b, i) => { b.pop = save.bp[i] ?? b.pop; b.jobs = save.bj[i] ?? b.jobs; }); this._demand(); }
    else if (save.bp && this.bp0) { // a game saved on older map data: carry each area's growth over onto the new numbers
      const f = (now, then) => Math.max(0.5, Math.min(3, now / Math.max(1, then)));
      this.blocks.forEach((b, i) => { if (i >= this.bp0.length || save.bp[i] == null) return; b.pop = Math.round(b.pop * f(save.bp[i], this.bp0[i])); b.jobs = Math.round(b.jobs * f(save.bj[i], this.bj0[i])); });
      this._demand(); }
    if (save.ind) { this.industries.forEach((i, k) => { const x = save.ind[k]; if (x) { i.active = !!x[0]; i.prod = x[1]; i.stock = x[2]; i.staff = x[3] ?? 0.5; i.workDay = x[4] || 0; } }); this._indJobs(); this._demand(); }
    if ((save.v || 1) < 3) { // stops used only by lorries become loading bays
      const ids = []; save.log.forEach((a, k) => { if (a[0] === "stop") ids.push(k); });
      const use = {}; for (const a of save.log) if (a[0] === "route") for (const x of a[2]) if (typeof x === "number") (use[x] = use[x] || new Set()).add(a[1]);
      for (const [id, modes] of Object.entries(use)) if (modes.size === 1 && modes.has("TRUCK") && ids[id] != null) save.log[ids[id]] = ["stop", "truck", ...save.log[ids[id]].slice(2)];
    }
    this.free = true; this.replaying = true;   // a saved network is rebuilt as it was, whatever the terrain says
    for (const a of save.log) {
      if (a[0] === "stop") this.placeStop(a[1], a[2], a[3]); else if (a[0] === "rmstop") this.removeStop(a[1]);
      else if (a[0] === "road") this.buildRoad([a[1], a[2]], [a[3], a[4]]); else if (a[0] === "route") this.createRoute(a[1], a[2]);
      else if (a[0] === "reshape") this.reshapeRoute(a[1], a[2]);
      else if (a[0] === "night") this.setNight(a[1], a[2]);
      else if (a[0] === "svc") this.setService(a[1], a[2]);
      else if (a[0] === "addplane") this.addPlane(a[1]); else if (a[0] === "remplane") this.removePlane(a[1]);
      else if (a[0] === "addv") this.addVehicle(a[1]); else if (a[0] === "remv") this.removeVehicle(a[1]); else if (a[0] === "rmroute") this.deleteRoute(a[1]);
    }
    this.free = false; this.replaying = false; this.log = save.log.slice(); this.money = save.money; this.t = save.t; this.delivered = save.delivered || 0; this.lost = save.lost || 0;
    this.cargoDelivered = save.cargo || 0; this.sat = save.sat ?? 0.8;
    this.loan = save.loan || 0; this.today = { ...zeroBook(), ...(save.today || {}) }; this.hist = save.hist || []; this.dayNo = Math.floor(this.t / 1440);
    this.subs = save.subs || []; this.subSeq = save.subSeq || 0;
    for (const [id, st] of Object.entries(save.lines || {})) {
      const r = this.routes.get(+id); if (!r) continue; const { vp, ...rest } = st; Object.assign(r, rest);
      if (vp?.length === r.vehicles.length) r.vehicles.forEach((v, i) => { const [pos, dir, dwell, parked, home] = vp[i];
        v.pos = Math.max(0, Math.min(r.len, pos)); v.dir = dir === -1 ? -1 : 1; v.dwell = dwell || 0; v.parked = !!parked; v.home = !!home; });
    }
    if (save.rep) this.districts.forEach((d, i) => { d.rep = save.rep[i] ?? 500; });
    if (save.st) this.stops.forEach((s, i) => { if (save.st[i] != null) s.rating = save.st[i]; });
    this.lounge = save.lounge || 0; this._catchments();
    this.cityEv = save.cityEv || [];
    for (const ev of this.cityEv) { const v = EVENTS[ev.kind]?.venues.find((x) => x[0] === ev.name); if (v && (v[1] !== ev.lon || v[2] !== ev.lat)) { ev.lon = v[1]; ev.lat = v[2]; this._evBlock(ev); } }   // venues moved to their real spots
    this.evSeq = save.evSeq || 0; this.evNext = save.evNext ?? this.t + 600;
  }
}
