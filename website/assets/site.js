/* 赛博儿的官网交互：主题切换、首屏试玩舞台、动作展厅、下载配置。 */
import qrcode from './qrcode.mjs';

const FR = window.SBD_FRAMES;
const CFG = window.SBD_DOWNLOAD || {};
const root = document.documentElement;
const reduced = () => matchMedia('(prefers-reduced-motion: reduce)').matches;
const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];

/* ------------------------------------------------------------------ 主题 */
function theme() {
  const btn = $('[data-theme-btn]');
  const meta = $('#theme-color');
  const apply = t => {
    root.dataset.theme = t; root.dataset.tone = t;
    if (meta) meta.content = t === 'dark' ? '#1c1917' : '#fbf7f1';
    if (btn) btn.setAttribute('aria-label', t === 'dark' ? '切换到浅色模式' : '切换到深色模式');
  };
  apply(root.dataset.theme === 'dark' ? 'dark' : 'light');
  btn?.addEventListener('click', () => {
    const t = root.dataset.theme === 'dark' ? 'light' : 'dark';
    apply(t);
    try { localStorage.setItem('sbd-theme', t); } catch (e) {}
  });
}

/* ------------------------------------------------------------------ 帧播放器 */
const src = (kind, id, act, i) => kind === 'pair' ? `assets/cats/pair/${id}/${i}.webp` : `assets/cats/${id}/${act}/${i}.webp`;
function specOf(kind, id, act) {
  if (kind === 'pair') { const p = FR.pairs[id]; return p && { ...p, pt: p.height, frames: i => src('pair', id, null, i) }; }
  const c = FR.cats[id]; const a = c && c.actions[act];
  return a && { ...a, pt: c.height * (a.scale || 1), frames: i => src('cat', id, act, i) };
}
const cache = new Map();
function preload(spec) {
  const ids = [...new Set(spec.seq.map(s => s[0]))];
  return Promise.all(ids.map(i => {
    const u = spec.frames(i);
    if (!cache.has(u)) {
      const im = new Image(); im.decoding = 'async'; im.src = u;
      cache.set(u, (im.decode ? im.decode() : Promise.resolve()).catch(() => {}));
    }
    return cache.get(u);
  }));
}
class Player {
  constructor(img) { this.img = img; this.t = 0; this.token = 0; }
  stop() { clearTimeout(this.t); this.token++; }
  async play(spec, { loop = spec.loop, gap = 0, onEnd } = {}) {
    this.stop();
    const token = this.token;
    this.spec = spec;
    await preload(spec);
    if (token !== this.token) return;
    const seq = spec.seq;
    if (reduced()) { this.img.src = spec.frames(seq[0][0]); return; }
    let k = 0;
    const step = () => {
      if (token !== this.token) return;
      if (k >= seq.length) {
        if (loop) { k = 0; this.t = setTimeout(step, gap); return; }
        onEnd && onEnd(); return;
      }
      const [i, ms] = seq[k++];
      this.img.src = spec.frames(i);
      this.t = setTimeout(step, Math.max(40, ms));
    };
    step();
  }
}

/* ------------------------------------------------------------------ 键盘布局 */
const ROWS = [
  [['Escape', 'esc', 1, 'mod'], ['Digit1', '1'], ['Digit2', '2'], ['Digit3', '3'], ['Digit4', '4'], ['Digit5', '5'], ['Digit6', '6'], ['Digit7', '7'], ['Digit8', '8'], ['Digit9', '9'], ['Digit0', '0'], ['Minus', '-'], ['Equal', '='], ['Backspace', '⌫', 2, 'mod', '删除']],
  [['Tab', 'tab', 1.5, 'mod'], ['KeyQ', 'Q'], ['KeyW', 'W'], ['KeyE', 'E'], ['KeyR', 'R'], ['KeyT', 'T'], ['KeyY', 'Y'], ['KeyU', 'U'], ['KeyI', 'I'], ['KeyO', 'O'], ['KeyP', 'P'], ['BracketLeft', '['], ['BracketRight', ']'], ['Backslash', '\\', 1.5]],
  [['CapsLock', 'caps', 1.75, 'mod', '大写锁定'], ['KeyA', 'A'], ['KeyS', 'S'], ['KeyD', 'D'], ['KeyF', 'F'], ['KeyG', 'G'], ['KeyH', 'H'], ['KeyJ', 'J'], ['KeyK', 'K'], ['KeyL', 'L'], ['Semicolon', ';'], ['Quote', "'"], ['Enter', '↵', 2.25, 'accent', '回车']],
  [['ShiftLeft', 'shift', 2.25, 'mod', 'Shift'], ['KeyZ', 'Z'], ['KeyX', 'X'], ['KeyC', 'C'], ['KeyV', 'V'], ['KeyB', 'B'], ['KeyN', 'N'], ['KeyM', 'M'], ['Comma', ','], ['Period', '.'], ['Slash', '/'], ['ShiftRight', 'shift', 2.75, 'mod', 'Shift']],
  [['Fn', 'fn', 1, 'mod'], ['ControlLeft', '⌃', 1, 'mod', 'Control'], ['AltLeft', '⌥', 1, 'mod', 'Option'], ['MetaLeft', '⌘', 1.25, 'mod', 'Command'], ['Space', '', 5.5, '', '空格'], ['MetaRight', '⌘', 1.25, 'mod', 'Command'], ['AltRight', '⌥', 1, 'mod', 'Option'], ['ArrowLeft', '←', 1, 'mod', '←'], ['ArrowDown', '↑↓', 1, 'mod', '↑↓'], ['ArrowRight', '→', 1, 'mod', '→']],
];
const ALIAS = { ArrowUp: 'ArrowDown', ControlRight: 'ControlLeft', OSLeft: 'MetaLeft', OSRight: 'MetaRight', NumpadEnter: 'Enter', IntlBackslash: 'Backslash', Backquote: 'Escape' };

/* ------------------------------------------------------------------ 首屏试玩舞台 */
function playground() {
  const play = $('[data-play]'); if (!play || !FR) return;
  const rowsEl = $('[data-rows]', play), kb = $('[data-kbd]', play), bubble = $('[data-bubble]', play);
  const body = $('[data-body]', play), actImg = $('[data-act]', play), live = $('[data-live]', play);
  const paws = { l: $('[data-paw="l"]', play), r: $('[data-paw="r"]', play) };
  const keys = new Map();
  ROWS.forEach(row => {
    const r = document.createElement('div'); r.className = 'kb__row';
    row.forEach(([code, label, w = 1, cls = '', name]) => {
      const k = document.createElement('span');
      k.className = 'key' + (cls ? ' key--' + cls : '');
      k.style.setProperty('--w', w);
      k.style.width = `calc(var(--u) * ${w} - var(--u) * .14)`;
      k.textContent = label; k.dataset.code = code; k.dataset.name = name || label;
      r.appendChild(k); keys.set(code, k);
    });
    rowsEl.appendChild(r);
  });

  // 爪子的休息位置：键盘上沿，左右各一只
  // 休息位置跟着身体图走：两只爪子落在胸前，左右分开
  const rest = () => {
    const kr = kb.getBoundingClientRect(), b = body.getBoundingClientRect();
    const c = play.dataset.cat === 'gugu' ? [0.4, 0.66] : [0.36, 0.6];
    const bx = b.width ? b.left - kr.left : kr.width * 0.2, bw = b.width || kr.width * 0.6;
    setPaw('l', bx + bw * c[0], kb.clientHeight * 0.06);
    setPaw('r', bx + bw * c[1], kb.clientHeight * 0.06);
  };
  body.addEventListener('load', rest);
  const setPaw = (side, x, y, r = 0) => {
    const p = paws[side]; p.style.setProperty('--px', x + 'px'); p.style.setProperty('--py', y + 'px'); p.style.setProperty('--pr', r + 'deg');
  };
  let restT = 0, bubbleT = 0, used = false;
  const down = new Set();
  const press = (code, fromUser = true) => {
    code = ALIAS[code] || code;
    const k = keys.get(code); if (!k) return false;
    if (play.dataset.mode !== 'type') setMode('type');
    if (fromUser && !used) { used = true; play.classList.add('is-used'); stopDemo(); }
    k.classList.add('is-down'); down.add(code);
    const kr = k.getBoundingClientRect(), br = kb.getBoundingClientRect();
    const x = kr.left - br.left + kr.width / 2, y = kr.top - br.top + kr.height * 0.32;
    const side = code === 'Space' ? (x < br.width / 2 ? 'l' : 'r') : (x < br.width * 0.5 ? 'l' : 'r');
    setPaw(side, x, y);
    paws[side].classList.add('is-press');
    bubble.textContent = k.dataset.name;
    bubble.style.left = x + 'px'; bubble.style.top = (kr.top - br.top - kr.height * 1.55) + 'px';
    bubble.classList.add('is-on');
    play.classList.add('is-hit');
    clearTimeout(restT); clearTimeout(bubbleT);
    return true;
  };
  const release = code => {
    code = ALIAS[code] || code;
    const k = keys.get(code); if (!k) return;
    k.classList.remove('is-down'); down.delete(code);
    play.classList.remove('is-hit');
    paws.l.classList.remove('is-press'); paws.r.classList.remove('is-press');
    bubbleT = setTimeout(() => bubble.classList.remove('is-on'), 650);
    restT = setTimeout(() => { if (!down.size) rest(); }, 420);
  };

  // 实体键盘：只在首屏露出时响应，空格和方向键不让页面滚动
  let visible = true;
  new IntersectionObserver(es => { visible = es[0].isIntersecting; }, { threshold: 0.35 }).observe(play);
  const typingTarget = el => !el || el === document.body || el === root || (play.contains(el) && !el.matches('button, a'));
  document.addEventListener('keydown', e => {
    if (!visible || e.isComposing) return;
    if (!typingTarget(document.activeElement) && !['Space'].includes(e.code) && document.activeElement?.closest('.nav, [role="tablist"]')) return;
    const ok = press(e.code);
    if (ok && typingTarget(document.activeElement) && ['Space', 'ArrowDown', 'ArrowUp', 'ArrowLeft', 'ArrowRight', 'Backspace', 'Tab'].includes(e.code) && e.code !== 'Tab') e.preventDefault();
  });
  document.addEventListener('keyup', e => release(e.code));
  window.addEventListener('blur', () => [...down].forEach(release));

  // 鼠标 / 手指点键帽
  kb.addEventListener('pointerdown', e => {
    const k = e.target.closest('.key'); if (!k) return;
    e.preventDefault();
    press(k.dataset.code);
    const up = () => { release(k.dataset.code); window.removeEventListener('pointerup', up); window.removeEventListener('pointercancel', up); };
    window.addEventListener('pointerup', up); window.addEventListener('pointercancel', up);
  });

  // 切猫
  const setCat = id => {
    play.dataset.cat = id;
    const fw = FR.mirror[`${id}-body`][0];
    body.srcset = `assets/cats/mirror/${id}-body-360.webp ${Math.round(fw / 2)}w, assets/cats/mirror/${id}-body.webp ${fw}w`;
    body.src = `assets/cats/mirror/${id}-body.webp`;
    body.width = FR.mirror[`${id}-body`][0]; body.height = FR.mirror[`${id}-body`][1];
    body.alt = (id === 'gugu' ? '谷谷' : '团团') + '坐在键盘后面';
    $$('[data-cat-btn]', play).forEach(b => b.setAttribute('aria-pressed', String(b.dataset.catBtn === id)));
    relabel(); rest();
    if (play.dataset.mode === 'act' && current && !current.startsWith('pair:')) runAct(current);
  };
  $$('[data-cat-btn]', play).forEach(b => b.addEventListener('click', () => setCat(b.dataset.catBtn)));

  // 键盘配色
  $$('[data-kb-btn]', play).forEach(b => b.addEventListener('click', () => {
    play.dataset.kb = b.dataset.kbBtn;
    $$('[data-kb-btn]', play).forEach(x => x.setAttribute('aria-pressed', String(x === b)));
  }));

  // 动作试播：团团没有打哈欠，换成她自己的洗脸；翻肚皮用她的仰躺
  const MAP = { tuantuan: { yawn: ['groom', '洗把脸'], belly: ['rollover', '翻肚皮'] }, gugu: { yawn: ['yawn', '打哈欠'], belly: ['belly', '翻肚皮'] } };
  const relabel = () => {
    const m = MAP[play.dataset.cat];
    $$('[data-play-act]', play).forEach(b => { const v = m[b.dataset.playAct]; if (v) b.textContent = v[1]; });
  };
  const player = new Player(actImg);
  let current = null;
  const fit = spec => {
    const desk = $('.play__desk', play);
    const h = desk.clientHeight - kb.clientHeight * 0.25;
    const px = Math.min(h, (h / 205) * spec.pt);
    actImg.style.height = Math.round(px) + 'px';
  };
  const runAct = key => {
    let kind = 'cat', id = play.dataset.cat, act = key;
    if (key.startsWith('pair:')) { kind = 'pair'; id = key.slice(5); act = null; }
    else if (MAP[id][key]) act = MAP[id][key][0];
    const spec = specOf(kind, id, act); if (!spec) return;
    current = key;
    setMode('act');
    actImg.hidden = false;
    actImg.alt = (kind === 'pair' ? '谷谷和团团' : (id === 'gugu' ? '谷谷' : '团团')) + spec.label;
    fit(spec);
    live.textContent = '正在播放：' + spec.label;
    $$('[data-play-act]', play).forEach(b => b.setAttribute('aria-pressed', String(b.dataset.playAct === key)));
    const loop = spec.loop || key === 'idle';
    player.play(spec, { loop, gap: loop && !spec.loop ? 300 : 0, onEnd: () => setTimeout(() => { if (current === key) setMode('type'); }, 700) });
  };
  const setMode = m => {
    play.dataset.mode = m;
    if (m === 'type') { player.stop(); current = null; $$('[data-play-act]', play).forEach(b => b.setAttribute('aria-pressed', 'false')); rest(); }
  };
  $$('[data-play-act]', play).forEach(b => {
    b.setAttribute('aria-pressed', 'false');
    b.addEventListener('click', () => { used = true; play.classList.add('is-used'); stopDemo(); runAct(b.dataset.playAct); });
  });
  let lastW = play.clientWidth;
  addEventListener('resize', () => {
    if (play.clientWidth === lastW) return;
    lastW = play.clientWidth;
    if (play.dataset.mode === 'type') { if (!down.size) rest(); } else if (player.spec) fit(player.spec);
  });

  // 首次打开时轻轻敲一遍 M I A O，访客一碰就停
  let demoT = [];
  const stopDemo = () => { demoT.forEach(clearTimeout); demoT = []; };
  rest();
  requestAnimationFrame(rest);
  if (!reduced()) {
    ['KeyM', 'KeyI', 'KeyA', 'KeyO'].forEach((c, i) => {
      demoT.push(setTimeout(() => press(c, false), 1400 + i * 360));
      demoT.push(setTimeout(() => release(c), 1400 + i * 360 + 170));
    });
  }
  relabel();
  // 预热首屏会用到的动作帧
  setTimeout(() => ['idle', 'yawn', 'belly'].forEach(a => preload(specOf('cat', 'gugu', a))), 2500);
}

/* ------------------------------------------------------------------ 动作展厅 */
const galleries = new Map();
function gallery() {
  $$('[data-gallery]').forEach(card => {
    const id = card.dataset.gallery;
    const img = $('[data-gallery-img]', card), stage = $('.cat-card__stage', card);
    const player = new Player(img);
    let key = $('[data-g][aria-pressed="true"]', card)?.dataset.g;
    let on = false;
    const spec = () => id === 'pair' ? specOf('pair', key) : specOf('cat', id, key);
    const run = () => {
      const s = spec(); if (!s) return;
      const h = stage.clientHeight - 36;
      img.style.height = Math.round(Math.min(h, (h / 168) * s.pt)) + 'px';
      stage.setAttribute('aria-label', (id === 'pair' ? '谷谷和团团' : FR.cats[id].name) + s.label);
      // 每次最多演 4.5 秒（一轮放不完就停在当前帧），指针移上来或点动作名再演
      player.play(s, { loop: true, gap: s.loop ? 0 : 900 });
      clearTimeout(cap); cap = setTimeout(() => player.stop(), 4500);
    };
    let cap = 0;
    card.addEventListener('pointerenter', () => { if (on) run(); });
    const pick = k => {
      key = k;
      $$('[data-g]', card).forEach(b => b.setAttribute('aria-pressed', String(b.dataset.g === k)));
      if (on) run(); else { const s = spec(); preload(s).then(() => { img.src = s.frames(s.seq[0][0]); }); }
    };
    $$('[data-g]', card).forEach(b => b.addEventListener('click', () => pick(b.dataset.g)));
    galleries.set(id, pick);
    // 先放第一帧，进屏后再播
    const s0 = spec(); img.src = s0.frames(s0.seq[0][0]);
    new IntersectionObserver(es => {
      on = es[0].isIntersecting;
      if (on) run(); else { player.stop(); clearTimeout(cap); }
    }, { threshold: 0.4 }).observe(card);
    addEventListener('resize', () => { if (on) run(); });
  });
  // 导航菜单里的动作链接：跳到展厅并选中那个动作
  $$('[data-pick]').forEach(a => a.addEventListener('click', () => {
    const [id, k] = a.dataset.pick.split(':');
    galleries.get(id)?.(k);
  }));
}

/* ------------------------------------------------------------------ 下载 */
function detectOS() {
  const ua = navigator.userAgent || '';
  if (/Android/i.test(ua)) return 'android';
  if (/iPhone|iPad|iPod/i.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1)) return 'ios';
  if (/Mac OS X|Macintosh/.test(ua)) return 'macos';
  if (/Windows/i.test(ua)) return 'windows';
  return '';
}
function qrSvg(url) {
  const qr = qrcode(0, 'H');
  // The encoder takes byte strings. Preserve UTF-8 if a share URL contains non-ASCII text.
  qr.addData(Array.from(new TextEncoder().encode(url), byte => String.fromCharCode(byte)).join(''));
  qr.make();
  const n = qr.getModuleCount();
  const create = tag => document.createElementNS('http://www.w3.org/2000/svg', tag);
  const svg = create('svg'), bg = create('rect'), path = create('path');
  // Four clear modules on every edge; explicit black and white in both themes.
  svg.setAttribute('viewBox', `-4 -4 ${n + 8} ${n + 8}`);
  svg.setAttribute('role', 'img');
  svg.setAttribute('aria-label', 'Android 安装包下载二维码');
  bg.setAttribute('x', '-4'); bg.setAttribute('y', '-4');
  bg.setAttribute('width', n + 8); bg.setAttribute('height', n + 8);
  bg.setAttribute('fill', '#fff');
  const runs = [];
  for (let y = 0; y < n; y++) {
    for (let x = 0; x < n; x++) {
      if (!qr.isDark(y, x)) continue;
      const start = x;
      while (x + 1 < n && qr.isDark(y, x + 1)) x++;
      const w = x - start + 1;
      runs.push(`M${start} ${y}h${w}v1h-${w}z`);
    }
  }
  path.setAttribute('d', runs.join(''));
  path.setAttribute('shape-rendering', 'crispEdges');
  path.setAttribute('fill', '#000');
  svg.append(bg, path);
  return svg;
}
function downloads() {
  const P = CFG.platforms || {};
  const os = detectOS();
  root.dataset.os = os;
  const version = p => [p.edition, `v${p.version}`].filter(Boolean).join(' · ');
  const urlOf = item => {
    const raw = item?.url?.trim();
    if (!raw) return '';
    try { return ['https:', 'http:'].includes(new URL(raw).protocol) ? raw : ''; }
    catch { return ''; }
  };
  const setLink = (a, item) => {
    const url = urlOf(item);
    if (url) a.href = url;
    else a.removeAttribute('href');
    a.hidden = !url;
    if (item?.asset) a.title = item.asset;
    return url;
  };
  const history = $('[data-dl-releases]');
  setLink(history, { url: CFG.releasesUrl });
  const channels = {};
  Object.entries(P).forEach(([id, p]) => {
    const card = $(`[data-dl-card="${id}"]`);
    if (!card) return;
    const files = p.files.filter(urlOf);
    const mirrors = (CFG.mirrors || []).filter(m => m.platform === id && urlOf(m));
    channels[id] = files.length + mirrors.length;
    $('[data-dl-pending]', card).hidden = Boolean(channels[id]);
    const mbox = $('[data-dl-mirrors]', card);
    mbox.replaceChildren(...mirrors.map(m => {
      const a = document.createElement('a');
      a.className = 'link dl-link';
      a.textContent = `国内网盘 · ${m.label}`;
      setLink(a, m);
      if (m.code) {
        const code = document.createElement('small');
        code.textContent = `提取码 ${m.code}`;
        a.appendChild(code);
      }
      return a;
    }));
    mbox.hidden = !mirrors.length;
    const note = $('[data-dl-note]', card);
    if (id === 'macos') {
      note.textContent = `${version(p)} · ${p.note}`;
      const pkg = $('[data-dl-pkg]', card);
      setLink(pkg, files.find(f => f.kind === 'pkg'));
      const zip = $('[data-dl-zip]', card);
      setLink(zip, files.find(f => f.kind === 'zip'));
      zip.parentElement.hidden = zip.hidden && history.hidden;
      card.classList.toggle('is-pick', os === id);
      $('[data-dl-flag]', card).hidden = os !== id;
    } else if (id === 'android') {
      note.textContent = p.note;
      const apk = files.find(f => f.kind === 'apk');
      const direct = $('[data-dl-apk]', card);
      direct.textContent = `直接下载 Android APK（${version(p)}）`;
      setLink(direct, apk);
      const qrTarget = urlOf(mirrors[0] || apk);
      if (qrTarget) {
        const scan = $('[data-dl-scan]', card);
        const tile = $('[data-dl-qr]', card);
        try {
          tile.replaceChildren(qrSvg(qrTarget));
          tile.hidden = false;
          scan.textContent = mirrors.length ? `扫码打开${mirrors[0].label}${mirrors[0].code ? ` · 提取码 ${mirrors[0].code}` : ''}` : '用安卓手机扫码下载';
          scan.hidden = false;
        } catch {
          // A URL exceeding QR capacity should not hide working download links.
        }
      }
    }
  });
  const btn = $('[data-dl-primary]'), meta = $('[data-dl-primary-meta]');
  const platform = os === 'android' ? '安卓版' : ' macOS 版';
  if (!btn || !meta) return;
  if (P[os]) {
    btn.textContent = channels[os] ? `下载${platform}` : `查看${platform}`;
    meta.textContent = `${version(P[os])} · ${P[os].note}`;
  } else {
    btn.textContent = '查看全部平台';
    meta.textContent = 'macOS 与安卓 · 免费开源';
  }
}

/* 功能画框里的示意界面按 628x471 设计，等比缩放进当前画框 */
function mocks() {
  const fit = el => {
    const w = el.clientWidth, h = el.clientHeight; if (!w || !h) return;
    const k = Math.min(w / 628, h / 471);
    el.style.setProperty('--k', k.toFixed(4));
    el.style.setProperty('--mh', Math.max(471, Math.round(h / k)) + 'px');
  };
  const ro = new ResizeObserver(es => es.forEach(e => fit(e.target)));
  $$('.fv:not(.fv--photo)').forEach(el => { fit(el); ro.observe(el); });
}

theme();
mocks();
playground();
gallery();
downloads();
