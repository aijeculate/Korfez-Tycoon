// Körfez Tycoon sounds: everything is synthesised live with Web Audio, nothing to download.
// Struck bars and small bells on one pentatonic scale (so overlapping sounds agree), a wooden block for building,
// a felt knock for refusals, a ferry horn across the bay. Frequent sounds are the quietest; every play varies a little.

let ctx = null, out = null, wet = null, noise = null, vol = 0.6, on = true;
const last = {};
const SCALE = [0, 2, 4, 7, 9, 12, 14, 16, 19, 21, 24].map((s) => 220 * 2 ** (s / 12));   // A major pentatonic from A3
const jitter = (x, p) => x * (1 + (Math.random() * 2 - 1) * p);
const db = (d) => 10 ** (d / 20);

export function soundPrefs(v, enabled) { vol = v; on = enabled; if (out) out.gain.value = on ? vol : 0; }
/** Browsers only allow sound after the first tap: call this from a pointer handler. */
export function unlockAudio() {
  if (ctx) { if (ctx.state === "suspended" && !napping) ctx.resume(); return; }
  const AC = window.AudioContext || window.webkitAudioContext; if (!AC) return;
  ctx = new AC();
  const comp = ctx.createDynamicsCompressor(); comp.threshold.value = -18; comp.ratio.value = 3; comp.attack.value = 0.004; comp.release.value = 0.2;
  const lp = ctx.createBiquadFilter(); lp.type = "lowpass"; lp.frequency.value = 11000;
  out = ctx.createGain(); out.gain.value = on ? vol : 0; out.connect(lp); lp.connect(comp); comp.connect(ctx.destination);
  // a small room: decaying noise as the impulse, mixed in quietly
  const len = Math.floor(ctx.sampleRate * 1.1), ir = ctx.createBuffer(2, len, ctx.sampleRate);
  for (let ch = 0; ch < 2; ch++) { const d = ir.getChannelData(ch); let s = 0; for (let i = 0; i < len; i++) { s = s * 0.6 + (Math.random() * 2 - 1) * 0.4; d[i] = s * Math.exp(-i / (len / 5)); } }
  const conv = ctx.createConvolver(); conv.buffer = ir; wet = ctx.createGain(); wet.gain.value = 0.32; conv.connect(wet); wet.connect(out);
  wet.input = conv;
  noise = ctx.createBuffer(1, ctx.sampleRate, ctx.sampleRate); const nd = noise.getChannelData(0); for (let i = 0; i < nd.length; i++) nd[i] = Math.random() * 2 - 1;
  napLater();
}
function bus(gain) { const g = ctx.createGain(); g.gain.value = gain; g.connect(out); g.connect(wet.input); return g; }
function partial(dest, f, t0, amp, attack, decay, type = "sine") {
  const o = ctx.createOscillator(), g = ctx.createGain(); o.type = type; o.frequency.value = f;
  g.gain.setValueAtTime(0, t0); g.gain.linearRampToValueAtTime(amp, t0 + attack); g.gain.setTargetAtTime(0, t0 + attack, decay);
  o.connect(g); g.connect(dest); o.start(t0); o.stop(t0 + attack + decay * 7);
}
function burst(dest, t0, amp, decay, lo, hi) {
  const s = ctx.createBufferSource(), f = ctx.createBiquadFilter(), g = ctx.createGain(); s.buffer = noise;
  f.type = "bandpass"; f.frequency.value = Math.sqrt(lo * hi); f.Q.value = Math.sqrt(lo * hi) / (hi - lo);
  g.gain.setValueAtTime(amp, t0); g.gain.setTargetAtTime(0, t0, decay); s.connect(f); f.connect(g); g.connect(dest); s.start(t0, Math.random() * 0.5); s.stop(t0 + decay * 8);
}
const R = {
  tick(t0, o) { const d = bus(db(o.db ?? -24)); partial(d, jitter(2400, 0.04), t0, 1, 0.0005, 0.006); burst(d, t0, 0.6, 0.003, 2000, 7000); },
  tok(t0, o) { const f = jitter(o.f || 980, 0.02), d = bus(db(o.db ?? -15)); partial(d, f, t0, 1, 0.0005, 0.03); partial(d, f * 2.76, t0, 0.5, 0.0005, 0.012); burst(d, t0, 0.5, 0.004, 1500, 5000);
    if (o.thump) { const g = bus(db((o.db ?? -15) + 2)), osc = ctx.createOscillator(), a = ctx.createGain(); osc.frequency.setValueAtTime(o.thump * 1.6, t0); osc.frequency.exponentialRampToValueAtTime(o.thump, t0 + 0.06);
      a.gain.setValueAtTime(0, t0); a.gain.linearRampToValueAtTime(1, t0 + 0.004); a.gain.setTargetAtTime(0, t0 + 0.004, 0.09); osc.connect(a); a.connect(g); osc.start(t0); osc.stop(t0 + 0.7); } },
  bar(t0, o) { const f = jitter(o.f, 0.004), d = bus(db(o.db ?? -16)), b = o.bright ?? 1, len = o.len ?? 1.1;
    partial(d, f, t0, 1, 0.002, 0.28 * len); partial(d, f * 3.93, t0, 0.35 * b, 0.001, 0.07); partial(d, f * 9.2, t0, 0.1 * b, 0.001, 0.02); burst(d, t0, 0.25, 0.006, 300, 2500); },
  bell(t0, o) { const f = jitter(o.f, 0.003), d = bus(db(o.db ?? -21)), len = o.len ?? 2.4;
    for (const [r, a, k] of [[1, 1, 0.9], [2, 0.45, 0.6], [2.76, 0.3, 0.35], [5.4, 0.12, 0.15], [8.93, 0.05, 0.08]]) partial(d, f * r, t0, a, 0.002, 0.38 * k * len); },
  knock(t0, o) { const d = bus(db(o.db ?? -17)), lp = ctx.createBiquadFilter(); lp.type = "lowpass"; lp.frequency.value = 1200; lp.connect(d);
    [[196, 0], [185, 0.13]].forEach(([f, dt], i) => { partial(lp, f, t0 + dt, 1 - 0.15 * i, 0.0005, 0.03); partial(lp, f * 2.76, t0 + dt, 0.5, 0.0005, 0.012); partial(lp, f / 2, t0 + dt, 0.8, 0.004, 0.06); }); },
  horn(t0, o) { const d = bus(db(o.db ?? -10)), f = o.f || 146.8, dur = o.len || 2.2;
    const lp1 = ctx.createBiquadFilter(), lp2 = ctx.createBiquadFilter(); lp1.type = lp2.type = "lowpass"; lp1.frequency.value = lp2.frequency.value = 1400; lp1.connect(lp2);
    const env = ctx.createGain(); env.gain.setValueAtTime(0, t0); env.gain.linearRampToValueAtTime(0.16, t0 + 0.35); env.gain.setValueAtTime(0.16, t0 + dur - 0.6); env.gain.linearRampToValueAtTime(0, t0 + dur);
    lp2.connect(env); env.connect(d);
    const lfo = ctx.createOscillator(), lg = ctx.createGain(); lfo.frequency.value = 4.6; lfo.connect(lg); lfo.start(t0); lfo.stop(t0 + dur);
    for (const [r, a] of [[1, 1], [1.5, 0.55]]) { const osc = ctx.createOscillator(), g = ctx.createGain(); osc.type = "sawtooth"; osc.frequency.value = f * r; lg.gain.value = f * 0.003; lg.connect(osc.frequency);
      g.gain.value = a * 0.5; osc.connect(g); g.connect(lp1); osc.start(t0); osc.stop(t0 + dur); } },
  wind(t0, o) { const d = bus(db(o.db ?? -18)), dur = o.len || 3.2, s = ctx.createBufferSource(); s.buffer = noise; s.loop = true;
    const bp = ctx.createBiquadFilter(); bp.type = "bandpass"; bp.frequency.value = 550; bp.Q.value = 0.8;
    const g = ctx.createGain(); g.gain.setValueAtTime(0, t0); g.gain.linearRampToValueAtTime(0.35, t0 + dur * 0.45); g.gain.linearRampToValueAtTime(0, t0 + dur);
    s.connect(bp); bp.connect(g); g.connect(d); s.start(t0); s.stop(t0 + dur); },
};
const play = (name, at, o = {}) => R[name](ctx.currentTime + 0.01 + at, o);
const arp = (notes, gap, o) => notes.forEach((n, i) => play("bar", i * gap, { ...o, f: SCALE[n] * (o.oct || 1), db: (o.db ?? -16) - i * 1.5 }));
// what the game asks for, by meaning rather than by instrument
const CUES = {
  tick: () => play("tick", 0),
  draft: () => play("tick", 0, { db: -22 }),
  stop: (k) => play("tok", 0, k === "metro" ? { f: 620, thump: 68, db: -15 } : k === "pier" ? { f: 760, db: -16 } : k === "airport" ? { f: 520, thump: 55 } : k === "truck" ? { f: 860 } : { f: 980 }),
  line: (mode) => mode === "METRO" ? (arp([0, 4, 7], 0.11, { len: 1.6, bright: 0.6 }), play("bell", 0.35, { f: SCALE[9] * 2, len: 2, db: -27 }))
    : mode === "FERRY" ? (play("horn", 0, { db: -12 }), arp([1, 4, 6], 0.11, { len: 1.4, bright: 0.7, db: -18 }))
    : mode === "TRAM" ? arp([1, 4, 6], 0.11, { bright: 0.8 }) : mode === "TRUCK" ? arp([0, 2, 4], 0.12, { oct: 0.5, bright: 0.7, db: -15 }) : arp([2, 4, 7], 0.11, {}),
  reshape: () => arp([4, 7], 0.1, { db: -18 }),
  vehicle: (n) => play("bar", 0, { f: SCALE[(n + 4) % SCALE.length], len: 0.8, db: -18 }),
  removed: () => play("bar", 0, { f: SCALE[0], len: 0.6, bright: 0.4, db: -21 }),
  error: () => play("knock", 0),
  event: () => [9, 7, 4].forEach((n, i) => play("bell", i * 0.42, { f: SCALE[n] * 2, db: -22 - i })),
  stormSoon: () => play("horn", 0, { f: 130.8, len: 2.4, db: -13 }),
  storm: () => { play("wind", 0, { len: 3.2 }); play("horn", 0.7, { f: 130.8, len: 2.4, db: -14 }); },
  won: () => [4, 7, 9].forEach((n, i) => play("bell", i * 0.13, { f: SCALE[n] * 2, len: 1.8, db: -21 + i * 0.5 })),
  day: () => { play("bell", 0, { f: SCALE[7] * 2, len: 2.6, db: -26 }); play("bell", 0.35, { f: SCALE[4] * 2, len: 2.6, db: -27 }); },
};
const GAP = { tick: 60, draft: 60, stop: 90, vehicle: 80, removed: 80, error: 400, event: 2000, won: 1500, day: 5000, line: 400, storm: 4000, stormSoon: 4000 };
let voices = [];
// The sound engine keeps the phone's audio hardware awake while it runs, even in silence: it naps a few seconds
// after the last sound has died away (longer than the longest tail, the ferry horn with its echo) and wakes for the next.
let napping = false, napTimer = 0;
const napLater = () => { clearTimeout(napTimer); napTimer = setTimeout(() => { if (ctx && ctx.state === "running") { napping = true; ctx.suspend().catch(() => {}); } }, 6000); };
export function sfx(name, arg) {
  if (napping && on && ctx && !document.hidden && CUES[name]) { napping = false; ctx.resume().then(() => sfx(name, arg)).catch(() => {}); return; }
  if (!on || !ctx || ctx.state !== "running" || document.hidden || !CUES[name]) return;
  const now = performance.now(); if (now - (last[name] || -1e9) < (GAP[name] ?? 100)) return;   // no machine-gunning
  voices = voices.filter((v) => v > now); if (voices.length >= 6) return;                      // never a pile-up
  last[name] = now; voices.push(now + 600);
  try { CUES[name](arg); } catch (e) { console.warn(e); }
  napLater();
}
