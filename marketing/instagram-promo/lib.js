// Mat Monkey promo: timeline engine and shared UI pieces.
// Everything renders from seek(t) as a pure function of time, so frame capture is deterministic.

/* ---------- easing (the design-system motion tokens) ---------- */
function bezier(x1, y1, x2, y2) {
  const cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx;
  const cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by;
  const sx = t => ((ax * t + bx) * t + cx) * t;
  const sy = t => ((ay * t + by) * t + cy) * t;
  const dx = t => (3 * ax * t + 2 * bx) * t + cx;
  return x => {
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    let t = x;
    for (let i = 0; i < 8; i++) {
      const e = sx(t) - x;
      if (Math.abs(e) < 1e-5) break;
      const d = dx(t);
      if (Math.abs(d) < 1e-6) break;
      t -= e / d;
    }
    return sy(Math.min(1, Math.max(0, t)));
  };
}
const E = {
  out: bezier(.2, .8, .2, 1),        // --ease-out
  inout: bezier(.65, 0, .35, 1),     // --ease-in-out
  bounce: bezier(.34, 1.56, .64, 1), // --ease-bounce
  in: bezier(.55, 0, .9, .4),
  lin: x => x,
};
const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const lerp = (a, b, k) => a + (b - a) * k;
const prog = (t, a, b) => clamp((t - a) / (b - a), 0, 1);
/** Eased 0→1 progress for an animation that starts at `a` and lasts `d` seconds. */
const tw = (t, a, d, ease = E.out) => ease(prog(t, a, a + d));
/** Press dip used for taps: 1 → .92 → 1 over 180ms. */
const dip = (t, at, depth = .08) => (t >= at && t < at + .18) ? 1 - depth * Math.sin(Math.PI * (t - at) / .18) : 1;
/** Bounce pop: 0 before, overshoots to ~1.08, settles at 1. */
const pop = (t, at, d = .42) => tw(t, at, d, E.bounce);

/* ---------- tiny DOM helpers ---------- */
const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];
function css(el, styles) {
  if (!el) return;
  for (const k in styles) {
    const v = styles[k];
    if (el.__s && el.__s[k] === v) continue;
    (el.__s || (el.__s = {}))[k] = v;
    el.style[k] = v;
  }
}
function show(el, on) { css(el, { display: on ? '' : 'none' }); }
function setText(el, text) { if (el && el.__t !== text) { el.__t = text; el.textContent = text; } }
function setHTML(el, html) { if (el && el.__h !== html) { el.__h = html; el.innerHTML = html; } }
function cls(el, name, on) { if (el && el.classList.contains(name) !== !!on) el.classList.toggle(name, !!on); }
const tf = (x = 0, y = 0, s = 1, r = 0) => `translate(${x.toFixed(2)}px,${y.toFixed(2)}px) scale(${s.toFixed(4)})${r ? ` rotate(${r.toFixed(2)}deg)` : ''}`;

/* ---------- icons, logo, monkeys ---------- */
function icon(name, size = 20, { stroke = 2, filled = false, color = 'currentColor', style = '' } = {}) {
  const body = (window.MM_ICONS || {})[name] || '';
  return `<svg class="ic" viewBox="0 0 24 24" width="${size}" height="${size}" fill="${filled ? color : 'none'}" stroke="${color}" stroke-width="${stroke}" stroke-linecap="round" stroke-linejoin="round" style="flex-shrink:0;${style}" aria-hidden="true">${body}</svg>`;
}
const ASSET = '../../assets/';
const mark = (h, extra = '') => `<img class="mark" src="${ASSET}brand/logo-mark.svg" alt="" style="height:${h}px;width:${(h * 228 / 256).toFixed(1)}px;${extra}">`;
/** Lockup built like the Logo component: mark left of the lowercase wordmark with a coral period. */
function lockup(markH, { ink = 'var(--ink-900)', dot = 'var(--accent)' } = {}) {
  const cap = markH / 1.7;
  const fs = cap / 0.7;
  return `<span class="lockup" style="display:inline-flex;align-items:center;gap:${(markH * .3).toFixed(1)}px">${mark(markH)}<span style="font:800 ${fs.toFixed(1)}px/1 var(--font-display);letter-spacing:-.045em;color:${ink};white-space:nowrap">mat monkey<span style="color:${dot}">.</span></span></span>`;
}

/** Port of MMMonkey.draw (Display.swift): a 200×200 grid, features in the fur color, white face. */
function monkey(look, size = 20) {
  const fur = `var(--${look.fur})`, face = 'var(--white)';
  const c = (x, y, r, f) => `<circle cx="${x}" cy="${y}" r="${r}" fill="${f}"/>`;
  const st = d => `<path d="${d}" fill="none" stroke="${fur}" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/>`;
  let s = '';
  if (look.hair === 'tuft') s += `<path d="M94 44C96 26 114 16 132 23C118 25 110 32 110 44Z" fill="${fur}"/>`;
  if (look.hair === 'mohawk') s += `<path d="M82 46L88 24L97 40L102 18L109 40L118 24L122 46Z" fill="${fur}" stroke="${fur}" stroke-width="6" stroke-linejoin="round"/>`;
  if (look.hair === 'topknot') s += c(100, 30, 15, fur);
  if (look.hair === 'curls') s += c(70, 54, 16, fur) + c(88, 42, 17, fur) + c(112, 42, 17, fur) + c(130, 54, 16, fur);
  s += c(36, 100, 23, fur) + c(164, 100, 23, fur) + c(31, 100, 10, face) + c(169, 100, 10, face);
  s += c(100, 100, 62, fur) + c(82, 96, 25, face) + c(118, 96, 25, face) + `<ellipse cx="100" cy="124" rx="36" ry="28" fill="${face}"/>`;
  if (look.hair === 'fringe') s += `<path d="M56 82Q80 68 100 86Q120 68 144 82L144 60L56 60Z" fill="${fur}"/>`;
  const eyes = (dx = 0) => c(84 + dx, 98, 7, fur) + c(116 + dx, 98, 7, fur);
  switch (look.mood) {
    case 'happy': s += eyes() + st('M86 128Q100 138 114 128'); break;
    case 'grin': s += st('M76 100Q84 90 92 100') + st('M108 100Q116 90 124 100') + st('M80 124Q100 146 120 124'); break;
    case 'focused': s += eyes() + st('M73 84L92 89') + st('M127 84L108 89') + st('M88 132L112 132'); break;
    case 'tired': s += st('M76 99L92 99') + st('M108 99L124 99') + st('M88 135Q100 128 112 135'); break;
    case 'side': s += eyes(5) + st('M88 133L112 129'); break;
    case 'tapped': s += eyes() + `<ellipse cx="100" cy="124" rx="7" ry="8" fill="none" stroke="${fur}" stroke-width="7"/>`; break;
  }
  return `<svg class="monkey" viewBox="0 0 200 200" width="${size}" height="${size}" style="flex-shrink:0;vertical-align:-0.18em" aria-hidden="true">${s}</svg>`;
}

/* ---------- people (sample crew) ---------- */
const PEOPLE = {
  me:    { first: 'Dani',  name: 'Dani Alves',  belt: 'purple', hue: 'coral', photo: 'media/av-dani.jpg', look: { mood: 'grin', fur: 'coral-700', hair: 'tuft' }, gym: 'Tidewater BJJ' },
  sarah: { first: 'Sarah', name: 'Sarah Lee',   belt: 'blue',   hue: 'sky',   photo: 'media/av-sarah.jpg', look: { mood: 'happy', fur: 'ink-900', hair: 'topknot' } },
  alex:  { first: 'Alex',  name: 'Alex Moreno', belt: 'white',  hue: 'mint',  look: { mood: 'focused', fur: 'mint-700', hair: 'curls' } },
  kenji: { first: 'Kenji', name: 'Kenji Ito',   belt: 'purple', hue: 'plum',  look: { mood: 'side', fur: 'plum-700', hair: 'mohawk' } },
  priya: { first: 'Priya', name: 'Priya Nair',  belt: 'blue',   hue: 'sun',   look: { mood: 'happy', fur: 'ink-500', hair: 'fringe' } },
  lena:  { first: 'Lena',  name: 'Lena Park',   belt: 'white',  hue: 'mint',  look: { mood: 'tapped', fur: 'sky-700', hair: 'clean' } },
  jamie: { first: 'Jamie', name: 'Jamie Cole',  belt: 'brown',  hue: 'plum',  look: { mood: 'tired', fur: 'ink-700', hair: 'fringe' } },
  marco: { first: 'Marco', name: 'Marco Silva', belt: 'black',  hue: 'coral', look: { mood: 'focused', fur: 'ink-900', hair: 'clean' } },
};
const HUE_INK = { sun: 'var(--sun-600)', mint: 'var(--mint-700)', sky: 'var(--sky-700)', plum: 'var(--plum-700)', coral: 'var(--coral-700)' };
const BELT = { white: 'var(--belt-white)', blue: 'var(--belt-blue)', purple: 'var(--belt-purple)', brown: 'var(--belt-brown)', black: 'var(--belt-black)' };

/** Avatar: photo or initials on the friend-hue tint, inside a belt-colored ring (Avatar.jsx). */
function avatar(id, size = 40, { ring = 'var(--bg-app)', belt = true, extra = '', attrs = '' } = {}) {
  const p = PEOPLE[id];
  const bw = belt ? Math.max(2, Math.round(size / 18)) : 0;
  const initials = p.name.split(' ').slice(0, size < 30 ? 1 : 2).map(w => w[0]).join('');
  const white = p.belt === 'white' ? `, inset 0 0 0 ${bw + 1}px rgba(29,27,24,.2)` : '';
  const inner = p.photo ? `<img src="${p.photo}" alt="">` : initials;
  return `<span class="av" ${attrs} style="width:${size}px;height:${size}px;padding:${bw ? bw + 2 : 0}px;background:${ring};box-shadow:${bw ? `inset 0 0 0 ${bw}px ${BELT[p.belt]}${white}` : 'none'};${extra}"><span class="av-in" style="background:var(--${p.hue}-100);color:${HUE_INK[p.hue]};font-size:${Math.round(size * .38)}px">${inner}</span></span>`;
}
function stack(ids, size = 28, ring = 'var(--white)') {
  return `<span class="stack">${ids.map((id, i) => avatar(id, size, { ring, belt: false, extra: `margin-left:${i ? -size * .32 : 0}px;box-shadow:0 0 0 2.5px ${ring}`, attrs: `data-id="${id}"` })).join('')}</span>`;
}
const nameMonkey = (id, size = 16) => `${PEOPLE[id].first} ${monkey(PEOPLE[id].look, size)}`;

/** Ticket stub: tinted date stub, dashed tear, punched notches (SessionTicket.swift). */
function ticket({ day, date, month, title, time, gym, hue = 'coral', people = [], host = 'You host', big = false, notch = 'var(--bg-app)', id = '' }) {
  const stub = big ? 96 : 84;
  return `<div class="ticket" ${id ? `id="${id}"` : ''}>
    <div class="stub" style="width:${stub}px;background:var(--${hue}-100);color:${HUE_INK[hue]}">
      <span class="d">${day}</span><span class="n" style="font-size:${big ? 48 : 40}px">${date}</span><span class="m">${month}</span>
    </div>
    <div class="tear"></div>
    <div class="tk-body">
      <div class="tk-title">${title}</div>
      <div class="tk-meta">${icon('clock', 14, { color: 'var(--text-tertiary)' })}<span>${time}</span>${icon('map-pin', 14, { color: 'var(--text-tertiary)', style: 'margin-left:4px' })}<span class="gym">${gym}</span></div>
      <div class="tk-foot"><span class="tk-stack">${stack(people, 28)}</span><span class="tk-host">${host}</span></div>
    </div>
    <i class="notch" style="left:${stub - 9}px;top:-9px;background:${notch}"></i><i class="notch" style="left:${stub - 9}px;bottom:-9px;background:${notch}"></i>
  </div>`;
}

/* ---------- phone furniture ---------- */
function statusBar(dark = false) {
  const c = dark ? 'var(--paper)' : 'var(--ink-900)';
  return `<div class="sb" style="color:${c}"><span>9:41</span><span class="sb-r"><span class="sig">${[5, 8, 11, 14].map(h => `<i style="height:${h}px"></i>`).join('')}</span><span class="bat"><i></i></span></span></div>`;
}
function appBar(title) {
  return `<div class="appbar">${mark(32)}<h1>${title}</h1><span class="hbtn">${icon('search', 20)}</span><span class="hbtn">${icon('bell', 20)}</span><span class="hbtn">${icon('qr-code', 20)}</span></div>`;
}
function tabBar(active) {
  const item = (ic, label) => `<span class="tab ${label === active ? 'on' : ''}">${icon(ic, 22, { stroke: label === active ? 2.5 : 2 })}<b>${label}</b></span>`;
  return `<div class="tabbar">${item('house', 'Activity')}${item('calendar', 'Training')}<span class="tab"><span class="plan">${icon('plus', 24, { stroke: 2.5 })}</span></span>${item('notebook-pen', 'Goals')}${item('user', 'Stats')}</div>`;
}
const toastHTML = (id, text, ic = 'circle-check', icColor = 'var(--mint-500)') => `<div class="toast" id="${id}">${icon(ic, 18, { color: icColor, stroke: 2.25 })}<span>${text}</span></div>`;

/** Drop-from-top ink toast, visible from `at` for `hold` seconds. */
function toastAt(el, t, at, hold = 1.8) {
  const k = tw(t, at, .32, E.bounce) * (1 - tw(t, at + hold, .25, E.in));
  css(el, { opacity: (Math.min(1, k * 1.4)).toFixed(3), transform: `translateX(-50%) translateY(${lerp(-70, 60, k).toFixed(1)}px)` });
}

/* ---------- the finger ---------- */
/** taps: [{t, x, y}] in phone points. Glides between close taps, presses on each. */
function fingerAt(el, ring, t, taps) {
  let prev = null, next = null;
  for (const tp of taps) { if (tp.t <= t) prev = tp; else { next = tp; break; } }
  const APP = .42, LEAVE = .5;
  let x = 0, y = 0, op = 0;
  if (prev && next && next.t - prev.t < 1.15) {
    const k = E.inout(prog(t, prev.t + .14, next.t - .06));
    x = lerp(prev.x, next.x, k); y = lerp(prev.y, next.y, k); op = 1;
  } else if (next && next.t - t < APP) {
    const k = E.out(prog(t, next.t - APP, next.t));
    x = next.x + lerp(70, 0, k); y = next.y + lerp(110, 0, k); op = k;
  } else if (prev && t - prev.t < LEAVE) {
    const k = prog(t, prev.t + .16, prev.t + LEAVE);
    x = prev.x + lerp(0, 50, E.in(k)); y = prev.y + lerp(0, 80, E.in(k)); op = 1 - k;
  }
  const press = prev ? dip(t, prev.t, .2) : 1;
  css(el, { opacity: op.toFixed(3), transform: `translate(${(x - 26).toFixed(1)}px,${(y - 26).toFixed(1)}px) scale(${press.toFixed(3)})` });
  if (prev && t - prev.t < .55 && op > 0) {
    const k = prog(t, prev.t, prev.t + .55);
    css(ring, { opacity: ((1 - k) * .9).toFixed(3), transform: `translate(${(prev.x - 26).toFixed(1)}px,${(prev.y - 26).toFixed(1)}px) scale(${lerp(.6, 2.1, E.out(k)).toFixed(3)})` });
  } else css(ring, { opacity: '0' });
}

/** Headline lines that rise out of a mask. lines: elements; inAt/outAt in scene time. */
function headlineAt(lines, t, inAt, outAt = 1e9, stagger = .09) {
  lines.forEach((el, i) => {
    const kin = tw(t, inAt + i * stagger, .55, E.out);
    const kout = tw(t, outAt + i * stagger * .6, .32, E.in);
    css(el, { transform: `translateY(${((1 - kin) * 105 - kout * 105).toFixed(2)}%)` });
  });
}

/** Types `full` into el between a and b, with a caret while typing. */
function typeAt(el, t, full, a, b, caret = true) {
  const n = Math.round(full.length * prog(t, a, b));
  const typing = t >= a - .3 && t < b + .5;
  const blink = Math.floor((t - a) * 2.2) % 2 === 0;
  setHTML(el, full.slice(0, n).replace(/&/g, '&amp;') + (caret && typing && (t < b || blink) ? '<i class="caret"></i>' : ''));
}
