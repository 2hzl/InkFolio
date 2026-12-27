import 'dart:convert';

/// 墨海浏览器受控调试注入脚本集合（与 `BrowserDebugBridge` 解耦以保持单文件精简）
class BrowserDebugHookScripts {
  BrowserDebugHookScripts._();

  /// 幂等页面采集 Hook：
  /// - 拦截 `console.log/info/warn/error/debug`
  /// - 捕获未处理错误 `error` 与 `unhandledrejection`
  /// - 拦截 `fetch` 与 `XMLHttpRequest`（含请求体 ≤2KB 与文本类响应预览 ≤4KB）
  /// - 接入 `PerformanceObserver('resource')` 补齐图片/脚本/CSS/媒体资源条目（跳过 fetch/xhr 防重复）
  static String buildCaptureHookJs() => r'''
(function(){
  if (window.__mohaiDbgHooked) return;
  window.__mohaiDbgHooked = true;
  var post = function(payload){
    try {
      if (window.flutter_inappwebview && typeof window.flutter_inappwebview.callHandler === 'function') {
        window.flutter_inappwebview.callHandler('mohaiBrowserDebug', payload);
      }
    } catch (_) {}
  };
  var fmtArg = function(a){
    if (typeof a === 'string') return a;
    try { return JSON.stringify(a); } catch (_) { return String(a); }
  };
  var clipBody = function(b, max){
    if (b == null) return '';
    if (typeof b === 'string') return b.slice(0, max);
    if (typeof URLSearchParams !== 'undefined' && b instanceof URLSearchParams) return b.toString().slice(0, max);
    return '';
  };
  var isTextMime = function(ct, url){
    var m = String(ct || '').toLowerCase();
    var u = String(url || '').toLowerCase().split('#')[0].split('?')[0];
    return m.indexOf('json') >= 0 || m.indexOf('text/') >= 0 || m.indexOf('xml') >= 0 ||
      m.indexOf('javascript') >= 0 || m.indexOf('mpegurl') >= 0 ||
      u.endsWith('.m3u8') || u.endsWith('.json') || u.endsWith('.txt');
  };
  ['log','info','warn','error','debug'].forEach(function(lv){
    var orig = console[lv];
    if (typeof orig !== 'function') return;
    console[lv] = function(){
      try {
        var parts = [];
        for (var i = 0; i < arguments.length; i++) parts.push(fmtArg(arguments[i]));
        post({ kind: 'console', level: lv, message: parts.join(' ').slice(0, 4000) });
      } catch (_) {}
      return orig.apply(this, arguments);
    };
  });
  window.addEventListener('error', function(e){
    try {
      var msg = (e && e.message) ? e.message : 'Uncaught error';
      var src = (e && e.filename) ? (e.filename + ':' + (e.lineno || 0)) : 'uncaught';
      post({ kind: 'console', level: 'error', source: src, message: String(msg).slice(0, 4000) });
    } catch (_) {}
  });
  window.addEventListener('unhandledrejection', function(e){
    try {
      var r = e && e.reason;
      var msg = (r && r.stack) ? r.stack : (r && r.message ? r.message : fmtArg(r));
      post({ kind: 'console', level: 'error', source: 'unhandledrejection', message: String(msg || 'Promise rejected').slice(0, 4000) });
    } catch (_) {}
  });
  var origFetch = window.fetch;
  if (typeof origFetch === 'function') {
    window.fetch = function(input, init){
      var t0 = Date.now();
      var url = typeof input === 'string' ? input : (input && input.url ? input.url : String(input));
      var method = (init && init.method) || (input && input.method) || 'GET';
      var reqBody = clipBody(init && init.body, 2000);
      var reqHdrs = {};
      try {
        var h = (init && init.headers) || (input && input.headers);
        if (h && typeof h.forEach === 'function') h.forEach(function(v, k){ reqHdrs[k] = v; });
        else if (h && typeof h === 'object') reqHdrs = h;
      } catch (_) {}
      return origFetch.apply(this, arguments).then(function(res){
        var resHdrs = {};
        try { if (res.headers && res.headers.forEach) res.headers.forEach(function(v, k){ resHdrs[k] = v; }); } catch (_) {}
        var ct = (res.headers && res.headers.get && res.headers.get('content-type')) || '';
        var bytes = parseInt((res.headers && res.headers.get && res.headers.get('content-length')) || '0', 10) || 0;
        var base = {
          kind: 'network',
          url: String(url),
          method: String(method).toUpperCase(),
          status: res.status || 0,
          initiatorType: 'fetch',
          startTimeMs: t0,
          durationMs: Date.now() - t0,
          requestHeaders: reqHdrs,
          responseHeaders: resHdrs,
          responseBytes: bytes,
          requestBody: reqBody
        };
        if (isTextMime(ct, url) && bytes <= 262144 && typeof res.clone === 'function') {
          try {
            res.clone().text().then(function(txt){
              base.responsePreview = String(txt || '').slice(0, 4000);
              if (!base.responseBytes && txt) base.responseBytes = txt.length;
              post(base);
            }, function(){ post(base); });
          } catch (_) { post(base); }
        } else {
          post(base);
        }
        return res;
      }, function(err){
        post({
          kind: 'network',
          url: String(url),
          method: String(method).toUpperCase(),
          status: 0,
          initiatorType: 'fetch',
          startTimeMs: t0,
          durationMs: Date.now() - t0,
          requestHeaders: reqHdrs,
          requestBody: reqBody,
          error: err ? String(err) : 'fetch failed'
        });
        throw err;
      });
    };
  }
  var origOpen = XMLHttpRequest.prototype.open;
  var origSend = XMLHttpRequest.prototype.send;
  var origSetHdr = XMLHttpRequest.prototype.setRequestHeader;
  XMLHttpRequest.prototype.open = function(method, url){
    this.__mDbg = { method: String(method || 'GET').toUpperCase(), url: String(url || ''), reqHeaders: {}, reqBody: '', t0: 0 };
    return origOpen.apply(this, arguments);
  };
  XMLHttpRequest.prototype.setRequestHeader = function(k, v){
    try { if (this.__mDbg) this.__mDbg.reqHeaders[k] = v; } catch (_) {}
    return origSetHdr.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function(body){
    var self = this;
    var meta = self.__mDbg;
    if (meta) {
      meta.t0 = Date.now();
      meta.reqBody = clipBody(body, 2000);
      self.addEventListener('loadend', function(){
        var rawRes = '', resHdrs = {};
        try {
          rawRes = self.getAllResponseHeaders() || '';
          rawRes.split(/\r?\n/).forEach(function(line){
            var idx = line.indexOf(':');
            if (idx > 0) resHdrs[line.slice(0, idx).trim().toLowerCase()] = line.slice(idx + 1).trim();
          });
        } catch (_) {}
        var ct = resHdrs['content-type'] || '';
        var bytes = parseInt(resHdrs['content-length'] || '0', 10) || 0;
        var preview = '';
        try {
          if ((!self.responseType || self.responseType === 'text') && isTextMime(ct, meta.url) &&
              typeof self.responseText === 'string' && self.responseText.length <= 262144) {
            preview = self.responseText.slice(0, 4000);
            if (!bytes) bytes = self.responseText.length;
          }
        } catch (_) {}
        post({
          kind: 'network',
          url: meta.url,
          method: meta.method,
          status: self.status || 0,
          initiatorType: 'xhr',
          startTimeMs: meta.t0,
          durationMs: Date.now() - meta.t0,
          requestHeaders: meta.reqHeaders,
          responseHeaders: resHdrs,
          responseBytes: bytes,
          requestBody: meta.reqBody,
          responsePreview: preview,
          error: self.status === 0 ? 'network error' : ''
        });
      }, { once: true });
    }
    return origSend.apply(this, arguments);
  };
  try {
    if (typeof PerformanceObserver === 'function') {
      var po = new PerformanceObserver(function(list){
        var entries = list.getEntries ? list.getEntries() : [];
        for (var i = 0; i < entries.length; i++) {
          var e = entries[i];
          var init = String(e.initiatorType || 'perf').toLowerCase();
          if (init === 'fetch' || init === 'xmlhttprequest') continue;
          if (!e.name || e.name.indexOf('http') !== 0) continue;
          post({
            kind: 'network',
            url: String(e.name),
            method: 'GET',
            status: (typeof e.responseStatus === 'number' && e.responseStatus > 0) ? e.responseStatus : 200,
            initiatorType: init || 'perf',
            startTimeMs: Math.round((performance.timeOrigin || Date.now()) + (e.startTime || 0)),
            durationMs: Math.round(e.duration || 0),
            responseBytes: Math.round(e.transferSize || e.encodedBodySize || 0)
          });
        }
      });
      po.observe({ entryTypes: ['resource'] });
    }
  } catch (_) {}
})();
''';

  /// 采集当前网页 DOM 摘要、Meta 列表、媒体直链与可选 CSS 选择器实时测试结果
  static String buildInspectDomJs({String selector = '', int limit = 25}) {
    final selLit = jsonEncode(selector.trim());
    final safeLimit = limit.clamp(1, 50);
    return '''
(function(){
  try {
    var totalNodes = 0, maxDepth = 0;
    var walker = function(node, d){
      if (!node || totalNodes > 5000) return;
      totalNodes++;
      if (d > maxDepth) maxDepth = d;
      var ch = node.children;
      if (!ch) return;
      for (var i = 0; i < ch.length; i++) walker(ch[i], d + 1);
    };
    if (document.documentElement) walker(document.documentElement, 1);
    var countTag = function(t){ return document.getElementsByTagName(t).length; };
    var metas = [];
    var metaNodes = document.querySelectorAll('meta[name], meta[property]');
    for (var m = 0; m < metaNodes.length && metas.length < 25; m++) {
      var mn = metaNodes[m].getAttribute('name') || metaNodes[m].getAttribute('property') || '';
      var mc = metaNodes[m].getAttribute('content') || '';
      if (mn && mc) metas.push({ name: mn, content: mc.slice(0, 240) });
    }
    var mediaUrls = [], seen = {};
    document.querySelectorAll('video, audio, video source, audio source').forEach(function(el){
      var u = el.currentSrc || el.src || el.getAttribute('src') || '';
      if (u && !seen[u] && mediaUrls.length < 30) { seen[u] = 1; mediaUrls.push(u); }
    });
    var sel = $selLit;
    var matchedCount = 0, matches = [], selectorError = '';
    if (sel) {
      try {
        var list = document.querySelectorAll(sel);
        matchedCount = list.length;
        for (var j = 0; j < list.length && j < $safeLimit; j++) {
          var el = list[j];
          matches.push({
            index: j,
            tag: String(el.tagName || '').toLowerCase(),
            id: el.id || '',
            classes: typeof el.className === 'string' ? el.className.trim().slice(0, 120) : '',
            text: String(el.innerText || el.textContent || '').replace(/\\s+/g, ' ').trim().slice(0, 180),
            href: el.getAttribute && el.getAttribute('href') ? String(el.href || el.getAttribute('href')) : '',
            src: el.getAttribute && el.getAttribute('src') ? String(el.currentSrc || el.src || el.getAttribute('src')) : ''
          });
        }
      } catch (err) {
        selectorError = String(err && err.message ? err.message : err);
      }
    }
    return JSON.stringify({
      ok: true,
      data: {
        summary: {
          totalNodes: totalNodes,
          maxDepth: maxDepth,
          title: document.title || '',
          url: location.href || '',
          counts: {
            video: countTag('video'),
            audio: countTag('audio'),
            iframe: countTag('iframe'),
            img: countTag('img'),
            script: countTag('script'),
            a: countTag('a'),
            form: countTag('form')
          },
          metas: metas,
          mediaUrls: mediaUrls
        },
        selector: sel,
        matchedCount: matchedCount,
        matches: matches,
        selectorError: selectorError
      }
    });
  } catch (e) {
    return JSON.stringify({ ok: false, message: String(e) });
  }
})();
''';
  }

  /// 采集当前网页环境、Navigation Timing 指标与待宿主脱敏的 Storage 条目（Cookie 仅返回数量）
  static String buildInspectStorageJs() => r'''
(function(){
  try {
    var dumpStore = function(s){
      var out = [];
      if (!s) return out;
      try {
        for (var i = 0; i < s.length && i < 80; i++) {
          var k = s.key(i);
          if (k == null) continue;
          var v = String(s.getItem(k) || '');
          out.push({ key: String(k), size: v.length, value: v.slice(0, 300) });
        }
      } catch (_) {}
      return out;
    };
    var timing = { dnsMs: 0, tcpMs: 0, ttfbMs: 0, domInteractiveMs: 0, loadMs: 0 };
    try {
      var nav = performance.getEntriesByType && performance.getEntriesByType('navigation');
      if (nav && nav[0]) {
        var n = nav[0];
        timing.dnsMs = Math.max(0, Math.round((n.domainLookupEnd || 0) - (n.domainLookupStart || 0)));
        timing.tcpMs = Math.max(0, Math.round((n.connectEnd || 0) - (n.connectStart || 0)));
        timing.ttfbMs = Math.max(0, Math.round((n.responseStart || 0) - (n.requestStart || 0)));
        timing.domInteractiveMs = Math.max(0, Math.round(n.domInteractive || 0));
        timing.loadMs = Math.max(0, Math.round(n.loadEventEnd || n.duration || 0));
      }
    } catch (_) {}
    var rawCookie = '';
    try { rawCookie = document.cookie || ''; } catch (_) {}
    var cookieCount = rawCookie.trim() ? rawCookie.split(';').filter(function(c){ return c.trim().length > 0; }).length : 0;
    return JSON.stringify({
      ok: true,
      data: {
        url: location.href || '',
        title: document.title || '',
        ua: navigator.userAgent || '',
        viewport: String(window.innerWidth || 0) + 'x' + String(window.innerHeight || 0),
        cookieCount: cookieCount,
        timing: timing,
        localStorage: dumpStore(window.localStorage),
        sessionStorage: dumpStore(window.sessionStorage)
      }
    });
  } catch (e) {
    return JSON.stringify({ ok: false, message: String(e) });
  }
})();
''';
}
