"use strict";
const C = { surface:"#fcfcfb", subject:"#4a3aa7", derived:"#087348", structure:"#c3c2b7", grid:"#e1e0d9", guess:"#66645f", ink:"#0b0b0b", muted:"#52514e" };
const FONT = 'system-ui,-apple-system,"Helvetica Neue",Arial,sans-serif';
const EASE = {
  linear: x => x,
  in_out_cubic: x => x < .5 ? 4*x*x*x : 1 - Math.pow(-2*x + 2, 3) / 2,
  out_cubic: x => 1 - Math.pow(1 - x, 3),
  in_out_sine: x => -(Math.cos(Math.PI*x) - 1) / 2,
};
const clamp = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x));
const lerp = (a, b, p) => a + (b - a) * p;
const clone = v => JSON.parse(JSON.stringify(v));
const DISCRETE = new Set(["tickStep", "xLabel", "yLabel", "xCategories", "fn", "text", "dashed", "fill", "side", "grid", "equalScale"]);

// ── Layout (mirrors SKILL.md §6 and check_shot_list.py constants) ──
function layout(doc) {
  if (doc.aspect === "1:1") return { W:1080, H:1080, stage:{x:112,y:112,w:856,h:480}, rail:{x:112,y:608,w:856,h:216}, slots:3, caption:{x:112,y:840,w:856,h:128} };
  return { W:1920, H:1080, stage:{x:112,y:112,w:1120,h:704}, rail:{x:1264,y:112,w:544,h:704}, slots:6, caption:{x:112,y:840,w:1696,h:128} };
}

// ── Timeline: shot list → element state at t (the seam) ──
let DOC = null, LAY = null, IDX = {}, ORDER = [];
function index(doc) {
  IDX = {}; ORDER = [];
  doc.shots.forEach((s, i) => {
    for (const el of s.elements) {
      let j = i + 1;
      while (j < doc.shots.length && doc.shots[j].carry.includes(el.id)) j++;
      IDX[el.id] = { el, shot: i, death: j < doc.shots.length ? doc.shots[j].t0 : Infinity, motions: el.motion.map(m => ({ ...m })),
                     hasGrow: el.motion.some(m => m.verb === "draw" || m.verb === "grow") };
      ORDER.push(el.id);
    }
  });
  for (const s of doc.shots) for (const q of s.cues) if (IDX[q.target]) {
    IDX[q.target].motions.push({ ...q });
    if (q.verb === "draw" || q.verb === "grow") IDX[q.target].hasGrow = true;
  }
  for (const id of ORDER) IDX[id].motions.sort((a, b) => a.t0 - b.t0);
}
function lerpSpec(a, b, p) {
  const out = clone(a);
  for (const k of Object.keys(b)) {
    const va = a[k], vb = b[k];
    if (typeof va === "number" && typeof vb === "number" && !DISCRETE.has(k)) out[k] = lerp(va, vb, p);
    else if (Array.isArray(va) && Array.isArray(vb) && va.length === vb.length && va.every(n => typeof n === "number") && !DISCRETE.has(k)) out[k] = va.map((n, i) => lerp(n, vb[i], p));
    else if (vb && typeof vb === "object" && !Array.isArray(vb) && va && typeof va === "object" && !Array.isArray(va) && !DISCRETE.has(k)) out[k] = lerpSpec(va, vb, p);
    else out[k] = p >= 0.5 ? clone(vb) : va;
  }
  return out;
}
function state(id, t) {
  const E = IDX[id];
  let o = 0, d = 1, g = E.hasGrow ? 0 : 1, pulse = 0, spec = clone(E.el.spec), morph = null;
  for (const m of E.motions) {
    if (t < m.t0) break;
    const raw = clamp((t - m.t0) / Math.max(1e-6, m.t1 - m.t0)), p = EASE[m.ease](raw);
    switch (m.verb) {
      case "fade_in": o = lerp(o, 1, p); d = lerp(d, 1, p); break;
      case "draw": case "grow": o = 1; g = p; break;
      case "move": case "morph":
        if (o === 0) o = 1;
        if (m.verb === "morph" && raw < 1) morph = { m, p };
        spec = lerpSpec(spec, m.to || {}, p); break;
      case "pulse": if (o === 0) o = 1; if (raw < 1) pulse = Math.sin(Math.PI * raw); break;
      case "dim": d = lerp(d, 0.3, p); break;
      case "fade_out": o = lerp(o, 0, p); break;
    }
  }
  if (t >= E.death) o *= 1 - clamp((t - E.death) / 0.3);
  return { alpha: o * d, g, pulse, spec, morph };
}

// ── World → pixels through the stage axes alive at t ──
function axesAt(t) {
  let best = null;
  for (const id of ORDER) {
    const E = IDX[id];
    if (E.el.primitive !== "axes" || E.el.region !== "stage") continue;
    const first = E.motions[0].t0;
    if (t + 1e-9 < first && best) continue;
    if (t >= E.death + 0.3) continue;
    best = state(id, Math.max(t, first)).spec;
  }
  // Plot area = stage minus a label gutter, so tick, category and axis labels stay inside the stage.
  const S = LAY.stage, r = { x: S.x + 64, y: S.y + 40, w: S.w - 72, h: S.h - 40 - 72 };
  const sp = best || { xRange:[0,1], yRange:[0,1] };
  const [x0, x1] = sp.xRange, [y0, y1] = sp.yRange;
  let sx = r.w / (x1 - x0), sy = r.h / (y1 - y0);
  if (sp.equalScale) sx = sy = Math.min(sx, sy);
  const cx = r.x + r.w / 2, cy = r.y + r.h / 2, xm = (x0 + x1) / 2, ym = (y0 + y1) / 2;
  return { sp, r, X: x => cx + (x - xm) * sx, Y: y => cy - (y - ym) * sy, x0, x1, y0, y1 };
}
function resolve(v, t) {
  if (v && typeof v === "object" && !Array.isArray(v) && v.ref) return state(v.ref, t).spec.at;
  return v;
}
function px(ax, p) { return [ax.X(p[0]), ax.Y(p[1])]; }

const N = 140;
function pdf(spec, x) {
  const q = spec.params || {};
  if (spec.fn === "normal_pdf") return Math.exp(-((x - q.mu) ** 2) / (2 * q.sigma ** 2)) / (q.sigma * Math.sqrt(2 * Math.PI));
  if (spec.fn === "lognormal_pdf") { if (x <= 0) return 0; const z = Math.log(x / q.P0) - q.mu; return Math.exp(-(z * z) / (2 * q.sigma ** 2)) / (x * q.sigma * Math.sqrt(2 * Math.PI)); }
  return 0;
}
// Fixed-size polylines so a morph can interpolate point by point.
function curvePoly(spec, ax) {
  const [a, b] = spec.domain, out = [];
  for (let i = 0; i <= N; i++) { const x = lerp(a, b, i / N); out.push(px(ax, [x, pdf(spec, x)])); }
  return out;
}
function underPoly(spec, t, ax) {
  const c = state(spec.under, t).spec, out = [px(ax, [spec.from, 0])];
  for (let i = 0; i <= N; i++) { const x = lerp(spec.from, spec.to, i / N); out.push(px(ax, [x, pdf(c, x)])); }
  out.push(px(ax, [spec.to, 0]));
  return out;
}
function polyAt(el, t) {
  const st = state(el.id, t), ax = axesAt(t);
  return el.primitive === "curve" ? curvePoly(st.spec, ax) : underPoly(st.spec, t, ax);
}
function morphPoly(el, st, t) {
  if (st.morph) {
    const a = polyAt(el, st.morph.m.t0), b = polyAt(el, st.morph.m.t1), p = st.morph.p;
    return a.map((q, i) => [lerp(q[0], b[i][0], p), lerp(q[1], b[i][1], p)]);
  }
  return polyAt(el, t);
}

// ── Drawing primitives (closed set) ──
function color(style) { return C[style] || C.ink; }
function strokePath(ctx, pts, g) {
  if (pts.length < 2) return;
  let total = 0; const seg = [];
  for (let i = 1; i < pts.length; i++) { const l = Math.hypot(pts[i][0] - pts[i-1][0], pts[i][1] - pts[i-1][1]); seg.push(l); total += l; }
  let left = total * g;
  ctx.beginPath(); ctx.moveTo(pts[0][0], pts[0][1]);
  for (let i = 1; i < pts.length && left > 0; i++) {
    if (seg[i-1] <= left) { ctx.lineTo(pts[i][0], pts[i][1]); left -= seg[i-1]; }
    else { const f = left / seg[i-1]; ctx.lineTo(lerp(pts[i-1][0], pts[i][0], f), lerp(pts[i-1][1], pts[i][1], f)); left = 0; }
  }
  ctx.stroke();
}
// Liang–Barsky: clip the infinite line p + s·d to rect r. Each edge is P·s ≤ Q.
function clipLine(p, d, r) {
  let t0 = -1e9, t1 = 1e9;
  const edges = [[-d[0], p[0] - r.x], [d[0], r.x + r.w - p[0]], [-d[1], p[1] - r.y], [d[1], r.y + r.h - p[1]]];
  for (const [P, Q] of edges) {
    if (Math.abs(P) < 1e-12) { if (Q < 0) return null; continue; }
    const s = Q / P;
    if (P < 0) t0 = Math.max(t0, s); else t1 = Math.min(t1, s);
  }
  if (t0 > t1) return null;
  return [[p[0] + d[0] * t0, p[1] + d[1] * t0], [p[0] + d[0] * t1, p[1] + d[1] * t1]];
}
function arrow(ctx, a, b, w) {
  const ang = Math.atan2(b[1] - a[1], b[0] - a[0]), h = 14 + w * 2;
  if (Math.hypot(b[0] - a[0], b[1] - a[1]) < 2) return;
  ctx.beginPath(); ctx.moveTo(b[0], b[1]);
  ctx.lineTo(b[0] - h * Math.cos(ang - .42), b[1] - h * Math.sin(ang - .42));
  ctx.lineTo(b[0] - h * Math.cos(ang + .42), b[1] - h * Math.sin(ang + .42));
  ctx.closePath(); ctx.fill();
}
function drawText(ctx, text, x, y, size, col, align = "left") {
  ctx.font = `500 ${size}px ${FONT}`; ctx.fillStyle = col; ctx.textAlign = align; ctx.textBaseline = "middle"; ctx.fillText(text, x, y);
}
function drawAxes(ctx, sp, ax) {
  const r = ax.r;
  ctx.save(); ctx.beginPath(); ctx.rect(r.x, r.y, r.w, r.h); ctx.clip();
  if (sp.grid && sp.tickStep) {
    ctx.strokeStyle = C.grid; ctx.lineWidth = 2;
    for (let x = Math.ceil(ax.x0 / sp.tickStep) * sp.tickStep; x <= ax.x1 + 1e-9; x += sp.tickStep) { if (sp.xCategories) break; ctx.beginPath(); ctx.moveTo(ax.X(x), r.y); ctx.lineTo(ax.X(x), r.y + r.h); ctx.stroke(); }
    for (let y = Math.ceil(ax.y0 / sp.tickStep) * sp.tickStep; y <= ax.y1 + 1e-9; y += sp.tickStep) { ctx.beginPath(); ctx.moveTo(r.x, ax.Y(y)); ctx.lineTo(r.x + r.w, ax.Y(y)); ctx.stroke(); }
  }
  ctx.strokeStyle = C.structure; ctx.lineWidth = 3;
  const yAxisX = (ax.x0 <= 0 && 0 <= ax.x1 && !sp.xCategories) ? ax.X(0) : r.x;
  const xAxisY = (ax.y0 <= 0 && 0 <= ax.y1) ? ax.Y(0) : r.y + r.h;
  ctx.beginPath(); ctx.moveTo(r.x, xAxisY); ctx.lineTo(r.x + r.w, xAxisY); ctx.moveTo(yAxisX, r.y); ctx.lineTo(yAxisX, r.y + r.h); ctx.stroke();
  ctx.restore();
  if (sp.tickStep) {
    const fmt = v => Math.abs(v) < 1e-9 ? "0" : (Math.abs(v) < 1 ? v.toFixed(2).replace(/0+$/, "") : String(Math.round(v * 100) / 100));
    if (!sp.xCategories) for (let x = Math.ceil(ax.x0 / sp.tickStep) * sp.tickStep; x <= ax.x1 + 1e-9; x += sp.tickStep) if (Math.abs(x) > 1e-9) drawText(ctx, fmt(x), ax.X(x), Math.min(xAxisY + 24, r.y + r.h + 22), 24, C.muted, "center");
    for (let y = Math.ceil(ax.y0 / sp.tickStep) * sp.tickStep; y <= ax.y1 + 1e-9; y += sp.tickStep) if (Math.abs(y) > 1e-9 && sp.yRange[1] > 2) drawText(ctx, fmt(y), yAxisX - 12, ax.Y(y), 24, C.muted, "right");
  }
  if (sp.xCategories) sp.xCategories.forEach((c, i) => drawText(ctx, c, ax.X(i), r.y + r.h + 24, 28, C.muted, "center"));
  if (sp.xLabel) drawText(ctx, sp.xLabel, r.x + r.w, r.y + r.h + 54, 28, C.muted, "right");
  if (sp.yLabel) drawText(ctx, sp.yLabel, r.x + 8, r.y - 24, 28, C.muted, "left");
}
function drawElement(ctx, el, t) {
  const st = state(el.id, t);
  if (st.alpha <= 0.002) return;
  const ax = axesAt(t), s = st.spec, col = color(el.style), g = st.g;
  ctx.save();
  if (el.region === "stage") {
    const stage = LAY.stage;
    ctx.beginPath();
    ctx.rect(stage.x, stage.y, stage.w, stage.h);
    ctx.clip();
  }
  ctx.globalAlpha = clamp(st.alpha);
  ctx.strokeStyle = col; ctx.fillStyle = col; ctx.lineCap = "round"; ctx.lineJoin = "round";
  if (st.pulse > 0) { ctx.shadowColor = col; ctx.shadowBlur = 30 * st.pulse; }
  const lw = (s.weight === "bold" ? 9 : 6) * (1 + 0.5 * st.pulse);
  ctx.lineWidth = lw;
  if (s.dashed || el.style === "guess") ctx.setLineDash([18, 14]);
  const off = s.offsetPx || [0, 0];
  switch (el.primitive) {
    case "axes": drawAxes(ctx, s, ax); break;
    case "point": { const p = px(ax, resolve(s.at, t)); ctx.beginPath(); ctx.arc(p[0], p[1], 12 * (1 + .5 * st.pulse), 0, 7); ctx.fill(); break; }
    case "vector": case "segment": {
      const a = px(ax, resolve(s.from, t)), b0 = px(ax, resolve(s.to, t));
      const a2 = [a[0] + off[0], a[1] + off[1]], b = [lerp(a[0], b0[0], g) + off[0], lerp(a[1], b0[1], g) + off[1]];
      ctx.lineWidth = el.primitive === "segment" ? lw * .7 : lw;
      strokePath(ctx, [a2, b], 1);
      if (el.primitive === "vector") { ctx.setLineDash([]); arrow(ctx, a2, b, ctx.lineWidth); }
      break;
    }
    case "line": {
      const p = px(ax, s.through), q = px(ax, [s.through[0] + s.direction[0], s.through[1] + s.direction[1]]);
      const seg = clipLine(p, [q[0] - p[0], q[1] - p[1]], ax.r);
      if (seg) { ctx.lineWidth = 3; strokePath(ctx, seg, g); }
      break;
    }
    case "curve": { ctx.save(); const r = ax.r; ctx.beginPath(); ctx.rect(r.x, r.y - 4, r.w, r.h + 8); ctx.clip(); ctx.lineWidth = 5; strokePath(ctx, morphPoly(el, st, t), g); ctx.restore(); break; }
    case "region": {
      const pts = s.polygon ? s.polygon.map(p => px(ax, p)) : morphPoly(el, st, t);
      ctx.setLineDash([]);
      ctx.beginPath(); pts.forEach((p, i) => i ? ctx.lineTo(p[0], p[1]) : ctx.moveTo(p[0], p[1])); ctx.closePath();
      if (s.fill === false) { ctx.lineWidth = 3; ctx.stroke(); }
      else { ctx.globalAlpha *= 0.3; ctx.fill(); }
      break;
    }
    case "bar": {
      const half = (s.width || 0.6) / 2, x0 = ax.X(s.x - half) + off[0], x1 = ax.X(s.x + half) + off[0];
      const yb = ax.Y(s.base || 0), yt = ax.Y((s.base || 0) + s.height * g);
      if (el.style === "guess" || s.dashed) { ctx.lineWidth = 4; ctx.strokeRect(x0, yt, x1 - x0, yb - yt); }
      else {
        ctx.fillStyle = el.style === "muted" ? "rgba(82,81,78,.16)" : col;
        ctx.fillRect(x0, yt, x1 - x0, yb - yt);
        if (el.style === "muted") { ctx.setLineDash([]); ctx.lineWidth = 2; ctx.strokeStyle = "rgba(82,81,78,.45)"; ctx.strokeRect(x0, yt, x1 - x0, yb - yt); }
      }
      break;
    }
    case "brace": {
      const a = px(ax, s.from), b = px(ax, s.to), dx = b[0] - a[0], dy = b[1] - a[1], L = Math.hypot(dx, dy) || 1;
      const sgn = s.side === "left" ? -1 : 1, n = [sgn * dy / L, -sgn * dx / L], k = 22;
      const P = (f, h) => [lerp(a[0], b[0], f) + n[0] * h, lerp(a[1], b[1], f) + n[1] * h];
      ctx.lineWidth = 4; ctx.setLineDash([]);
      strokePath(ctx, [P(0, 6), P(0.03, k), P(0.47, k), P(0.5, k + 14), P(0.53, k), P(0.97, k), P(1, 6)], g);
      break;
    }
    case "label": {
      const p = px(ax, resolve(s.anchor, t)), size = s.sizePx || 36;
      drawText(ctx, s.text, p[0] + off[0], p[1] + off[1], size * (1 + .08 * st.pulse), col === C.subject ? C.subject : col, off[0] === 0 ? "center" : "left");
      break;
    }
    case "equation": {
      const r = LAY.rail, slotH = r.h / LAY.slots, y = r.y + (s.slot - 0.5) * slotH, size = s.sizePx || 48;
      ctx.save(); ctx.beginPath(); ctx.rect(r.x - 4, y - slotH / 2, (r.w + 8) * g, slotH); ctx.clip();
      drawText(ctx, s.text, r.x, y, size, col);
      ctx.restore();
      break;
    }
  }
  ctx.restore();
}
function wrap(ctx, text, size, width) {
  ctx.font = `500 ${size}px ${FONT}`;
  const words = text.split(/\s+/), lines = []; let cur = "";
  for (const w of words) { const next = cur ? cur + " " + w : w; if (ctx.measureText(next).width > width && cur) { lines.push(cur); cur = w; } else cur = next; }
  if (cur) lines.push(cur);
  return lines;
}
function drawCaption(ctx, shot, alpha) {
  if (!shot || alpha <= 0) return;
  const r = LAY.caption, size = shot.caption.sizePx, lines = wrap(ctx, shot.caption.text, size, r.w);
  ctx.save(); ctx.globalAlpha = alpha;
  lines.forEach((l, i) => drawText(ctx, l, r.x, r.y + size * 0.6 + i * size * 1.3, size, C.ink));
  ctx.restore();
}
function draw(ctx, t) {
  ctx.setLineDash([]); ctx.globalAlpha = 1; ctx.shadowBlur = 0;
  ctx.fillStyle = C.surface; ctx.fillRect(0, 0, LAY.W, LAY.H);
  for (const id of ORDER) drawElement(ctx, IDX[id].el, t);
  const i = shotIndex(t), s = DOC.shots[i], a = clamp((t - s.t0) / 0.3);
  if (i > 0 && a < 1) drawCaption(ctx, DOC.shots[i - 1], 1 - a);
  drawCaption(ctx, s, i === 0 ? 1 : a);

}
function shotIndex(t) { let i = 0; DOC.shots.forEach((s, k) => { if (t >= s.t0 - 1e-9) i = k; }); return i; }


function prepare(canvas, doc) {
  DOC = doc;
  LAY = layout(doc);
  index(doc);
  canvas.width = LAY.W;
  canvas.height = LAY.H;
  return time => draw(canvas.getContext("2d"), time);
}
