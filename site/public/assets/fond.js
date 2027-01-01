/* WakaJam — fond animé de toutes les sections.
   Des glyphes de route (pointillés, doubles lignes, chevrons, bornes) dessinent des « territoires ».
   De temps en temps un viseur repère un danger (latérite), puis WakaJam l'annonce (jaune balise).
   Les couleurs se lisent sur le fond réel de chaque section. Aucune dépendance, aucun appel réseau. */
(function () {
  'use strict';
  var mq = window.matchMedia('(prefers-reduced-motion: reduce)');
  var fields = [];

  function hash(a, b) { var h = (a * 374761393 + b * 668265263) | 0; h = (h ^ (h >>> 13)) * 1274126177 | 0; return ((h ^ (h >>> 16)) >>> 0) / 4294967296; }
  function noise(x, y) {
    var xi = Math.floor(x), yi = Math.floor(y), xf = x - xi, yf = y - yi;
    var sx = xf * xf * (3 - 2 * xf), sy = yf * yf * (3 - 2 * yf);
    var a = hash(xi, yi), b = hash(xi + 1, yi), c = hash(xi, yi + 1), d = hash(xi + 1, yi + 1);
    return a + (b - a) * sx + (c - a) * sy + (a - b - c + d) * sx * sy;
  }

  /* Couleurs selon le fond : asphalte, forêt, balise, ou clair. */
  function palette(el) {
    var m = null, n = el;
    while (n) {
      m = getComputedStyle(n).backgroundColor.match(/\d+(\.\d+)?/g);
      if (m && (m.length < 4 || +m[3] > 0)) break;
      n = n.parentElement; m = null;
    }
    m = m || [246, 244, 238];
    var r = +m[0], g = +m[1], b = +m[2], lum = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
    if (lum < 0.5) {
      var vert = g - r > 40;
      return { base: '246,244,238', a0: vert ? 0.09 : 0.08, a1: vert ? 0.21 : 0.20, hit: vert ? '255,150,104' : '232,106,48', ok: '242,183,5' };
    }
    if (r - b > 120) return { base: '29,35,33', a0: 0.08, a1: 0.19, hit: '176,58,14', ok: '14,90,58' };
    return { base: '29,35,33', a0: 0.06, a1: 0.14, hit: '196,82,28', ok: '201,146,0' };
  }

  /* Un glyphe dans une case de côté s (pixels réels). */
  function glyph(ctx, x, y, s, k, col) {
    var u = Math.max(1, Math.round(s / 9));
    ctx.fillStyle = col;
    if (k < 0.34) { ctx.fillRect(x + s * 0.12, y + s * 0.45, s * 0.3, u); ctx.fillRect(x + s * 0.56, y + s * 0.45, s * 0.3, u); }        // pointillés
    else if (k < 0.50) { ctx.fillRect(x + s * 0.14, y + s * 0.34, s * 0.72, u); ctx.fillRect(x + s * 0.14, y + s * 0.6, s * 0.72, u); }   // double ligne
    else if (k < 0.66) {                                                                                                                 // chevron de virage
      ctx.strokeStyle = col; ctx.lineWidth = u; ctx.beginPath();
      ctx.moveTo(x + s * 0.34, y + s * 0.2); ctx.lineTo(x + s * 0.66, y + s * 0.5); ctx.lineTo(x + s * 0.34, y + s * 0.8); ctx.stroke();
    }
    else if (k < 0.76) { ctx.fillRect(x + s * 0.34, y + s * 0.22, s * 0.32, s * 0.2); ctx.fillRect(x + s * 0.34, y + s * 0.5, s * 0.32, s * 0.32); } // borne
    else if (k < 0.82) { ctx.fillRect(x + s * 0.2, y + s * 0.45, s * 0.6, u); }
    else { for (var yy = 0; yy < s - 1; yy += 2 * u) for (var xx = ((yy / (2 * u)) % 2) * u; xx < s - 1; xx += 2 * u) ctx.fillRect(x + xx, y + yy, u, u); } // gravier
  }

  /* Zones occupées (textes, images, boutons, cartes), en pixels dans la section. */
  function obstacles(sec, box) {
    var out = [], w = document.createTreeWalker(sec, NodeFilter.SHOW_TEXT), t, range = document.createRange(), i, q;
    function add(q, pad) { if (q.width > 2 && q.height > 2) out.push([q.left - box.left - pad, q.top - box.top - pad, q.right - box.left + pad, q.bottom - box.top + pad]); }
    while ((t = w.nextNode())) if (t.nodeValue.trim()) { range.selectNodeContents(t); q = range.getClientRects(); for (i = 0; i < q.length; i++) add(q[i], 8); }
    Array.prototype.forEach.call(sec.querySelectorAll('img,video,input,button,a,svg,div,li,details,table'), function (e) {
      if (e.tagName === 'svg' && getComputedStyle(e).position === 'absolute') return;
      if (/^(DIV|LI|DETAILS|TABLE)$/.test(e.tagName)) {
        var s = getComputedStyle(e), c = s.backgroundColor;
        if ((c === 'transparent' || /, 0\)$/.test(c)) && !parseFloat(s.borderLeftWidth) && !parseFloat(s.borderTopWidth)) return;
      }
      add(e.getBoundingClientRect(), 8);
    });
    return out;
  }

  function build(f) {
    var box = f.sec.getBoundingClientRect(), W = document.documentElement.clientWidth, H = f.sec.clientHeight;
    if (!W || !H) return;
    var dpr = Math.min(2, window.devicePixelRatio || 1), css = W < 700 ? 12 : 15;
    if (W * H * dpr * dpr > 12e6) dpr = Math.max(1, Math.sqrt(12e6 / (W * H)));
    f.W = W; f.S = Math.round(css * dpr);
    f.cv.width = Math.round(W * dpr); f.cv.height = Math.round(H * dpr);
    f.cv.style.width = W + 'px'; f.cv.style.height = H + 'px'; f.cv.style.left = (-box.left) + 'px';
    f.pal = palette(f.sec);
    var cols = f.cols = Math.ceil(f.cv.width / f.S), rows = f.rows = Math.ceil(f.cv.height / f.S), cs = f.S / dpr, r, c;
    var busy = new Uint8Array(cols * rows);
    obstacles(f.sec, { left: 0, top: box.top }).forEach(function (o) {
      var c0 = Math.max(0, Math.floor(o[0] / cs)), c1 = Math.min(cols - 1, Math.floor(o[2] / cs)), r0 = Math.max(0, Math.floor(o[1] / cs)), r1 = Math.min(rows - 1, Math.floor(o[3] / cs));
      for (var y = r0; y <= r1; y++) for (var x = c0; x <= c1; x++) busy[y * cols + x] = 1;
    });
    f.grid = new Array(cols * rows); f.list = []; f.spots = [];
    for (r = 0; r < rows; r++) for (c = 0; c < cols; c++) {
      var nx = (c + f.seed) / 9, ny = (r + f.seed * 0.7) / 7;
      var n = noise(nx, ny) * 0.7 + noise(nx * 2.3, ny * 2.3) * 0.3;
      var edge = Math.abs((c + 0.5) / cols - 0.5) * 2, thr = 0.48 + 0.2 * (1 - edge * edge), i = r * cols + c;
      if (n <= thr) continue;
      var k = n > thr + 0.12 && hash(c >> 2, (r >> 2) + f.seed) > 0.6 ? 0.9 : hash(c + f.seed, r) * 0.82;
      var a = (f.pal.a0 + (f.pal.a1 - f.pal.a0) * hash(r + 3, c + 7)) * (busy[i] ? 0.4 : 1);
      f.grid[i] = [c, r, k, a]; f.list.push(i);
    }
    // Le viseur ne se pose que là où il tient en entier, loin de tout texte
    var R = f.R = W < 700 ? 2 : 3, m = R + 1;
    for (var q = 0; q < f.list.length; q++) {
      var g = f.grid[f.list[q]], ok = g[0] >= m && g[1] >= m && g[0] < cols - m - 1 && g[1] < rows - m - 1;
      for (r = -m; ok && r <= m; r++) for (c = -m; c <= m; c++) if (busy[(g[1] + r) * cols + g[0] + c]) { ok = false; break; }
      if (ok) f.spots.push(f.list[q]);
    }
    f.ev = null; f.flick = []; f.ready = true;
    for (q = 0; q < f.list.length; q++) cell(f, f.list[q]);
    if (mq.matches && f.spots.length) { f.ev = pick(f, 0); event(f, 2000); }
  }
  function cell(f, i, k, rgba) {
    var g = f.grid[i]; if (!g) return;
    glyph(f.ctx, g[0] * f.S, g[1] * f.S, f.S, k === undefined ? g[2] : k, rgba || 'rgba(' + f.pal.base + ',' + g[3] + ')');
  }
  function wipe(f, i) { f.ctx.clearRect((i % f.cols) * f.S, Math.floor(i / f.cols) * f.S, f.S, f.S); }
  function pick(f, now) {
    // de préférence un endroit visible à l'écran
    var top = -f.sec.getBoundingClientRect().top, H = window.innerHeight, u = f.sec.clientHeight / f.rows;
    var seen = f.spots.filter(function (i) { var y = Math.floor(i / f.cols) * u; return y > top + 70 && y < top + H - 70; });
    var l = seen.length ? seen : (mq.matches ? f.spots : []); if (!l.length) return null;
    var i = l[Math.floor(Math.random() * l.length)];
    return { c: i % f.cols, r: Math.floor(i / f.cols), t: now };
  }

  /* Viseur : 0 à 1,2 s danger repéré ; puis danger annoncé, avec les ondes de la voix ; puis tout s'efface. */
  function event(f, el) {
    var e = f.ev, S = f.S, x = f.ctx, R = f.R, m = R + 1, s = el / 1000, r, c;
    x.clearRect((e.c - m) * S, (e.r - m) * S, (2 * m + 1) * S, (2 * m + 1) * S);
    var hot = s < 1.2, rgb = hot ? f.pal.hit : f.pal.ok, fade = s < 3.8 ? Math.min(1, s * 4) : Math.max(0, 1 - (s - 3.8) / 0.8);
    for (r = -m; r <= m; r++) for (c = -m; c <= m; c++) {
      var i = (e.r + r) * f.cols + e.c + c, d = Math.max(Math.abs(c), Math.abs(r));
      if (d > R || fade === 0) { cell(f, i); continue; }
      x.fillStyle = 'rgba(' + rgb + ',' + (0.07 + 0.14 * (1 - d / (R + 1))) * fade + ')'; x.fillRect((e.c + c) * S, (e.r + r) * S, S, S);
      if (d > 1) cell(f, i, undefined, 'rgba(' + rgb + ',' + 0.8 * fade + ')');
    }
    if (fade === 0) return;
    var cx = (e.c + 0.5) * S, cy = (e.r + 0.5) * S, q = (R + 0.9) * S, L = S * 1.1, h = S * 1.25;
    x.strokeStyle = x.fillStyle = 'rgba(' + rgb + ',' + fade + ')'; x.lineWidth = Math.max(1.5, S / 9); x.lineJoin = 'round'; x.beginPath();
    [[-1, -1], [1, -1], [-1, 1], [1, 1]].forEach(function (p) {
      var a = cx + p[0] * q, b = cy + p[1] * q;
      x.moveTo(a, b - p[1] * L); x.lineTo(a, b); x.lineTo(a - p[0] * L, b);
    });
    x.stroke();
    if (hot) {                                            // panneau de danger
      x.beginPath(); x.moveTo(cx, cy - h); x.lineTo(cx + h * 1.1, cy + h * 0.8); x.lineTo(cx - h * 1.1, cy + h * 0.8); x.closePath(); x.fill();
      x.globalCompositeOperation = 'destination-out'; x.fillStyle = '#000';
      x.fillRect(cx - S * 0.11, cy - h * 0.42, S * 0.22, h * 0.62); x.fillRect(cx - S * 0.11, cy + h * 0.36, S * 0.22, S * 0.22);
      x.globalCompositeOperation = 'source-over';
    } else {                                              // la voix annonce
      x.beginPath(); x.moveTo(cx - h, cy - S * 0.35); x.lineTo(cx - h * 0.55, cy - S * 0.35); x.lineTo(cx, cy - h * 0.8); x.lineTo(cx, cy + h * 0.8); x.lineTo(cx - h * 0.55, cy + S * 0.35); x.lineTo(cx - h, cy + S * 0.35); x.closePath(); x.fill();
      var on = Math.floor((s - 1.2) * 4) % 3;
      for (r = 0; r <= on; r++) if (r < 2) { x.beginPath(); x.arc(cx + S * 0.05, cy, S * (0.6 + r * 0.5), -0.8, 0.8); x.stroke(); }
    }
  }

  function step(f, now) {
    f.flick.forEach(function (i) { wipe(f, i); cell(f, i); });
    f.flick = [];
    var e = f.ev, m = f.R + 1;
    for (var n = Math.min(26, f.list.length / 8), j = 0; j < n; j++) {
      var i = f.list[Math.floor(Math.random() * f.list.length)];
      if (e && Math.abs(i % f.cols - e.c) <= m && Math.abs(Math.floor(i / f.cols) - e.r) <= m) continue;
      wipe(f, i); cell(f, i, Math.random() * 0.82); f.flick.push(i);
    }
    if (e) { event(f, now - e.t); if (now - e.t > 4600) { f.ev = null; f.next = now + 2500 + Math.random() * 4000; } }
    else if (now > f.next) { f.ev = pick(f, now); if (!f.ev) f.next = now + 1500; }
  }
  function free(f) { f.ready = false; f.ev = null; f.cv.width = f.cv.height = 0; f.grid = f.list = null; }

  function start() {
    Array.prototype.forEach.call(document.querySelectorAll('main > section, section, footer'), function (sec, idx) {
      if (sec.parentElement.closest('section')) return;
      var cv = document.createElement('canvas'); cv.className = 'wj-fond'; cv.setAttribute('aria-hidden', 'true');
      cv.style.cssText = 'position:absolute;top:0;left:0;z-index:-1;pointer-events:none;max-width:none';
      sec.style.position = 'relative'; sec.style.isolation = 'isolate';
      sec.insertBefore(cv, sec.firstChild);
      fields.push({ sec: sec, cv: cv, ctx: cv.getContext('2d'), seed: 17 + idx * 131, next: 900 + Math.random() * 2500, ready: false, near: false, seen: false });
    });
    function of(el) { for (var i = 0; i < fields.length; i++) if (fields[i].sec === el) return fields[i]; }
    // Dessiné à l'approche, mémoire rendue quand la section est loin ; animé seulement à l'écran
    var near = new IntersectionObserver(function (en) { en.forEach(function (e) { var f = of(e.target); f.near = e.isIntersecting; if (f.near) { if (!f.ready) build(f); } else if (f.ready) free(f); }); }, { rootMargin: '600px 0px' });
    var seen = new IntersectionObserver(function (en) { en.forEach(function (e) { of(e.target).seen = e.isIntersecting; }); });
    var ro = new ResizeObserver(function (en) { en.forEach(function (e) { var f = of(e.target); if (f.near) build(f); }); });
    fields.forEach(function (f) { near.observe(f.sec); seen.observe(f.sec); ro.observe(f.sec); });
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(function () { fields.forEach(function (f) { if (f.near) build(f); }); });
    if (mq.matches) return;
    var last = 0;
    requestAnimationFrame(function tick(now) {
      if (now - last > 120) { last = now; if (!document.documentElement.classList.contains('sans-fond')) fields.forEach(function (f) { if (f.ready && f.seen && f.list.length) step(f, now); }); }
      requestAnimationFrame(tick);
    });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
})();
