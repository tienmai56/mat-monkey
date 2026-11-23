// Mat Monkey promo — 60s, 1080×1920, 120 BPM (one bar = 2s). Scene cuts land on bar lines.
// Storyboard: hook → plan & invite → notes & sharing → one-tap log → crew activity → open mats → end card.

const DURATION = 60;
const SCENES = [
  { id: 'hook',  start: 0,  end: 4,  bg: 'var(--sun-400)' },
  { id: 'plan',  start: 4,  end: 16, bg: 'var(--coral-100)', wipe: [540, 1920] },
  { id: 'notes', start: 16, end: 26, bg: 'var(--sun-100)',   wipe: [880, 420] },
  { id: 'log',   start: 26, end: 36, bg: 'var(--ink-900)',   wipe: [200, 1500], dark: true },
  { id: 'feed',  start: 36, end: 46, bg: 'var(--mint-100)',  wipe: [880, 1500] },
  { id: 'mats',  start: 46, end: 54, bg: 'var(--sky-100)',   wipe: [200, 420] },
  { id: 'outro', start: 54, end: 60, bg: 'var(--sun-400)',   wipe: [540, 1100] },
];
const SC = Object.fromEntries(SCENES.map(s => [s.id, s]));
const PHONE_SCALE = 1.5;

/** Sound cues collected for the soundtrack (absolute seconds). */
const SFX = [];
const cue = (type, t) => SFX.push({ type, t: +t.toFixed(3) });

const stage = $('#stage');

/* ================= headline blocks ================= */
function headBlock(chipIcon, chipText, versions, dark) {
  return `<div class="head">
    <span class="chip ${dark ? 'inv' : ''}">${icon(chipIcon, 30, { stroke: 2.5 })}${chipText}</span>
    ${versions.map((lines, v) => `<div class="h1" data-v="${v}">${lines.map(l => `<span class="ln"><span>${l}</span></span>`).join('')}</div>`).join('')}
  </div>`;
}

/* ================= layers (backgrounds + headlines) ================= */
const P_ = id => PEOPLE[id];
stage.innerHTML = `
<div class="layer" id="L-hook" style="background:${SC.hook.bg};z-index:1">
  <div style="position:absolute;left:0;right:0;top:196px;display:flex;justify-content:center" id="hookLock">${lockup(96)}</div>
  <div class="polaroid" id="pol0" style="left:70px;top:420px;width:470px;height:600px"><div class="ph"><img src="../../assets/photos/roll-gi.jpg" style="object-position:50% 60%"></div><span class="tape" style="top:36px;bottom:auto;left:-14px;transform:rotate(-4deg)">${icon('map-pin', 24, { stroke: 2.5 })}Tidewater BJJ</span></div>
  <div class="polaroid" id="pol1" style="left:540px;top:380px;width:470px;height:600px"><div class="ph"><img src="../../assets/photos/coach-help.jpg" style="object-position:50% 20%"></div><span class="tape" style="top:36px;bottom:auto;left:auto;right:-14px;transform:rotate(3deg)">${icon('map-pin', 24, { stroke: 2.5 })}North Shore Grappling</span></div>
  <div class="polaroid" id="pol2" style="left:210px;top:800px;width:660px;height:560px"><div class="ph"><img src="../../assets/photos/gym-throw.jpg"></div><span class="tape">${icon('map-pin', 24, { stroke: 2.5 })}Harbor Jiu-Jitsu</span></div>
  <div class="h1" id="hookH1" style="left:76px;right:76px;top:1420px;font-size:122px;text-align:center">
    <span class="ln"><span>Rolls are better</span></span><span class="ln"><span>with friends<em>.</em></span></span>
  </div>
</div>
<div class="layer" id="L-plan" style="background:${SC.plan.bg};z-index:2">${headBlock('calendar-plus', 'Plan a training', [['Pick a day.', 'Invite your <em>crew.</em>'], ['Your crew gets', 'the <em>invite.</em>']])}</div>
<div class="layer" id="L-notes" style="background:${SC.notes.bg};z-index:3">${headBlock('notebook-pen', 'Notes', [['Write down', 'what <em>clicked.</em>'], ['Share it with', 'your <em>partners.</em>']])}</div>
<div class="layer dark" id="L-log" style="background:${SC.log.bg};z-index:4">${headBlock('zap', 'Quick log', [['Trained today?', '<em>One tap.</em>'], ['Then count', 'what <em>landed.</em>']], true)}</div>
<div class="layer" id="L-feed" style="background:${SC.feed.bg};z-index:5">${headBlock('house', 'Activity', [['See your crew’s', '<em>training.</em>'], ['Cheer on', 'every <em>roll.</em>']])}</div>
<div class="layer" id="L-mats" style="background:${SC.mats.bg};z-index:6">${headBlock('map-pin', 'Open mats', [['Who’s going to', 'open <em>mat?</em>'], ['See who’s coming.', 'Join in <em>one tap.</em>']])}</div>
<div id="phoneWrap"><div class="phone" id="phone"><div class="island"></div>${statusBar()}<div class="homebar"></div></div><div id="fingerRing"></div><div id="finger"></div></div>
<div class="layer" id="L-outro" style="background:${SC.outro.bg};z-index:30">
  <div style="position:absolute;left:0;right:0;top:330px;display:flex;justify-content:center" id="outLock">${lockup(150)}</div>
  <div class="h1" id="outH1" style="left:60px;right:60px;top:600px;font-size:132px;text-align:center"><span class="ln"><span>Show up.</span></span><span class="ln"><span>Train <em>together.</em></span></span></div>
  <div class="featchips" id="outChips" style="top:960px;justify-content:center">
    <span class="fchip">${icon('calendar-plus', 32, { stroke: 2.5 })}Plan a training</span>
    <span class="fchip">${icon('notebook-pen', 32, { stroke: 2.5 })}Share notes</span>
    <span class="fchip">${icon('zap', 32, { stroke: 2.5 })}One-tap log</span>
    <span class="fchip">${icon('users', 32, { stroke: 2.5 })}Crew activity</span>
    <span class="fchip">${icon('map-pin', 32, { stroke: 2.5 })}Open mats</span>
  </div>
  <div style="position:absolute;left:0;right:0;top:1340px;display:flex;flex-direction:column;align-items:center;gap:34px" id="outCta">
    <span class="cta">Link in bio ${icon('arrow-left', 40, { stroke: 2.5, style: 'transform:rotate(90deg)' })}</span>
    <span class="url">mymatmonkey.com</span>
  </div>
</div>`;

const phone = $('#phone'), phoneWrap = $('#phoneWrap'), finger = $('#finger'), fingerRing = $('#fingerRing');
function addScreen(id, html) {
  const el = document.createElement('div');
  el.className = 'screen'; el.id = id; el.innerHTML = html;
  phone.insertBefore(el, $('.homebar', phone));
  return el;
}

/* ================= phone screens ================= */
// 1 · Plan a training (Dani)
const DAYS1 = [23, 24, 25, 26, 27, 28, 29], DAYS2 = [30, 1, 2, 3, 4, 5, 6];
const calCell = (d, i, row) => {
  const past = row === 0 && d < 26, today = row === 0 && d === 26;
  return `<span class="cd ${past ? 'past' : ''} ${today ? 'today' : ''}" data-d="${row}-${d}">${row === 1 && d === 1 ? '<span class="mo">DEC</span>' : ''}<i class="fill"></i><span class="num">${d}</span></span>`;
};
const RAIL = ['sarah', 'alex', 'kenji', 'priya', 'lena', 'jamie'];
const STREAK = { sarah: 8, alex: 5, kenji: 3 };
const scrPlan = addScreen('scr-plan', `<div class="body"><div class="scroll" id="planScroll">
  <div class="navbar"><span class="hbtn ghost">${icon('x', 22)}</span><span class="t">Plan a training</span><span style="width:44px"></span></div>
  <div class="title-field"><span class="v" id="planTitle">Jiu-Jitsu training</span><span class="clear" id="planClear">${icon('x', 14, { stroke: 2.5 })}</span></div>
  <div class="seg"><span class="on">Upcoming</span><span>Already happened</span></div>
  <div class="flabel">When<span class="hint" id="whenHint">Pick one or more days</span></div>
  <div class="card calcard">
    <div class="cal-h"><b>Nov 23 – Dec 6</b><span class="hbtn ghost" style="width:36px;height:36px;color:var(--ink-300)">${icon('chevron-left', 20)}</span><span class="hbtn ghost" style="width:36px;height:36px">${icon('chevron-right', 20)}</span></div>
    <div class="cal-wd">${'MTWTFSS'.split('').map(c => `<span>${c}</span>`).join('')}</div>
    <div class="cal-row">${DAYS1.map((d, i) => calCell(d, i, 0)).join('')}</div>
    <div class="cal-row">${DAYS2.map((d, i) => calCell(d, i, 1)).join('')}</div>
    <div class="cal-grab"><i></i></div>
  </div>
  <div class="chips">${['6:30 AM', '12:15 PM', '6:00 PM', '7:30 PM'].map((c, i) => `<span class="tchip" data-c="${i}">${c}</span>`).join('')}<span class="tchip">${icon('clock', 16)}Other</span></div>
  <div style="display:flex;align-items:center;gap:10px;padding:16px 16px 0;font:600 15px var(--font-body)">${icon('repeat-2', 20)}<span style="font:800 16px var(--font-display);letter-spacing:-.015em">Repeat</span><span style="margin-left:auto;color:var(--text-tertiary)">Doesn’t repeat</span>${icon('chevron-right', 18, { color: 'var(--text-tertiary)' })}</div>
  <div class="flabel">Location</div>
  <div class="field">${icon('map-pin', 20, { color: 'var(--text-tertiary)' })}<span>Tidewater BJJ</span></div>
  <div class="flabel">What are we working on?</div>
  <div class="card focuscard"><div class="frow"><span class="cbx"></span><div><b>Knee cut passing</b><span>Underhook first, then crossface</span></div></div></div>
  <div class="flabel">Invite friends<span class="hint" id="inviteHint">Streak friends first</span></div>
  <div class="rail">${RAIL.map(id => `<span class="rail-i" data-id="${id}"><i class="ring"></i>${avatar(id, 52)}<span class="chk">${icon('check', 13, { stroke: 3 })}</span>${STREAK[id] ? `<span class="fl">${icon('flame', 11, { filled: true, stroke: 1.5 })}${STREAK[id]}</span>` : ''}<span class="nm">${P_(id).first}</span></span>`).join('')}</div>
  <div class="flabel">Who can join</div>
  <div class="seg" style="margin-top:0"><span class="on">Friends</span><span>Invited people</span><span>Anyone with link</span></div>
  <div style="height:140px"></div>
</div></div>
<div class="footer"><div class="btn primary" id="planBtn"><span id="planBtnTxt">Create session</span></div></div>
${toastHTML('toastPlan', 'Invites sent to 3', 'send', 'var(--coral-300)')}`);

// 1b · Sarah's Notifications → Invites
const scrInvite = addScreen('scr-invite', `<div class="body">
  <div class="navbar"><span class="hbtn ghost">${icon('chevron-left', 24)}</span><span class="t">Notifications</span><span style="width:44px"></span></div>
  <div class="utabs"><span>All</span><span class="on">Invites <i class="count" style="font-style:normal">1</i></span></div>
  <div class="eyebrow">Waiting on you</div>
  <div class="card inv" id="invCard">
    <div style="display:flex;gap:12px;align-items:flex-start">
      <span class="mtile" style="background:var(--sky-100)">${monkey(P_('me').look, 40)}</span>
      <div style="flex:1;min-width:0">
        <div style="font:500 13px var(--font-body);color:var(--text-secondary)"><b style="color:var(--ink-900)">Dani</b> invited you · now</div>
        <div style="font:800 17px/1.2 var(--font-display);letter-spacing:-.015em;margin-top:4px">Saturday rolls</div>
        <div style="display:flex;align-items:center;gap:5px;font:500 13px var(--font-body);color:var(--text-secondary);margin-top:4px">${icon('map-pin', 14, { color: 'var(--text-tertiary)' })}Tidewater BJJ</div>
      </div>
    </div>
    <div class="btn secondary md" id="invView" style="margin-top:14px">View details</div>
  </div>
  <div class="eyebrow">You’re in</div>
  <div class="card inv" style="display:flex;gap:12px;align-items:center">
    <span class="mtile" style="background:var(--plum-100)">${monkey(P_('jamie').look, 40)}</span>
    <div style="flex:1;min-width:0"><div style="font:800 16px/1.2 var(--font-display);letter-spacing:-.015em">Leg-lock study group</div><div style="font:500 13px var(--font-body);color:var(--text-secondary);margin-top:4px">Tue, Dec 1 · 7:30 PM · North Shore Grappling</div></div>
    <span class="badge success">Going</span>
  </div>
</div>`);

// 1c · Session details (Sarah's view)
const GUESTS = [['me', 'Host'], ['sarah', 'Invited'], ['alex', 'Invited'], ['kenji', 'Invited']];
const scrSession = addScreen('scr-session', `<div class="body">
  <div class="navbar"><span class="hbtn ghost">${icon('chevron-left', 24)}</span><span class="t"></span><span class="hbtn ghost">${icon('ellipsis', 22)}</span></div>
  <div style="padding:4px 16px 0;position:relative">${ticket({ day: 'SAT', date: 28, month: 'Nov', title: 'Saturday rolls', time: '12:15 PM', gym: 'Tidewater BJJ', hue: 'sky', people: ['me'], host: 'by Dani', big: true, id: 'sesTicket' })}
    <span class="badge" id="sesInvBadge" style="position:absolute;right:30px;top:18px;background:var(--warning-tint);color:var(--sun-600)"><i style="width:6px;height:6px;border-radius:3px;background:var(--warning-500)"></i>Invite</span>
  </div>
  <div class="card" style="margin:14px 16px 0;padding:14px;font:400 15px/1.45 var(--font-body);color:var(--ink-800)">Rounds only, 45 min. Bring water, the mats get warm.</div>
  <div class="flabel" style="margin-top:18px">What we’re working on</div>
  <div style="display:flex;gap:8px;padding:0 16px"><span class="ftag" style="height:30px;line-height:30px;font-size:13px;background:var(--white);box-shadow:var(--shadow-card)">Knee cut passing</span></div>
  <div class="flabel" style="margin-top:18px">Guest list<span class="hint">4 people</span></div>
  <div class="card" style="margin:0 16px;padding:4px 14px">${GUESTS.map(([id, st]) => `<div style="display:flex;align-items:center;gap:12px;height:54px;${id !== 'me' ? 'box-shadow:inset 0 1px 0 var(--border-subtle)' : ''}">${avatar(id, 36, { ring: 'var(--white)' })}<span style="flex:1;font:700 15px var(--font-body);display:flex;align-items:center;gap:6px">${P_(id).name} ${monkey(P_(id).look, 18)}</span><span class="badge" data-st="${id}" style="background:var(--surface-sunken);color:var(--text-secondary)">${st}</span></div>`).join('')}</div>
</div>
<div class="footer white" style="display:flex;gap:10px"><div class="btn secondary" style="flex:1">Decline</div><div class="btn primary" id="sesAccept" style="flex:1.4">Accept</div></div>
${toastHTML('toastIn', 'You’re in. See you on the mat.')}`);

// 2 · Goal page with notes (Dani)
const NOTE3 = 'Kill the far-side frame before I commit.';
const scrGoal = addScreen('scr-goal', `<div class="body">
  <div class="navbar"><span class="hbtn ghost">${icon('chevron-left', 24)}</span><span class="t"></span><span class="hbtn ghost" id="goalShare">${icon('share-2', 22)}</span><span class="hbtn ghost">${icon('ellipsis', 22)}</span></div>
  <div class="gname">Knee cut passing</div>
  <div class="gmeta">${icon('calendar', 15, { color: 'var(--text-tertiary)' })}Next: Sat with Sarah and Alex</div>
  <div class="flabel" style="font-size:18px;margin-top:22px">Break it down</div>
  <div class="card part">
    <div class="part-h">Entry<span class="n" id="noteCount">2 notes</span></div>
    <div class="note"><span class="k">1</span><p>Underhook first, then crossface.</p></div>
    <div class="note"><span class="k">2</span><p>Knee slides across the thigh, heel to the mat.</p></div>
    <div class="note" id="note3"><span class="k">3</span><p id="note3Txt"></p></div>
    <div class="refs"><span class="reflink">${icon('link', 13)}youtube.com</span><span class="refph"><img src="../../assets/photos/floor-drill.jpg"><span class="pl">${icon('play', 18, { filled: true, color: 'var(--white)' })}</span></span><span class="refph"><img src="../../assets/photos/bw-sweep.jpg"></span></div>
  </div>
  <div class="card part">
    <div class="part-h">Finish<span class="n">1 note</span></div>
    <div class="note"><span class="k">1</span><p>Pin the hip, walk the knee out, then settle.</p></div>
  </div>
</div>
<div class="scrim" id="goalScrim"></div>
<div class="sheet" id="goalSheet"><div class="grab"></div>
  <div style="padding:14px 18px 0"><div style="font:800 22px/1.15 var(--font-display);letter-spacing:-.02em">Share Knee cut passing</div>
  <div style="font:400 14px/1.4 var(--font-body);color:var(--text-secondary);margin-top:6px">Everything goes along: notes, photos and links. It’s read-only, and your saved edits come through.</div></div>
  <div class="flabel" style="margin:18px 0 10px;padding:0 18px">Training partners</div>
  <div class="partners">${['sarah', 'alex', 'kenji', 'priya', 'lena'].map(id => `<span class="partner" data-id="${id}"><i class="ring"></i>${avatar(id, 56, { ring: 'var(--white)' })}<span class="chk">${icon('check', 13, { stroke: 3 })}</span><span class="nm">${P_(id).first}</span></span>`).join('')}</div>
  <div style="display:flex;align-items:center;gap:10px;margin:18px 18px 0;height:44px;font:700 15px var(--font-body)">${icon('link', 20)}Copy a link to this goal</div>
  <div style="display:flex;align-items:center;gap:8px;margin:2px 18px 0;font:400 13px var(--font-body);color:var(--text-tertiary)">${icon('lock', 14)}The link needs a Mat Monkey account.</div>
  <div style="padding:16px 16px 34px"><div class="btn primary" id="shareBtn"><span id="shareBtnTxt">Share</span></div></div>
</div>
${toastHTML('toastShared', 'Shared with Sarah and Kenji')}`);

// 2b · Shared goal (Sarah's view)
const scrShared = addScreen('scr-shared', `<div class="body">
  <div class="navbar"><span class="hbtn ghost">${icon('chevron-left', 24)}</span><span class="t">Shared goal</span><span style="width:44px"></span></div>
  <div class="from" style="background:var(--sky-100)">
    <span style="position:relative;display:inline-flex">${avatar('me', 44, { ring: 'var(--sky-100)', belt: false })}<span style="margin-left:-13px;display:inline-flex">${avatar('sarah', 44, { ring: 'var(--sky-100)', belt: false })}</span><i style="position:absolute;left:50%;bottom:-4px;width:22px;height:10px;margin-left:-11px;border-radius:4px;background:var(--sky-500);box-shadow:0 0 0 2px var(--sky-100)"></i></span>
    <div><div style="font:700 15px/1.3 var(--font-body);color:var(--ink-900)">Dani Alves shared a goal with you</div><div style="font:500 13px var(--font-body);color:var(--sky-700);margin-top:2px">Purple belt · Tidewater BJJ · now</div></div>
  </div>
  <div class="gname" style="margin-top:14px">Knee cut passing</div>
  <div class="gmeta">${icon('lock', 14, { color: 'var(--text-tertiary)' })}Dani’s notes · read-only</div>
  <div class="card part" style="margin-top:16px">
    <div class="part-h">Entry<span class="n">3 notes</span></div>
    <div class="note"><span class="k">1</span><p>Underhook first, then crossface.</p></div>
    <div class="note"><span class="k">2</span><p>Knee slides across the thigh, heel to the mat.</p></div>
    <div class="note"><span class="k">3</span><p>${NOTE3}</p></div>
    <div class="refs"><span class="reflink">${icon('link', 13)}youtube.com</span><span class="refph"><img src="../../assets/photos/floor-drill.jpg"><span class="pl">${icon('play', 18, { filled: true, color: 'var(--white)' })}</span></span><span class="refph"><img src="../../assets/photos/bw-sweep.jpg"></span></div>
  </div>
</div>
<div class="footer white"><div style="text-align:center;font:400 13px var(--font-body);color:var(--text-secondary);margin-bottom:12px">Lands in Goals under Shared. Dani’s edits come through.</div>
  <div style="display:flex;gap:10px"><div class="btn secondary" style="flex:1">Decline</div><div class="btn primary" id="addGoal" style="flex:1.6">Add to my goals</div></div></div>
${toastHTML('toastGoal', 'Knee cut passing is in Shared')}`);

// 3–5 · Activity (Dani): This week, open mats, coming up, posts
const WEEK = [['M', 23, 'logged'], ['T', 24, 'logged'], ['W', 25, ''], ['T', 26, 'today'], ['F', 27, 'future'], ['S', 28, 'future planned'], ['S', 29, 'future']];
const OPEN_MATS = [
  ['SUN', 29, 'Sunday open mat', '11:00 AM · Rogue Jiu-Jitsu · Gi and no-gi', 'repeat-2', 'Every Sunday'],
  ['SUN', 29, 'No-gi open mat', '5:00 PM · Harbor Jiu-Jitsu · No-gi', 'repeat-2', 'Every Sunday'],
  ['WED', 2, 'Holiday open mat', '10:00 AM · North Shore · Gi', 'calendar', 'One-off'],
];
function postHTML(n, { org, withTxt, when, photo, pos = '50% 50%', gym, title, tags = [], caption, likes, comments, profiles, cmt, ppl }) {
  return `<article class="post" id="post${n}">
    <div class="post-h">${avatar(org, 42, { ring: 'var(--white)' })}<div class="who"><b>${P_(org).first}</b> ${monkey(P_(org).look, 18)} trained with ${withTxt}<div class="when">${when}</div></div><span class="hbtn ghost" style="width:36px;height:36px">${icon('ellipsis', 20)}</span></div>
    <div class="photo" id="photo${n}"><img src="../../assets/photos/${photo}.jpg" style="object-position:${pos}"><span class="tape" style="left:12px;bottom:14px;transform:rotate(-3deg)">${icon('map-pin', 13, { stroke: 2.5 })}${gym}</span><span style="position:absolute;right:12px;bottom:12px">${stack(ppl, 30, '#fff')}</span><span class="burst" id="burst${n}">${icon('heart', 96, { filled: true, color: 'var(--white)', stroke: 1.5 })}</span></div>
    <div class="post-t">${title}</div>
    ${tags.length ? `<div class="focus-tags"><span class="nb">${icon('notebook-pen', 13)}</span>${tags.map(t => `<span class="ftag">${t}</span>`).join('')}</div>` : ''}
    <p class="cap">${caption}</p>
    <div class="acts"><span class="act" id="like${n}"><span class="h0">${icon('heart', 24)}</span><span class="h1f" style="position:absolute;inset:0;display:grid;place-items:center;opacity:0">${icon('heart', 24, { filled: true, color: 'var(--accent)' })}</span></span><span class="actn" id="likeN${n}" data-n="${likes}">${likes}</span><span class="act">${icon('message-circle', 24)}</span><span class="actn">${comments}</span><span class="act">${icon('share-2', 22)}</span><span class="prof">${icon('users', 15)}On ${profiles} profiles</span></div>
    ${cmt ? `<div class="cmt">${cmt}</div>` : ''}
  </article>`;
}
const scrAct = addScreen('scr-act', `<div class="body"><div class="scroll" id="actScroll">
  ${appBar('Activity')}
  <div class="week" id="week">
    <div class="week-h"><strong>This week</strong>
      <div class="week-sub"><div id="wkA" style="color:var(--ink-200)">Tap a day you trained. It counts right away.</div>
      <div id="wkB" style="opacity:0;color:var(--paper);font-weight:600">${icon('circle-check', 15, { color: 'var(--coral-300)' })}Training logged<span class="wk-undo">Undo</span></div></div>
    </div>
    <div class="days">${WEEK.map(([w, d, c]) => `<div class="day ${c}" data-d="${d}"><span class="wd">${w}</span><span class="disc"><i class="fill"></i><span class="num">${d}</span></span>${c.includes('planned') ? `<span class="calb">${icon('calendar', 11, { stroke: 2.5 })}</span>` : ''}</div>`).join('')}</div>
    <div class="legend">${icon('calendar', 12)}= You have a planned session</div>
    <div class="follow" id="follow"><div class="follow-in">
      <div id="folA" style="display:flex;align-items:center;width:100%"><span class="notnow">Not now</span><span class="logtech" id="logTech"><i class="pulse" id="ltPulse"></i>${icon('plus', 16, { stroke: 2.5 })}Log techniques</span></div>
      <div id="folB" style="display:none;align-items:center;width:100%"><span class="hitsum">${icon('check', 16, { color: 'var(--coral-300)', stroke: 2.5 })}Armbar ×2 · Back take</span><span class="logtech" style="margin-left:auto;height:32px">Edit</span></div>
    </div></div>
  </div>
  <div class="eyebrow" id="matsHead">${icon('map-pin', 20)}Open mats in town<span class="r">See all 5</span></div>
  <div class="card" style="margin:0 16px" id="matsCard">${OPEN_MATS.map(([d, n, t, m, ic, r], i) => `<div class="omrow" data-i="${i}"><span class="dtile"><span class="d">${d}</span><span class="n">${n}</span></span><div style="flex:1;min-width:0"><div class="t">${t}</div><div class="m">${m}</div><div class="r">${icon(ic, 13)}${r}</div></div>${i === 1 ? '<span class="badge success">Going</span>' : ''}</div>`).join('')}</div>
  <div style="padding:10px 16px 0;font:400 13px var(--font-body);color:var(--text-secondary)">Your gym runs one? <b style="color:var(--text-link)">Add an open mat</b></div>
  <div class="eyebrow" id="comingHead">${icon('calendar', 20)}Coming up</div>
  <div style="padding:0 16px">${ticket({ day: 'SAT', date: 28, month: 'Nov', title: 'Saturday rolls', time: '12:15 PM', gym: 'Tidewater BJJ', hue: 'coral', people: ['me', 'sarah', 'alex'] })}</div>
  <div class="eyebrow" id="feedHead">${icon('house', 20)}Activity</div>
  ${postHTML(1, { org: 'sarah', withTxt: 'You & Alex', when: 'Wed, Nov 25 · 1d', photo: 'roll-gi', pos: '50% 62%', gym: 'Tidewater BJJ', title: 'Sunday no-gi rounds', tags: ['Knee cut', 'Leg drag'], caption: 'Six rounds, zero ego. Alex finally hit that knee cut and won’t stop talking about it.', likes: 24, comments: 2, profiles: 3, ppl: ['sarah', 'me', 'alex'], cmt: '<b>Alex</b> Took me four months. Worth it.' })}
  ${postHTML(2, { org: 'jamie', withTxt: 'Priya & Marco', when: 'Tue, Nov 24 · 2d', photo: 'coach-help', pos: '50% 30%', gym: 'North Shore Grappling', title: 'Leg drag drilling', tags: ['Leg drag'], caption: 'Slow reps, then positional rounds. Priya was a menace.', likes: 13, comments: 1, profiles: 3, ppl: ['jamie', 'priya', 'marco'], cmt: '<b>Priya</b> Hips sore in the best way' })}
  ${postHTML(3, { org: 'alex', withTxt: 'You & Sarah', when: 'Mon, Nov 23 · 3d', photo: 'gym-throw', gym: 'Tidewater BJJ', title: 'Early bird no-gi', caption: '6am crew. Takedown day.', likes: 9, comments: 0, profiles: 3, ppl: ['alex', 'me', 'sarah'] })}
  <div style="height:120px"></div>
</div></div>
${tabBar('Activity')}
<div class="scrim" id="logScrim"></div>
<div class="sheet" id="logSheet"><div class="grab"></div>
  <div style="padding:14px 18px 0"><div style="font:800 22px/1.15 var(--font-display);letter-spacing:-.02em">What landed on Thursday?</div>
  <div style="font:400 14px/1.4 var(--font-body);color:var(--text-secondary);margin-top:6px">Subs, sweeps, passes. Optional, and it saves as you tap.</div></div>
  <div style="padding:8px 18px 0">${['Heel hook', 'Back take', 'Armbar'].map((n, i) => `<div class="techrow" data-i="${i}"><b>${n}</b><span class="pm">${icon('minus', 20, { stroke: 2.25 })}</span><span class="cnt" id="cnt${i}"><span>0</span></span><span class="pm" data-plus="${i}">${icon('plus', 20, { stroke: 2.25 })}</span></div>`).join('')}
  <div style="display:flex;align-items:center;justify-content:space-between;height:52px"><span style="display:flex;align-items:center;gap:6px;font:700 15px var(--font-display);color:var(--text-link)">${icon('plus', 18, { stroke: 2.5 })}Add technique</span><span class="saved" id="savedNote" style="opacity:0">${icon('circle-check', 15)}Saved to Stats</span></div></div>
  <div style="padding:6px 16px 34px"><div class="btn inverse" id="logDone">Done</div></div>
</div>`);

// 5b · Open mat details
const COMING = ['sarah', 'alex', 'kenji', 'priya'];
const scrMat = addScreen('scr-mat', `<div class="body">
  <div class="navbar"><span class="hbtn ghost">${icon('chevron-left', 24)}</span><span class="t"></span><span class="hbtn ghost">${icon('ellipsis', 22)}</span></div>
  <div style="padding:4px 16px 0">${ticket({ day: 'SUN', date: 29, month: 'Nov', title: 'Sunday open mat', time: '11:00 AM', gym: 'Rogue Jiu-Jitsu', hue: 'coral', people: ['marco', 'sarah', 'alex'], host: 'by Marco', big: true })}</div>
  <div class="card info">
    <div class="info-r">${icon('map-pin', 18, { color: 'var(--text-tertiary)' })}Rogue Jiu-Jitsu · San Francisco</div>
    <div class="info-r">${icon('repeat-2', 18, { color: 'var(--text-tertiary)' })}Every Sunday · 11:00 AM</div>
    <div class="info-r">${icon('shirt', 18, { color: 'var(--text-tertiary)' })}Gi and no-gi</div>
  </div>
  <div class="flabel" style="margin-top:18px">What’s available</div>
  <div class="amen"><span>${icon('shower-head', 16)}Showers</span><span>${icon('shirt', 16)}Gi loan</span><span>${icon('square-parking', 16)}Parking</span></div>
  <div class="flabel" style="margin-top:18px">Who’s coming<span class="hint" id="comingCount">10 going</span></div>
  <div class="card coming">
    <div class="coming-row" id="comingRow">${avatar('me', 44, { ring: 'var(--white)', extra: 'margin-right:-10px', attrs: 'data-id="me"' })}${COMING.map(id => avatar(id, 44, { ring: 'var(--white)', extra: 'margin-right:-10px', attrs: `data-id="${id}"` })).join('')}<span class="more" style="margin-left:16px;height:32px;padding:0 10px;border-radius:16px;background:var(--surface-sunken);font:700 13px/32px var(--font-body);color:var(--text-secondary)">+6</span></div>
    <div class="coming-txt" id="comingTxt"></div>
    <div style="font:400 12px var(--font-body);color:var(--text-tertiary);margin-top:10px">Added by Marco. Checked by Mat Monkey.</div>
  </div>
</div>
<div class="footer white">
  <div class="btn primary" id="joinBtn">Join open mat</div>
  <div id="goingRow" style="display:none;gap:10px"><div class="btn" style="flex:1.3;background:var(--success-tint);color:var(--mint-700)">${icon('check', 20, { stroke: 2.5 })}You’re going</div><div class="btn ghost" style="flex:1;color:var(--text-secondary)">Can’t make it</div></div>
</div>
${toastHTML('toastMat', 'You’re in. See you on the mat.')}`);

/* ================= measuring tap targets ================= */
/** Center of el in phone points, measured once with all transforms neutral. */
function center(el, root) {
  let x = 0, y = 0, n = el;
  while (n && n !== root) { x += n.offsetLeft; y += n.offsetTop; n = n.offsetParent; }
  return { x: x + el.offsetWidth / 2, y: y + el.offsetHeight / 2, top: y };
}
const M = {};
function measure() {
  const screens = $$('.screen', phone);
  screens.forEach(s => { s.style.display = 'block'; });
  const neutral = $$('.scroll,.sheet', phone);
  const saved = neutral.map(el => el.style.transform);
  neutral.forEach(el => { el.style.transform = 'none'; });
  const c = (key, el, root) => { M[key] = center(el, root); };
  c('planClear', $('#planClear'), scrPlan);
  c('sat', $('[data-d="0-28"]', scrPlan), scrPlan);
  c('chip1215', $('[data-c="1"]', scrPlan), scrPlan);
  RAIL.slice(0, 3).forEach(id => c('rail-' + id, $(`.rail-i[data-id="${id}"] .av`, scrPlan), scrPlan));
  c('inviteLabel', $('#inviteHint', scrPlan), scrPlan);
  c('planBtn', $('#planBtn'), scrPlan);
  c('invView', $('#invView'), scrInvite);
  c('sesAccept', $('#sesAccept'), scrSession);
  c('goalShare', $('#goalShare'), scrGoal);
  ['sarah', 'kenji'].forEach(id => c('partner-' + id, $(`.partner[data-id="${id}"] .av`, scrGoal), scrGoal));
  c('shareBtn', $('#shareBtn'), scrGoal);
  c('addGoal', $('#addGoal'), scrShared);
  c('day26', $('[data-d="26"] .disc', scrAct), scrAct);
  c('logTechA', $('#logTech'), scrAct);
  c('plus2', $('[data-plus="2"]', scrAct), scrAct);
  c('plus1', $('[data-plus="1"]', scrAct), scrAct);
  c('logDone', $('#logDone'), scrAct);
  c('matsHead', $('#matsHead'), scrAct);
  c('comingHead', $('#comingHead'), scrAct);
  c('feedHead', $('#feedHead'), scrAct);
  [1, 2, 3].forEach(n => { c('post' + n, $('#post' + n), scrAct); c('photo' + n, $('#photo' + n), scrAct); c('like' + n, $('#like' + n), scrAct); });
  c('mat0', $('.omrow[data-i="0"]', scrAct), scrAct);
  c('joinBtn', $('#joinBtn'), scrMat);
  neutral.forEach((el, i) => { el.style.transform = saved[i]; });
  screens.forEach(s => { s.style.display = 'none'; });
  // The follow-up row starts collapsed: anything measured below it moves up by its open height later.
}

/* ================= per-scene renderers (lt = seconds into scene) ================= */
const TAPS = {}; // scene id → [{t,x,y}] (scene time)
const show1 = (scr) => { css(scr, { display: 'block' }); };

function renderHook(lt) {
  const L = $('#L-hook');
  [-0.12, 0.38, 0.88].forEach((at, i) => {
    const el = $('#pol' + i);
    const k = tw(lt, at, .5, E.bounce), ko = tw(lt, at, .12, E.lin);
    const rot = [-7, 6, -2][i];
    const drift = Math.sin(lt * 1.3 + i * 1.7) * 6 * prog(lt, at + .5, at + 1.2);
    css(el, { opacity: ko.toFixed(3), transform: `translateY(${(lerp(-90, 0, k) + drift).toFixed(1)}px) scale(${lerp(1.35, 1, k).toFixed(4)}) rotate(${lerp(rot * 2.2, rot, k).toFixed(2)}deg)` });
  });
  headlineAt($$('#hookH1 .ln>span'), lt, 1.45, 1e9, .12);
  const kl = tw(lt, 2.35, .45, E.bounce);
  css($('#hookLock'), { opacity: Math.min(1, kl * 2).toFixed(3), transform: `translateY(${lerp(30, 0, kl).toFixed(1)}px) scale(${lerp(.85, 1, kl).toFixed(4)})` });
  return L;
}

function chipAt(layer, lt) {
  const k = tw(lt, .02, .4, E.bounce);
  css($('.chip', layer), { opacity: Math.min(1, k * 2).toFixed(3), transform: `scale(${lerp(.6, 1, k).toFixed(4)})` });
}
function versionsAt(layer, lt, swaps) {
  // swaps: [inAt0, swap1, swap2...]; version v is in from swaps[v] until swaps[v+1]
  $$('.h1', layer).forEach((h, v) => {
    // the outgoing lines finish leaving before the next version rises
    const inAt = swaps[v], outAt = swaps[v + 1] !== undefined ? swaps[v + 1] - .4 : 1e9;
    show(h, lt >= inAt - .05 && lt < outAt + .5);
    headlineAt($$('.ln>span', h), lt, inAt, outAt);
  });
}

/* ---- 1 · plan ---- */
TAPS.plan = () => [
  { t: .9, ...M.planClear },
  { t: 2.2, ...M.sat },
  { t: 2.75, ...M.chip1215 },
  { t: 4.2, x: M['rail-sarah'].x, y: M['rail-sarah'].y - 230 },
  { t: 4.6, x: M['rail-alex'].x, y: M['rail-alex'].y - 230 },
  { t: 5.0, x: M['rail-kenji'].x, y: M['rail-kenji'].y - 230 },
  { t: 5.75, ...M.planBtn },
  { t: 8.7, ...M.invView },
  { t: 10.15, ...M.sesAccept },
];
function renderPlan(lt) {
  const L = $('#L-plan');
  chipAt(L, lt);
  versionsAt(L, lt, [.15, 7.25]);
  const sarahSide = lt >= 7.35;
  if (!sarahSide) {
    show1(scrPlan);
    // title: clear then type
    const title = $('#planTitle');
    if (lt < .9) setHTML(title, 'Jiu-Jitsu training');
    else typeAt(title, lt, 'Saturday rolls', 1.05, 1.8);
    css($('#planClear'), { opacity: lt < .9 || lt > 1.0 ? '1' : '0.4' });
    // calendar pick
    const k = pop(lt, 2.2);
    const sat = $('[data-d="0-28"]', scrPlan);
    css($('.fill', sat), { transform: `scale(${k.toFixed(4)})` });
    css($('.num', sat), { color: lt >= 2.26 ? 'var(--paper)' : '' });
    setText($('#whenHint'), lt >= 2.2 ? 'Sat, Nov 28' : 'Pick one or more days');
    cls($('[data-c="1"]', scrPlan), 'on', lt >= 2.75);
    css($('[data-c="1"]', scrPlan), { transform: `scale(${dip(lt, 2.75, .1).toFixed(3)})` });
    // scroll to invites
    css($('#planScroll'), { transform: `translateY(${(-230 * tw(lt, 3.2, .75, E.inout)).toFixed(1)}px)` });
    // picks
    const picks = [['sarah', 4.2], ['alex', 4.6], ['kenji', 5.0]];
    let n = 0;
    picks.forEach(([id, at]) => {
      const it = $(`.rail-i[data-id="${id}"]`, scrPlan);
      const on = lt >= at; if (on) n++;
      const kp = pop(lt, at);
      css($('.ring', it), { opacity: on ? '1' : '0', transform: `scale(${lerp(.8, 1, kp).toFixed(3)})` });
      css($('.chk', it), { transform: `scale(${kp.toFixed(4)})` });
      css($('.fl', it), { opacity: on ? '0' : '1' });
      css($('.av', it), { transform: `scale(${dip(lt, at, .1).toFixed(3)})` });
    });
    setText($('#inviteHint'), n ? `${n} picked` : 'Streak friends first');
    setText($('#planBtnTxt'), n ? `Send invites to ${n}` : 'Create session');
    const pressed = lt >= 5.75 && lt < 5.95;
    css($('#planBtn'), { transform: `translateY(${pressed ? 2 : 0}px)`, boxShadow: pressed ? '0 1px 0 var(--accent-shade)' : '' });
    toastAt($('#toastPlan'), lt, 6.0, 1.05);
  } else if (lt < 8.75) {
    show1(scrInvite);
    css($('#invView'), { transform: `scale(${dip(lt, 8.7, .05).toFixed(3)})` });
  }
  if (lt >= 8.75) {
    show1(scrInvite);
    show1(scrSession);
    const k = tw(lt, 8.75, .38, E.out);
    css(scrSession, { transform: `translateX(${lerp(390, 0, k).toFixed(1)}px)`, boxShadow: '-20px 0 40px rgba(29,27,24,.12)' });
    css(scrInvite, { transform: `translateX(${lerp(0, -90, k).toFixed(1)}px)` });
    const acc = lt >= 10.15;
    const pressed = lt >= 10.15 && lt < 10.33;
    css($('#sesAccept'), { transform: `translateY(${pressed ? 2 : 0}px)`, boxShadow: pressed ? '0 1px 0 var(--accent-shade)' : '' });
    const b = $('[data-st="sarah"]', scrSession);
    setText(b, acc ? 'Going' : 'Invited');
    css(b, { background: acc ? 'var(--success-tint)' : 'var(--surface-sunken)', color: acc ? 'var(--mint-700)' : 'var(--text-secondary)', transform: `scale(${acc ? pop(lt, 10.2).toFixed(4) : 1})` });
    css($('#sesInvBadge'), { opacity: acc ? '0' : '1' });
    const stk = $('#sesTicket .tk-stack');
    if (acc && !stk.__acc) { stk.__acc = true; stk.innerHTML = stack(['me', 'sarah'], 28); }
    if (!acc && stk.__acc) { stk.__acc = false; stk.innerHTML = stack(['me'], 28); }
    const sa = $('[data-id="sarah"]', stk);
    if (sa) css(sa, { transform: `scale(${pop(lt, 10.25).toFixed(4)})` });
    toastAt($('#toastIn'), lt, 10.3, 1.4);
  } else {
    css(scrSession, { transform: 'translateX(390px)' });
    css(scrInvite, { transform: 'none' });
  }
}

/* ---- 2 · notes ---- */
TAPS.notes = () => [
  { t: 3.0, ...M.goalShare },
  { t: 4.0, ...M['partner-sarah'] },
  { t: 4.45, ...M['partner-kenji'] },
  { t: 5.2, ...M.shareBtn },
  { t: 8.4, ...M.addGoal },
];
function renderNotes(lt) {
  const L = $('#L-notes');
  chipAt(L, lt);
  versionsAt(L, lt, [.15, 3.3]);
  if (lt < 6.85) {
    show1(scrGoal);
    const kn = pop(lt, .7);
    css($('#note3'), { opacity: Math.min(1, kn * 2).toFixed(3), transform: `translateY(${lerp(8, 0, kn).toFixed(1)}px)` });
    typeAt($('#note3Txt'), lt, NOTE3, .95, 2.55);
    setText($('#noteCount'), lt >= .7 ? '3 notes' : '2 notes');
    css($('#goalShare'), { transform: `scale(${dip(lt, 3.0, .14).toFixed(3)})` });
    const ks = tw(lt, 3.12, .42, E.out) * (1 - tw(lt, 5.32, .32, E.in));
    css($('#goalSheet'), { transform: `translateY(${lerp(110, 0, ks).toFixed(2)}%)` });
    css($('#goalScrim'), { opacity: ks.toFixed(3) });
    let n = 0;
    [['sarah', 4.0], ['kenji', 4.45]].forEach(([id, at]) => {
      const it = $(`.partner[data-id="${id}"]`, scrGoal);
      const on = lt >= at; if (on) n++;
      const kp = pop(lt, at);
      css($('.ring', it), { opacity: on ? '1' : '0' });
      css($('.chk', it), { transform: `scale(${kp.toFixed(4)})` });
      css($('.av', it), { transform: `scale(${dip(lt, at, .1).toFixed(3)})` });
    });
    setText($('#shareBtnTxt'), n === 0 ? 'Share' : n === 1 ? 'Share with Sarah' : 'Share with 2 partners');
    const pressed = lt >= 5.2 && lt < 5.38;
    css($('#shareBtn'), n === 0 ? { background: 'var(--ink-100)', color: 'var(--ink-400)', boxShadow: 'none', transform: 'none' }
      : { background: '', color: '', boxShadow: pressed ? '0 1px 0 var(--accent-shade)' : '', transform: `translateY(${pressed ? 2 : 0}px)` });
    toastAt($('#toastShared'), lt, 5.5, 1.0);
  } else {
    show1(scrShared);
    const pressed = lt >= 8.4 && lt < 8.58;
    css($('#addGoal'), { transform: `translateY(${pressed ? 2 : 0}px)`, boxShadow: pressed ? '0 1px 0 var(--accent-shade)' : '' });
    toastAt($('#toastGoal'), lt, 8.6, 1.2);
  }
}

/* ---- Activity screen state shared by scenes 3–5 ---- */
const FOLLOW_H = 58;
function actScroll(y) { css($('#actScroll'), { transform: `translateY(${(-y).toFixed(1)}px)` }); }
function weekState(lt, logged) {
  const d = $('[data-d="26"]', scrAct);
  const k = logged === 'done' ? 1 : pop(lt, 1.36);
  const on = logged === 'done' || lt >= 1.3;
  css($('.fill', d), { transform: `scale(${(on ? k : 0).toFixed(4)})` });
  css($('.disc', d), { transform: `scale(${logged === 'done' ? 1 : dip(lt, 1.3, .08).toFixed(3)})` });
  css($('.num', d), { color: on && k > .3 ? 'var(--white)' : '' });
}
function postLikes(lt, scene) {
  [[1, 1.8, 24], [2, 4.65, 13]].forEach(([n, at, base]) => {
    const liked = scene === 'feed' ? lt >= at : scene === 'mats';
    const kp = scene === 'feed' ? pop(lt, at, .5) : 1;
    css($(`#like${n} .h1f`), { opacity: liked ? '1' : '0', transform: `scale(${liked ? lerp(.4, 1, kp).toFixed(3) : 1})` });
    css($(`#like${n} .h0`), { opacity: liked ? '0' : '1' });
    setText($('#likeN' + n), String(base + (liked ? 1 : 0)));
  });
}

/* ---- 3 · quick log ---- */
TAPS.log = () => [
  { t: 1.3, ...M.day26 },
  { t: 2.85, ...M.logTechA },
  { t: 4.0, ...M.plus2 },
  { t: 4.4, ...M.plus2 },
  { t: 4.95, ...M.plus1 },
  { t: 5.7, ...M.logDone },
];
function renderLog(lt) {
  const L = $('#L-log');
  chipAt(L, lt);
  versionsAt(L, lt, [.15, 2.75]);
  show1(scrAct);
  weekState(lt, 'live');
  // subtitle swaps for five seconds after the log
  const kb = tw(lt, 1.36, .22) * (1 - tw(lt, 6.36, .22));
  css($('#wkA'), { opacity: (1 - kb).toFixed(3), transform: `translateY(${(-6 * kb).toFixed(1)}px)` });
  css($('#wkB'), { opacity: kb.toFixed(3), transform: `translateY(${(6 * (1 - kb)).toFixed(1)}px)` });
  // follow-up row
  const kf = tw(lt, 1.4, .35, E.out);
  css($('#follow'), { height: `${(FOLLOW_H * kf).toFixed(1)}px` });
  const done = lt >= 5.9;
  css($('#folA'), { display: done ? 'none' : 'flex' });
  css($('#folB'), { display: done ? 'flex' : 'none', opacity: done ? tw(lt, 5.9, .3).toFixed(3) : '0' });
  const pulse = (lt > 1.8 && lt < 2.7) ? Math.sin(Math.PI * ((lt - 1.8) / .45) % Math.PI) : 0;
  css($('#ltPulse'), { opacity: Math.abs(pulse).toFixed(3), transform: `scale(${(1 + .12 * (1 - Math.abs(pulse))).toFixed(3)})` });
  css($('#logTech'), { transform: `scale(${dip(lt, 2.85, .1).toFixed(3)})` });
  // sheet
  const ks = tw(lt, 3.0, .42, E.out) * (1 - tw(lt, 5.85, .32, E.in));
  css($('#logSheet'), { transform: `translateY(${lerp(110, 0, ks).toFixed(2)}%)` });
  css($('#logScrim'), { opacity: ks.toFixed(3) });
  const counts = [[0, []], [1, [4.95]], [2, [4.0, 4.4]]];
  counts.forEach(([i, ats]) => {
    const n = ats.filter(a => lt >= a).length;
    const last = ats.filter(a => lt >= a).pop();
    const el = $('#cnt' + i);
    const k = last !== undefined ? tw(lt, last, .3, E.bounce) : 1;
    setHTML(el, `<span style="transform:translateY(${lerp(20, 0, k).toFixed(1)}px);opacity:${Math.min(1, k * 1.5).toFixed(2)}">${n}</span>`);
    css(el, { color: n ? 'var(--coral-700)' : 'var(--ink-300)' });
    ats.forEach(a => { if (lt >= a && lt < a + .2) css($(`[data-plus="${i}"]`, scrAct), { transform: `scale(${dip(lt, a, .14).toFixed(3)})` }); });
  });
  css($('#savedNote'), { opacity: tw(lt, 4.05, .3).toFixed(3) });
  css($('#logDone'), { transform: `scale(${dip(lt, 5.7, .05).toFixed(3)})` });
  // drift down to Coming up
  actScroll(lerp(0, M.comingHead.top - 300 + FOLLOW_H, tw(lt, 6.9, 1.6, E.inout)));
  postLikes(lt, 'log');
}

/* ---- 4 · feed ---- */
TAPS.feed = () => {
  const base = M.feedHead.top - 70 + FOLLOW_H;
  return [
    { t: 1.6, x: M.photo1.x, y: M.photo1.y + FOLLOW_H - base },
    { t: 1.76, x: M.photo1.x, y: M.photo1.y + FOLLOW_H - base },
    { t: 4.65, x: M.like2.x, y: M.like2.y + FOLLOW_H - (M.post2.top - 60 + FOLLOW_H) },
  ];
};
function renderFeed(lt) {
  const L = $('#L-feed');
  chipAt(L, lt);
  versionsAt(L, lt, [.15, 5.2]);
  show1(scrAct);
  weekState(lt, 'done');
  css($('#follow'), { height: FOLLOW_H + 'px' });
  css($('#folA'), { display: 'none' }); css($('#folB'), { display: 'flex', opacity: '1' });
  css($('#wkA'), { opacity: '1', transform: 'none' }); css($('#wkB'), { opacity: '0' });
  css($('#logSheet'), { transform: 'translateY(110%)' }); css($('#logScrim'), { opacity: '0' });
  const y0 = M.feedHead.top - 70 + FOLLOW_H, y1 = M.post2.top - 60 + FOLLOW_H, y2 = M.post3.top - 60 + FOLLOW_H;
  const k2 = tw(lt, 6.1, 1.6, E.inout);
  actScroll(k2 > 0 ? lerp(y1, y2, k2) : lerp(y0, y1, tw(lt, 2.6, 1.5, E.inout)));
  const kb = prog(lt, 1.8, 2.6);
  css($('#burst1'), { opacity: (kb > 0 && kb < 1 ? (kb < .7 ? 1 : 1 - (kb - .7) / .3) : 0).toFixed(3), transform: `translateY(${(kb > .7 ? -20 * (kb - .7) / .3 : 0).toFixed(1)}px) scale(${(kb < .3 ? lerp(.2, 1.15, kb / .3) : kb < .7 ? lerp(1.15, 1, (kb - .3) / .4) : 1.1).toFixed(3)})` });
  css($('#photo1'), { transform: `scale(${dip(lt, 1.76, .02).toFixed(4)})` });
  postLikes(lt, 'feed');
  css($('#like2'), { transform: `scale(${dip(lt, 4.65, .2).toFixed(3)})` });
}

/* ---- 5 · open mats ---- */
// Measured tops include the 50pt status area, so this parks the eyebrow just below it.
const matsY = () => M.matsHead.top + FOLLOW_H - 62;
TAPS.mats = () => {
  const y = matsY();
  return [
    { t: 1.3, x: M.mat0.x, y: M.mat0.y + FOLLOW_H - y },
    { t: 3.6, ...M.joinBtn },
  ];
};
function renderMats(lt) {
  const L = $('#L-mats');
  chipAt(L, lt);
  versionsAt(L, lt, [.15, 4.4]);
  show1(scrAct);
  weekState(lt, 'done');
  css($('#follow'), { height: FOLLOW_H + 'px' });
  css($('#folA'), { display: 'none' }); css($('#folB'), { display: 'flex', opacity: '1' });
  css($('#logSheet'), { transform: 'translateY(110%)' }); css($('#logScrim'), { opacity: '0' });
  postLikes(lt, 'mats');
  actScroll(matsY());
  css($('.omrow[data-i="0"]', scrAct), { background: lt >= 1.3 && lt < 1.7 ? 'var(--surface-press)' : '' });
  if (lt >= 1.42) {
    show1(scrMat);
    const k = tw(lt, 1.42, .38, E.out);
    css(scrMat, { transform: `translateX(${lerp(390, 0, k).toFixed(1)}px)`, boxShadow: '-20px 0 40px rgba(29,27,24,.12)' });
    css(scrAct, { transform: `translateX(${lerp(0, -90, k).toFixed(1)}px)` });
  } else {
    css(scrMat, { transform: 'translateX(390px)' }); css(scrAct, { transform: 'none' });
  }
  // who's coming drops in
  const joined = lt >= 3.75;
  COMING.forEach((id, i) => {
    const k = tw(lt, 1.85 + i * .12, .45, E.bounce);
    css($(`#comingRow [data-id="${id}"]`), { opacity: Math.min(1, k * 2).toFixed(3), transform: `translateY(${lerp(-26, 0, k).toFixed(1)}px)` });
  });
  css($('#comingRow .more'), { opacity: tw(lt, 2.4, .3).toFixed(3) });
  const kme = tw(lt, 3.8, .5, E.bounce);
  const me = $('#comingRow [data-id="me"]');
  css(me, { display: joined ? '' : 'none', transform: `scale(${kme.toFixed(4)})` });
  setHTML($('#comingTxt'), joined ? '<b>You, Sarah, Alex, Kenji, Priya</b> and 6 others' : '<b>Sarah, Alex, Kenji, Priya</b> and 6 others');
  setText($('#comingCount'), joined ? '11 going' : '10 going');
  css($('#joinBtn'), { display: joined ? 'none' : 'flex', transform: `translateY(${lt >= 3.6 && lt < 3.78 ? 2 : 0}px)`, boxShadow: lt >= 3.6 && lt < 3.78 ? '0 1px 0 var(--accent-shade)' : '' });
  css($('#goingRow'), { display: joined ? 'flex' : 'none', opacity: tw(lt, 3.75, .25).toFixed(3) });
  toastAt($('#toastMat'), lt, 3.9, 1.5);
}

/* ---- 6 · outro ---- */
function renderOutro(lt) {
  const kl = tw(lt, .1, .55, E.bounce);
  css($('#outLock'), { opacity: Math.min(1, kl * 2).toFixed(3), transform: `translateY(${lerp(40, 0, kl).toFixed(1)}px) scale(${lerp(.7, 1, kl).toFixed(4)})` });
  headlineAt($$('#outH1 .ln>span'), lt, .45, 1e9, .12);
  $$('#outChips .fchip').forEach((el, i) => {
    const k = tw(lt, 1.15 + i * .14, .45, E.bounce);
    const fl = Math.sin(lt * 1.6 + i) * 4 * prog(lt, 2.2, 3);
    css(el, { opacity: Math.min(1, k * 2).toFixed(3), transform: `translateY(${(lerp(40, 0, k) + fl).toFixed(1)}px) scale(${lerp(.7, 1, k).toFixed(4)})` });
  });
  const kc = tw(lt, 2.3, .5, E.bounce);
  css($('#outCta'), { opacity: Math.min(1, kc * 2).toFixed(3), transform: `translateY(${lerp(50, 0, kc).toFixed(1)}px)` });
}

const RENDER = { plan: renderPlan, notes: renderNotes, log: renderLog, feed: renderFeed, mats: renderMats };

/* ================= the master clock ================= */
function phoneAt(t) {
  const enter = tw(t, 3.9, .7, E.out), exit = tw(t, 53.72, .4, E.in);
  let x = 0, y = lerp(1500, 0, enter) + lerp(0, 1500, exit), s = 1;
  for (const b of [16, 26, 36, 46]) {
    if (t > b - .12 && t < b + .4) s *= 1 - .035 * Math.sin(Math.PI * (t - b + .12) / .52);
  }
  // slow push-in through each scene
  const sc = SCENES.find(x => t >= x.start && t < x.end);
  if (sc && sc.id !== 'hook' && sc.id !== 'outro') s *= 1 + .028 * E.inout(prog(t, sc.start, sc.end - .5)) * (1 - E.inout(prog(t, sc.end - .5, sc.end)));
  // whip to the partner's phone
  for (const at of [SC.plan.start + 7.05, SC.notes.start + 6.55]) {
    if (t >= at && t < at + .7) {
      x = t < at + .3 ? lerp(0, -1150, E.in(prog(t, at, at + .3))) : lerp(1150, 0, E.out(prog(t, at + .3, at + .7)));
    }
  }
  css(phoneWrap, { display: t > 3.85 && t < 54.2 ? '' : 'none', transform: `translate(${x.toFixed(1)}px,${y.toFixed(1)}px) scale(${(PHONE_SCALE * s).toFixed(4)})` });
  const dark = t >= SC.log.start - .1 && t < SC.log.end;
  css(phone, { boxShadow: dark ? '0 0 0 10px var(--ink-900),0 0 0 12px var(--ink-700),0 40px 80px rgba(0,0,0,.45)' : '' });
}

let TAPLIST = null;
function seek(t) {
  if (!TAPLIST) {
    TAPLIST = {};
    for (const id in TAPS) TAPLIST[id] = TAPS[id]().map(tp => ({ t: tp.t, x: tp.x, y: tp.y }));
  }
  // backgrounds
  for (const s of SCENES) {
    const L = $('#L-' + s.id);
    const next = SCENES[SCENES.indexOf(s) + 1];
    const vis = t >= s.start - .35 && (!next || t < next.start + .2);
    show(L, vis);
    if (!vis) continue;
    if (s.wipe) {
      const k = E.inout(prog(t, s.start - .32, s.start + .18));
      css(L, { clipPath: k >= 1 ? 'none' : `circle(${(k * 2300).toFixed(1)}px at ${s.wipe[0]}px ${s.wipe[1]}px)` });
    }
  }
  renderHook(t);
  renderOutro(t - SC.outro.start);
  // phone screens: hide all, then the active scene shows what it needs
  $$('.screen', phone).forEach(s => css(s, { display: 'none' }));
  let active = null;
  for (const id in RENDER) if (t >= SC[id].start && t < SC[id].end) active = id;
  if (!active && t >= SC.outro.start) active = 'mats';
  if (!active && t < SC.plan.start) active = 'plan';
  const lt = t - SC[active].start;
  RENDER[active](lt);
  fingerAt(finger, fingerRing, lt, TAPLIST[active] || []);
  phoneAt(t);
}

/* ================= sound cues ================= */
function buildCues() {
  [-0.12, 0.38, 0.88].forEach(a => cue('slam', a));
  cue('pop', 2.35);
  for (const s of SCENES) if (s.wipe) cue('whoosh', s.start - .32);
  cue('rise', 3.9);
  for (const id in TAPLIST) TAPLIST[id].forEach(tp => cue('tap', SC[id].start + tp.t));
  const P = (id, lts) => lts.forEach(x => cue('pop', SC[id].start + x));
  P('plan', [2.2, 4.2, 4.6, 5.0, 10.25]);
  P('notes', [.7, 4.0, 4.45]);
  P('log', [1.36, 4.0, 4.4, 4.95]);
  P('feed', [1.8, 4.65]);
  P('mats', [1.85, 1.97, 2.09, 2.21, 3.8]);
  const D = (id, lts) => lts.forEach(x => cue('ding', SC[id].start + x));
  D('plan', [6.0, 10.3]); D('notes', [5.5, 8.6]); D('mats', [3.9]);
  const K = (id, a, b) => { for (let x = a; x < b; x += .065) cue('key', SC[id].start + x); };
  K('plan', 1.05, 1.8); K('notes', .95, 2.55);
  cue('whip', SC.plan.start + 7.05); cue('whip', SC.notes.start + 6.55);
  cue('swish', SC.plan.start + 8.75); cue('swish', SC.mats.start + 1.42);
  cue('sheet', SC.notes.start + 3.12); cue('sheet', SC.log.start + 3.0);
  cue('heart', SC.feed.start + 1.8);
  [.1, 1.15, 1.29, 1.43, 1.57, 1.71, 2.3].forEach(x => cue('pop', SC.outro.start + x));
  SFX.sort((a, b) => a.t - b.t);
}

/* ================= boot ================= */
async function boot() {
  await document.fonts.ready;
  await Promise.all($$('img').map(img => img.complete ? 0 : new Promise(r => { img.onload = img.onerror = r; })));
  measure();
  seek(0);
  buildCues();
  window.MM_READY = true;
  const q = new URLSearchParams(location.search);
  if (!q.has('render')) {
    document.body.classList.add('preview');
    stage.style.position = 'absolute'; stage.style.left = '50%'; stage.style.top = '0';
    const fitc = () => { const s = Math.min(innerWidth / 1080, innerHeight / 1920); stage.style.transform = `translateX(-50%) scale(${s})`; stage.style.transformOrigin = '50% 0'; };
    fitc(); addEventListener('resize', fitc);
    const start = performance.now() - (parseFloat(q.get('t')) || 0) * 1000;
    const tick = () => { const t = ((performance.now() - start) / 1000) % DURATION; seek(t); requestAnimationFrame(tick); };
    if (q.has('still')) seek(parseFloat(q.get('t')) || 0); else requestAnimationFrame(tick);
  }
}
window.seek = seek; window.SFX = SFX; window.DURATION = DURATION;
boot();
