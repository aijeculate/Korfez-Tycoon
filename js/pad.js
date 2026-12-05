// Game controller support: an on-screen cursor driven by a gamepad (Xbox, PlayStation, most Bluetooth pads).
// Left stick moves the cursor, right stick pans the map or scrolls a panel, triggers zoom, A taps, B goes back.
// The cursor shows up when the controller is used and hides again on mouse or touch.

const DEAD = 0.16;
const dz = (v) => (Math.abs(v) < DEAD ? 0 : Math.sign(v) * (Math.abs(v) - DEAD) / (1 - DEAD));
const CLICKABLE = "button, a, summary, label, input, select, [data-act], [data-tool], [data-route], [data-opt], [data-id], [role=button], .f-hit, .brow, .setting";

export function initPad(o) {
  // o: { map, tapMap(point), back(), menu(), pause(), speed(), mode(), cycleTool(dir), isMenuOpen(), stopsNear(point, r), haptic, unlock(), toast(text), t(key, vars) }
  const cur = document.createElement("div"); cur.id = "pcur"; cur.setAttribute("aria-hidden", "true");
  cur.innerHTML = `<svg viewBox="0 0 40 40" width="40" height="40"><circle class="ring" cx="20" cy="20" r="11"/><circle class="dot" cx="20" cy="20" r="2.6"/></svg>`;
  document.body.appendChild(cur);
  let x = innerWidth / 2, y = innerHeight / 2, active = false, last = 0, prev = [], hoverEl = null, kind = "xbox", running = false, hold = {};
  const show = (on) => {
    if (active === on) return; active = on; cur.classList.toggle("on", on); document.body.classList.toggle("padmode", on);
    if (!on) setHover(null);
  };
  const place = () => { cur.style.transform = `translate3d(${x - 20}px, ${y - 20}px, 0)`; };
  const setHover = (el) => { if (hoverEl === el) return; hoverEl?.classList.remove("pad-hover"); hoverEl = el; el?.classList.add("pad-hover"); cur.classList.toggle("over", !!el); };
  const under = () => { const el = document.elementFromPoint(x, y); return el; };
  const onMap = (el) => !!el && (el.classList.contains("maplibregl-canvas") || el.id === "map" || !!el.closest?.(".maplibregl-canvas-container"));
  const clickTarget = (el) => el?.closest?.(CLICKABLE) || null;
  const rumble = (pad, strong = 0.0, weak = 0.35, ms = 28) => { try { pad?.vibrationActuator?.playEffect?.("dual-rumble", { duration: ms, strongMagnitude: strong, weakMagnitude: weak }); } catch {} };
  const scroller = (el) => { for (let e = el; e && e !== document.body; e = e.parentElement) { const s = getComputedStyle(e); if (/(auto|scroll)/.test(s.overflowY) && e.scrollHeight > e.clientHeight + 2) return e; } return null; };
  const glyphs = () => (kind === "ps" ? { A: "✕", B: "○", X: "□", Y: "△", LB: "L1", RB: "R1", LT: "L2", RT: "R2", start: "Options", select: "Share" } : { A: "A", B: "B", X: "X", Y: "Y", LB: "LB", RB: "RB", LT: "LT", RT: "RT", start: "Menu", select: "View" });

  function press(pad) {
    o.unlock?.(); const el = under();
    if (onMap(el)) { o.tapMap([x, y]); }
    else { const tgt = clickTarget(el) || el; if (!tgt) return; tgt.classList.add("pad-press"); setTimeout(() => tgt.classList.remove("pad-press"), 140); tgt.click(); if (tgt.matches?.("input, select")) tgt.focus(); }
    cur.classList.remove("down"); void cur.offsetWidth; cur.classList.add("down"); rumble(pad);
  }

  function frame(now) {
    const pads = navigator.getGamepads ? [...navigator.getGamepads()].filter((p) => p && p.connected) : [];
    if (!pads.length) { running = false; show(false); prev = []; return; }
    requestAnimationFrame(frame);
    const dt = Math.min(0.05, (now - (last || now)) / 1000); last = now;
    const pad = pads[0], B = pad.buttons.map((b) => b.pressed), A = pad.axes, val = (i) => pad.buttons[i]?.value || 0;
    const pv = prev; prev = B; const down = (i) => B[i] && !pv[i];
    const lx = dz(A[0] || 0), ly = dz(A[1] || 0), rx = dz(A[2] || 0), ry = dz(A[3] || 0), lt = val(6), rt = val(7);
    const used = lx || ly || rx || ry || lt > 0.1 || rt > 0.1 || B.some(Boolean);
    if (used && !active) { show(true); place(); }
    if (!active) return;

    // cursor: speed grows with the push; it slows over things you can press, and is drawn to a stop when you let go
    const el = under(), tgt = onMap(el) ? null : clickTarget(el), mag = Math.hypot(lx, ly);
    // hold the right stick in (R3) for sniper mode: a quarter of the speed, and no pull towards stops
    const fine = !!B[11]; cur.classList.toggle("fine", fine);
    let sp = 190 + 860 * mag * mag; if (tgt && mag < 0.7) sp *= 0.55; if (fine) sp *= 0.25;
    x += lx * sp * dt; y += ly * sp * dt;
    if (!fine && mag < 0.3 && onMap(el)) { const s = o.stopsNear?.([x, y], 26); if (s) { x += (s[0] - x) * Math.min(1, 10 * dt); y += (s[1] - y) * Math.min(1, 10 * dt); } }
    // at the edge of the screen, pushing further moves the map
    const M = 18, ex = x < M && lx < 0 ? lx : x > innerWidth - M && lx > 0 ? lx : 0, ey = y < M && ly < 0 ? ly : y > innerHeight - M && ly > 0 ? ly : 0;
    if ((ex || ey) && !o.isMenuOpen()) o.map.panBy([ex * 700 * dt, ey * 700 * dt], { duration: 0 });
    x = Math.max(2, Math.min(innerWidth - 2, x)); y = Math.max(2, Math.min(innerHeight - 2, y)); place();
    setHover(tgt);

    // right stick: scroll the panel under the cursor, otherwise pan the map
    if (rx || ry) { const sc = !onMap(el) && scroller(el); if (sc) sc.scrollBy(0, ry * 900 * dt); else if (!o.isMenuOpen()) o.map.panBy([rx * 900 * dt, ry * 900 * dt], { duration: 0 }); }
    // triggers: zoom around the cursor
    const zv = rt - lt; if (Math.abs(zv) > 0.08 && !o.isMenuOpen()) { const m = o.map; m.easeTo({ zoom: m.getZoom() + zv * 1.8 * dt, around: m.unproject([x, y]), duration: 0 }); }
    // d-pad: scroll a panel in steps, or nudge the cursor
    for (const [i, dy] of [[12, -1], [13, 1]]) if (B[i]) { hold[i] = (hold[i] || 0) + dt; if (down(i) || hold[i] > 0.35) { const sc = scroller(el) || document.querySelector("#sheet:not([hidden]) .body, #sheet:not([hidden])"); sc?.scrollBy(0, dy * (down(i) ? 60 : 900 * dt)); } } else hold[i] = 0;
    for (const [i, dx] of [[14, -1], [15, 1]]) if (down(i)) { x += dx * 40; place(); }

    if (down(0)) press(pad);
    if (down(1)) { o.back(); rumble(pad, 0, 0.2, 18); }
    if (down(2)) o.pause();
    if (down(3)) o.speed();
    if (down(4)) o.cycleTool(-1);
    if (down(5)) o.cycleTool(1);
    if (down(8)) o.mode();
    if (down(9)) o.menu();
    if (down(10)) { x = innerWidth / 2; y = innerHeight / 2; place(); }
  }
  const start = () => { if (!running) { running = true; last = 0; requestAnimationFrame(frame); } };
  addEventListener("gamepadconnected", (e) => {
    const id = e.gamepad.id.toLowerCase(); kind = /054c|playstation|dualsense|dualshock|wireless controller/.test(id) ? "ps" : "xbox";
    const g = glyphs(); o.toast(o.t("padOn", g)); start();
  });
  addEventListener("gamepaddisconnected", () => { o.toast(o.t("padOff")); });
  // a real mouse or a finger takes over again
  addEventListener("pointermove", (e) => { if (active && e.pointerType === "mouse" && (Math.abs(e.movementX) + Math.abs(e.movementY) > 2)) show(false); }, { passive: true });
  addEventListener("pointerdown", (e) => { if (active && e.isTrusted) show(false); }, { passive: true });
  addEventListener("resize", () => { x = Math.min(x, innerWidth - 2); y = Math.min(y, innerHeight - 2); place(); });
  // some browsers only report a pad after a button press, with no event: check now and then
  setInterval(() => { if (!running && navigator.getGamepads && [...navigator.getGamepads()].some((p) => p && p.connected)) start(); }, 1500);
  return { glyphs, get active() { return active; } };
}
