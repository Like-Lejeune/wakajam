/* WakaJam — site vitrine : téléphone animé et formulaire iPhone.
   Les données des exemples (window.WJ) viennent de fr.data.js ou en.data.js. */
(function () {
  'use strict';
  var WJ = window.WJ;
  var $ = function (id) { return document.getElementById(id); };

  /* ---------- Téléphone animé ---------- */
  function initPhone() {
    if (!WJ || !$('wj-scene')) return;
    var SC = WJ.SC, FRAMES = 11, STEP = 950;
    var state = { s: 0, i: 0 };
    var timer = null;
    var mq = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : null;
    var tabs = Array.prototype.slice.call(document.querySelectorAll('.wj-tab'));
    var lastScene = -1;

    function bez(p, t) {
      var u = 1 - t;
      function c(k) { return u * u * u * p[0][k] + 3 * u * u * t * p[1][k] + 3 * u * t * t * p[2][k] + t * t * t * p[3][k]; }
      return [c(0), c(1)];
    }
    function fmt(n) { return n.toFixed(2).replace('.', WJ.DEC); }

    function draw() {
      var sc = SC[state.s], i = state.i;
      var speed = sc.speeds[i], over = speed > sc.limit, before = i < 7;

      if (state.s !== lastScene) {
        var scene = $('wj-scene');
        scene.className = state.s % 2 ? 'wj-sa' : 'wj-sb';
        $('wj-road').setAttribute('d', sc.road);
        $('wj-roaddash').setAttribute('d', sc.road);
        $('wj-icon').setAttribute('d', sc.icon);
        $('wj-alert-text').textContent = sc.text;
        $('wj-clear-text').textContent = sc.clear;
        var al = $('wj-alert');
        al.style.background = sc.bg; al.style.color = sc.fg;
        $('wj-haz').setAttribute('fill', sc.haz);
        $('wj-limit').textContent = sc.limit;
        var dx = bez(sc.pts, 0.1)[0].toFixed(1);
        $('wj-ring').setAttribute('cx', dx); $('wj-dot').setAttribute('cx', dx);
        tabs.forEach(function (b, k) {
          var on = k === state.s;
          b.setAttribute('aria-pressed', on ? 'true' : 'false');
          b.style.background = on ? '#F2B705' : 'transparent';
          b.style.color = on ? '#1D2321' : '#F6F4EE';
          b.style.borderColor = on ? '#F2B705' : '#5B625F';
        });
        lastScene = state.s;
      }

      $('wj-alert').hidden = !before;
      $('wj-clear').hidden = before;
      var sp = $('wj-speed');
      sp.textContent = speed;
      sp.style.color = over ? '#F2B705' : '#F6F4EE';
      $('wj-limit').className = over ? 'wj-over' : '';
      $('wj-roaddash').setAttribute('class', speed > 0 ? 'wj-dash' : '');
      var h = bez(sc.pts, 0.95 - i * 0.135), hz = $('wj-haz');
      hz.style.display = before ? '' : 'none';
      hz.setAttribute('cx', h[0].toFixed(1)); hz.setAttribute('cy', h[1].toFixed(1));
      var dist = before ? sc.d0 * (6 - i) / 6 : sc.next;
      $('wj-pk').textContent = WJ.PKL + ' ' + (42.6 + state.s * 3.2 + i * 0.05).toFixed(1).replace('.', WJ.DEC);
      $('wj-dist').textContent = WJ.DLABEL + fmt(dist) + ' km';
    }

    function reduced() { return !!(mq && mq.matches); }
    function stop() { if (timer) { clearInterval(timer); timer = null; } }
    function start() {
      stop();
      if (reduced() || document.hidden) return;
      timer = setInterval(function () {
        state.i += 1;
        if (state.i >= FRAMES) { state.i = 0; state.s = (state.s + 1) % SC.length; }
        draw();
      }, STEP);
    }

    tabs.forEach(function (b) {
      b.addEventListener('click', function () {
        state.s = parseInt(b.getAttribute('data-k'), 10) || 0;
        state.i = 0;
        draw(); start();
      });
    });
    if (mq) {
      var onChange = function () { if (reduced()) { state.i = 0; draw(); } start(); };
      if (mq.addEventListener) mq.addEventListener('change', onChange); else if (mq.addListener) mq.addListener(onChange);
    }
    document.addEventListener('visibilitychange', start);
    draw(); start();
  }

  /* ---------- Formulaire « Sur iPhone ? » : ouvre WhatsApp ---------- */
  function initIphoneForm() {
    var form = $('wj-iphone');
    if (!form) return;
    form.addEventListener('submit', function (e) {
      e.preventDefault();
      var tel = (form.elements.tel.value || '').trim();
      if (!tel) return;
      var msg = (document.documentElement.lang === 'en'
        ? 'Hello, please let me know when WakaJam is available on iPhone. My number: '
        : 'Bonjour, prévenez-moi quand WakaJam sera sur iPhone. Mon numéro : ') + tel;
      window.open('https://wa.me/' + form.getAttribute('data-wa') + '?text=' + encodeURIComponent(msg), '_blank', 'noopener');
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function () { initPhone(); initIphoneForm(); });
  } else { initPhone(); initIphoneForm(); }
})();
