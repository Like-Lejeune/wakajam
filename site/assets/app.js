/* WakaJam — site vitrine : film de l'application et formulaire iPhone. */
(function () {
  'use strict';
  var $ = function (id) { return document.getElementById(id); };

  /* ---------- Téléphone : film de la vraie application ---------- */
  function initPhone() {
    var v = $('wj-film'), btn = $('wj-pause');
    if (!v) return;
    var tabs = Array.prototype.slice.call(document.querySelectorAll('.wj-tab'));
    var mq = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : null;
    var visible = true, stopped = false; // stopped : pause demandée par le visiteur

    function reduced() { return !!(mq && mq.matches); }
    function play() { var p = v.play(); if (p && p.catch) p.catch(function () {}); }
    function sync() { if (reduced() || stopped || !visible || document.hidden) v.pause(); else play(); }
    function show(k) {
      tabs.forEach(function (b, i) {
        var on = i === k;
        b.setAttribute('aria-pressed', on ? 'true' : 'false');
        b.style.background = on ? '#F2B705' : 'transparent';
        b.style.color = on ? '#1D2321' : '#F6F4EE';
        b.style.borderColor = on ? '#F2B705' : '#5B625F';
      });
    }
    var at = function (b) { return parseFloat(b.getAttribute('data-t')) || 0; };
    v.addEventListener('timeupdate', function () {
      var k = 0;
      tabs.forEach(function (b, i) { if (v.currentTime + 0.25 >= at(b)) k = i; });
      show(k);
    });
    tabs.forEach(function (b, i) {
      b.addEventListener('click', function () {
        v.currentTime = at(b); show(i);
        if (!reduced()) { stopped = false; sync(); }
      });
    });
    function label() {
      btn.setAttribute('aria-label', btn.getAttribute(v.paused ? 'data-play' : 'data-pause'));
      btn.querySelector('path').setAttribute('d', v.paused ? 'M8 5l11 7-11 7z' : 'M8 5v14 M16 5v14');
    }
    v.addEventListener('play', label); v.addEventListener('pause', label);
    btn.addEventListener('click', function () {
      if (v.paused) { stopped = false; play(); } else { stopped = true; v.pause(); }
    });
    // Hébergeur sans lecture partielle : on charge le film entier pour pouvoir avancer
    var whole = false;
    function ensureSeekable() {
      var r = v.seekable;
      if (whole || !v.duration || (r.length && r.end(r.length - 1) > 1)) return;
      whole = true;
      fetch(v.currentSrc).then(function (x) { return x.blob(); }).then(function (b) {
        v.src = URL.createObjectURL(b); sync();
      }).catch(function () {});
    }
    v.addEventListener('loadedmetadata', ensureSeekable);
    ensureSeekable();
    if (mq && mq.addEventListener) mq.addEventListener('change', sync);
    document.addEventListener('visibilitychange', sync);
    // Hors de l'écran, le film s'arrête : batterie et données du visiteur
    if ('IntersectionObserver' in window) {
      new IntersectionObserver(function (e) { visible = e[e.length - 1].isIntersecting; sync(); }).observe(v);
    }
    sync();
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

  /* ---------- Copier le lien ---------- */
  function initCopy() {
    var b = $('wj-copy');
    if (!b) return;
    var label = b.textContent, t = null;
    function done() {
      b.textContent = b.getAttribute('data-done');
      clearTimeout(t); t = setTimeout(function () { b.textContent = label; }, 2500);
    }
    function fallback() { window.prompt(label, b.getAttribute('data-url')); }
    b.addEventListener('click', function () {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(b.getAttribute('data-url')).then(done, fallback);
      } else fallback();
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function () { initPhone(); initIphoneForm(); initCopy(); });
  } else { initPhone(); initIphoneForm(); initCopy(); }
})();
