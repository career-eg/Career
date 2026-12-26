/* CareerK — share a tool (المساعد الطبي، حاسبة التغذية، اعمل CV) to WhatsApp / Telegram groups.
   - On phones: the system share sheet, with the tool's picture attached when the phone allows it.
   - Otherwise: a small sheet with WhatsApp, Telegram and copy.
   - The link opens the tool itself; the group sees the tool's preview card (og:image on each page).
   Nothing personal is shared: only the tool's name, a short line and its public link.
   Usage: ckShareTool('rx'); or on the home page long-press / the ↗ icon on a tool tile. */
(function(){
  var BASE = 'https://careerk.net';
  var TOOLS = {
    rx: {
      path: '/rx-assistant.html', img: '/og/tool-rx.jpg', name: 'المساعد الطبي AI',
      text: '🤖 روشتة خطها مش مقروء؟ سؤال عن جرعة أو تداخل أو بديل؟\nالمساعد الطبي AI على كريرك بيقرالك الروشتة سطر سطر، ويرد على أسئلتك الطبية في دقايق.\nمجاني للصيادلة 👇'
    },
    nutrition: {
      path: '/nutrition-tools.html', img: '/og/tool-nutrition.jpg', name: 'حاسبة التغذية',
      text: '🥗 حاسبة التغذية من كريرك\nاحسب الـ BMI والسعرات اليومية لعميلك، واعمله وجبة مصرية بالسعرات في ثواني.\nمجانية 👇'
    },
    cv: {
      path: '/cv-builder.html', img: '/og/tool-cv.jpg', name: 'اعمل CV',
      text: '📄 اعمل CV صيدلي احترافي بالإنجليزي في دقايق\nبتملاه بالعربي، ويطلعلك جاهز للطباعة.\nمجاني على كريرك 👇'
    }
  };
  function data(key){
    var t = TOOLS[key]; if (!t) return null;
    return { key: key, title: t.name + ' — CareerK', text: t.text, url: BASE + t.path + '?ref=share', img: t.img };
  }
  function esc(s){ return String(s).replace(/[&<>"']/g, function(c){ return { '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;' }[c]; }); }
  function css(){
    if (document.getElementById('ckShareCss')) return;
    var s = document.createElement('style'); s.id = 'ckShareCss';
    s.textContent = '.ckshare{position:fixed;inset:0;background:rgba(6,47,48,.45);z-index:9999;display:flex;align-items:flex-end;justify-content:center;opacity:0;transition:opacity .18s}'
      + '.ckshare.show{opacity:1}.ckshare-card{background:#FFFBF5;width:100%;max-width:520px;border-radius:22px 22px 0 0;padding:10px 16px calc(16px + env(safe-area-inset-bottom));transform:translateY(30px);transition:transform .2s;direction:rtl;font-family:Tajawal,system-ui,sans-serif}'
      + '.ckshare.show .ckshare-card{transform:none}.ckshare-grip{width:44px;height:5px;border-radius:3px;background:#E6E2DA;margin:0 auto 10px}'
      + '.ckshare h4{margin:0 0 10px;font-size:17px;font-weight:900;color:#0D3B3B}'
      + '.ckshare-prev{display:flex;gap:10px;align-items:center;background:#fff;border:1px solid #E6E2DA;border-radius:14px;padding:8px;margin-bottom:12px}'
      + '.ckshare-prev img{width:96px;height:50px;object-fit:cover;border-radius:8px;flex:0 0 auto}.ckshare-prev div{font-size:13px;font-weight:700;color:#4a4250;line-height:1.5;white-space:pre-line;max-height:60px;overflow:hidden}'
      + '.ckshare-grid{display:grid;grid-template-columns:repeat(3,1fr);gap:10px}.ckshare-grid a,.ckshare-grid button{border:0;background:none;text-decoration:none;color:#1e1a24;font:800 13px Tajawal,system-ui,sans-serif;display:flex;flex-direction:column;align-items:center;gap:6px;cursor:pointer}'
      + '.ckshare-grid i{font-style:normal;width:52px;height:52px;border-radius:16px;display:grid;place-items:center;color:#fff;font-size:22px}';
    document.head.appendChild(s);
  }
  function sheet(d){
    css();
    var el = document.getElementById('ckShareSheet');
    if (!el){ el = document.createElement('div'); el.id = 'ckShareSheet'; el.className = 'ckshare'; document.body.appendChild(el);
      el.addEventListener('click', function(e){ if (e.target === el) close(); }); }
    var full = d.text + '\n' + d.url, enc = encodeURIComponent;
    el.innerHTML = '<div class="ckshare-card" role="dialog" aria-label="مشاركة الأداة"><div class="ckshare-grip"></div><h4>شارك «' + esc(d.title.replace(' — CareerK', '')) + '» مع زمايلك</h4>'
      + '<div class="ckshare-prev"><img src="' + esc(d.img) + '" alt=""><div>' + esc(d.text) + '</div></div>'
      + '<div class="ckshare-grid">'
      + '<a data-ch="wa" target="_blank" rel="noopener" href="https://wa.me/?text=' + enc(full) + '"><i style="background:#25d366">💬</i>واتساب</a>'
      + '<a data-ch="tg" target="_blank" rel="noopener" href="https://t.me/share/url?url=' + enc(d.url) + '&text=' + enc(d.text) + '"><i style="background:#229ed9">✈️</i>تليجرام</a>'
      + '<button type="button" data-ch="copy"><i style="background:#062F30">🔗</i>نسخ</button></div></div>';
    el.querySelector('[data-ch="copy"]').onclick = function(){
      var done = function(){ note('اتنسخ ✓ الصقه في أي جروب'); close(); };
      if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(full).then(done, function(){ prompt('انسخ:', full); close(); });
      else { prompt('انسخ:', full); close(); }
    };
    el.querySelectorAll('a').forEach(function(a){ a.addEventListener('click', function(){ setTimeout(close, 50); }); });
    requestAnimationFrame(function(){ el.classList.add('show'); });
  }
  function close(){ var el = document.getElementById('ckShareSheet'); if (el) el.classList.remove('show'); }
  function note(t){
    if (typeof window.toast === 'function') { try { window.toast(t, 'success'); return; } catch(_){} }
    var d = document.createElement('div'); d.textContent = t;
    d.style.cssText = 'position:fixed;left:50%;bottom:90px;transform:translateX(-50%);background:#1e1a24;color:#fff;padding:10px 16px;border-radius:12px;font:700 14px Tajawal,sans-serif;z-index:10000';
    document.body.appendChild(d); setTimeout(function(){ d.remove(); }, 2600);
  }
  var imgCache = {};
  function imgFile(d){
    if (imgCache[d.key]) return Promise.resolve(imgCache[d.key]);
    return fetch(d.img).then(function(r){ return r.ok ? r.blob() : null; }).then(function(b){
      if (!b) return null; var f = new File([b], 'careerk-' + d.key + '.jpg', { type: 'image/jpeg' }); imgCache[d.key] = f; return f;
    }).catch(function(){ return null; });
  }
  window.ckShareTool = function(key){
    var d = data(key); if (!d) return;
    try { if (typeof fbq === 'function') fbq('trackCustom', 'ShareTool', { tool: key }); } catch(_){}
    if (!navigator.share) return sheet(d);
    // with the picture when the phone allows sharing files, otherwise text + link (the group still gets the preview card)
    return imgFile(d).then(function(f){
      var withImg = f && navigator.canShare && navigator.canShare({ files: [f] });
      var payload = withImg ? { files: [f], title: d.title, text: d.text + '\n' + d.url } : { title: d.title, text: d.text + '\n', url: d.url };
      return navigator.share(payload);
    }).catch(function(err){ if (err && err.name === 'AbortError') return; sheet(d); });
  };
  window.ckToolShareData = data;

  // Long-press (or right-click) on any element with data-share-tool="rx|nutrition|cv" opens the share.
  var timer = null, fired = false, sx = 0, sy = 0;
  function start(e){
    var el = e.target.closest && e.target.closest('[data-share-tool]'); if (!el) return;
    fired = false; var p = e.touches ? e.touches[0] : e; sx = p.clientX; sy = p.clientY;
    clearTimeout(timer);
    timer = setTimeout(function(){ if (fired) return; fired = true; if (navigator.vibrate) try { navigator.vibrate(15); } catch(_){} window.ckShareTool(el.getAttribute('data-share-tool')); }, 550);
  }
  function move(e){ var p = e.touches ? e.touches[0] : e; if (Math.abs(p.clientX - sx) > 10 || Math.abs(p.clientY - sy) > 10) clearTimeout(timer); }
  function end(){ clearTimeout(timer); }
  document.addEventListener('touchstart', start, { passive: true });
  document.addEventListener('touchmove', move, { passive: true });
  document.addEventListener('touchend', end); document.addEventListener('touchcancel', end);
  document.addEventListener('mousedown', function(e){ if (e.button === 0) start(e); });
  document.addEventListener('mousemove', function(e){ if (timer) move(e); });
  document.addEventListener('mouseup', end);
  // after a long-press, don't also open the tool
  document.addEventListener('click', function(e){
    if (fired && e.target.closest && e.target.closest('[data-share-tool]')){ e.preventDefault(); e.stopPropagation(); fired = false; }
  }, true);
  document.addEventListener('contextmenu', function(e){
    var el = e.target.closest && e.target.closest('[data-share-tool]'); if (!el) return;
    e.preventDefault(); clearTimeout(timer);
    if (!fired){ fired = true; window.ckShareTool(el.getAttribute('data-share-tool')); }
  });
})();
