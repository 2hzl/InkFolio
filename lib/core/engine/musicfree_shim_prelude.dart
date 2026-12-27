import 'dart:convert' as convert;

/// 纯中立 MusicFree CommonJS 插件沙箱引导脚本（零内置商业插件或域名）
///
/// 内置轻量 `require(...)` 垫片：
/// - `axios`（通过宿主受控同步泵站队列执行 HTTP）
/// - `cheerio`（复用原生 Dart `HikerDomBridge` 选择器）
/// - `crypto-js`（复用预加载的 `globalThis.CryptoJS`）
/// - `he`（HTML 实体编解码）
/// - `dayjs`（常用时间戳与格式化）
///
/// 配合 `MusicFreePluginRunner` 的 `__mfDrainHttp` / `__mfDeliverHttp` / `__mfReadState` 泵站模型，
/// 在 Windows / Linux / Android / iOS / macOS 全端稳定运行，零 async onMessage FFI 风险。
class MusicFreeShimPrelude {
  MusicFreeShimPrelude._();

  static String build({
    required String rawCode,
    required String method,
    required String argsJson,
  }) {
    return '''
(function (global) {
  var __httpSeq = 0;
  var __pendingHttp = [];
  var __httpCallbacks = Object.create(null);
  var __state = { done: false, result: null, error: null };

  function __toStr(v) { return v == null ? '' : String(v); }

  function __decodeEntities(s) {
    return __toStr(s)
      .replace(/&amp;/g, '&')
      .replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>')
      .replace(/&quot;/g, '"')
      .replace(/&#39;|&apos;/g, "'")
      .replace(/&nbsp;/g, ' ')
      .replace(/&#(\\d+);/g, function (_, n) { return String.fromCharCode(parseInt(n, 10)); })
      .replace(/&#x([0-9a-fA-F]+);/g, function (_, h) { return String.fromCharCode(parseInt(h, 16)); });
  }

  function __encodeEntities(s) {
    return __toStr(s)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function __buildQuery(url, params) {
    if (!params || typeof params !== 'object') return url;
    var parts = [];
    for (var k in params) {
      if (params[k] === undefined || params[k] === null) continue;
      parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(String(params[k])));
    }
    if (!parts.length) return url;
    return url + (url.indexOf('?') >= 0 ? '&' : '?') + parts.join('&');
  }

  function __enqueueHttp(cfg) {
    cfg = typeof cfg === 'string' ? { url: cfg } : (cfg || {});
    var rawUrl = __toStr(cfg.url);
    if (cfg.baseURL && !/^https?:\\/\\//i.test(rawUrl)) {
      rawUrl = __toStr(cfg.baseURL).replace(/\\/+\$/, '') + '/' + rawUrl.replace(/^\\/+/, '');
    }
    var finalUrl = __buildQuery(rawUrl, cfg.params);
    var id = ++__httpSeq;
    return new Promise(function (resolve, reject) {
      __httpCallbacks[id] = { resolve: resolve, reject: reject };
      __pendingHttp.push({
        id: id,
        url: finalUrl,
        method: __toStr(cfg.method || 'GET').toUpperCase(),
        headers: cfg.headers || {},
        data: cfg.data !== undefined ? cfg.data : cfg.body,
        responseType: __toStr(cfg.responseType || 'json'),
        timeout: cfg.timeout || 8000
      });
    });
  }

  var __axios = function (urlOrCfg, maybeCfg) {
    if (typeof urlOrCfg === 'string') {
      var merged = Object.assign({}, maybeCfg || {}, { url: urlOrCfg });
      return __enqueueHttp(merged);
    }
    return __enqueueHttp(urlOrCfg);
  };
  __axios.request = __axios;
  __axios.get = function (url, cfg) { return __enqueueHttp(Object.assign({}, cfg || {}, { url: url, method: 'GET' })); };
  __axios.delete = function (url, cfg) { return __enqueueHttp(Object.assign({}, cfg || {}, { url: url, method: 'DELETE' })); };
  __axios.post = function (url, data, cfg) { return __enqueueHttp(Object.assign({}, cfg || {}, { url: url, method: 'POST', data: data })); };
  __axios.put = function (url, data, cfg) { return __enqueueHttp(Object.assign({}, cfg || {}, { url: url, method: 'PUT', data: data })); };
  __axios.create = function (defaults) {
    var d = defaults || {};
    var inst = function (cfg) {
      var merged = Object.assign({}, d, typeof cfg === 'string' ? { url: cfg } : (cfg || {}));
      merged.headers = Object.assign({}, d.headers || {}, (cfg && cfg.headers) || {});
      return __enqueueHttp(merged);
    };
    inst.get = function (u, c) { return inst(Object.assign({}, c || {}, { url: u, method: 'GET' })); };
    inst.post = function (u, data, c) { return inst(Object.assign({}, c || {}, { url: u, method: 'POST', data: data })); };
    inst.request = inst;
    inst.defaults = d;
    return inst;
  };
  __axios.default = __axios;

  function __domCall(html, sel, array) {
    if (typeof sendMessage !== 'function') return array ? [] : '';
    try {
      var res = sendMessage('__native_parseDom', JSON.stringify({
        html: __toStr(html),
        selector: __toStr(sel),
        array: !!array,
        baseUrl: ''
      }));
      return res == null ? (array ? [] : '') : res;
    } catch (_) {
      return array ? [] : '';
    }
  }

  function __wrapCheerio(nodes, rootHtml) {
    var arr = Array.isArray(nodes) ? nodes.map(__toStr) : [];
    var api = {
      length: arr.length,
      toArray: function () { return arr.slice(); },
      get: function (i) { return i === undefined ? arr.slice() : arr[i]; },
      first: function () { return __wrapCheerio(arr.length ? [arr[0]] : [], rootHtml); },
      last: function () { return __wrapCheerio(arr.length ? [arr[arr.length - 1]] : [], rootHtml); },
      eq: function (i) { return __wrapCheerio(arr[i] !== undefined ? [arr[i]] : [], rootHtml); },
      find: function (sub) {
        var found = [];
        for (var i = 0; i < arr.length; i++) {
          var subNodes = __domCall(arr[i], sub, true);
          if (Array.isArray(subNodes)) {
            for (var j = 0; j < subNodes.length; j++) found.push(subNodes[j]);
          }
        }
        return __wrapCheerio(found, rootHtml);
      },
      text: function () {
        if (!arr.length) return '';
        return arr.map(function (h) { return __toStr(__domCall(h, 'Text', false)); }).join('').trim();
      },
      html: function () { return arr.length ? arr[0] : ''; },
      attr: function (name) {
        if (!arr.length || !name) return undefined;
        var v = __domCall(arr[0], '*&&' + name, false);
        return v ? __toStr(v) : undefined;
      },
      each: function (fn) {
        for (var i = 0; i < arr.length; i++) {
          if (fn.call(__wrapCheerio([arr[i]], rootHtml), i, arr[i]) === false) break;
        }
        return api;
      },
      map: function (fn) {
        var out = [];
        for (var i = 0; i < arr.length; i++) out.push(fn.call(__wrapCheerio([arr[i]], rootHtml), i, arr[i]));
        return { get: function () { return out; }, toArray: function () { return out; } };
      }
    };
    return api;
  }

  var __cheerio = {
    load: function (html) {
      var src = __toStr(html);
      var \$ = function (sel) {
        if (typeof sel === 'string') {
          var s = sel.trim();
          if (s.charAt(0) === '<') return __wrapCheerio([s], src);
          var nodes = __domCall(src, s, true);
          return __wrapCheerio(Array.isArray(nodes) ? nodes : [], src);
        }
        if (sel && typeof sel === 'object' && sel.html) return sel;
        return __wrapCheerio(sel ? [sel] : [], src);
      };
      \$.html = function () { return src; };
      \$.text = function () { return __toStr(__domCall(src, 'Text', false)); };
      return \$;
    }
  };

  function __dayjs(input) {
    var d = input === undefined ? new Date() : (input instanceof Date ? input : new Date(input));
    function pad(n) { return (n < 10 ? '0' : '') + n; }
    return {
      valueOf: function () { return d.getTime(); },
      unix: function () { return Math.floor(d.getTime() / 1000); },
      toDate: function () { return d; },
      format: function (fmt) {
        var f = fmt || 'YYYY-MM-DD HH:mm:ss';
        return f
          .replace(/YYYY/g, String(d.getFullYear()))
          .replace(/MM/g, pad(d.getMonth() + 1))
          .replace(/DD/g, pad(d.getDate()))
          .replace(/HH/g, pad(d.getHours()))
          .replace(/mm/g, pad(d.getMinutes()))
          .replace(/ss/g, pad(d.getSeconds()));
      }
    };
  }
  __dayjs.unix = function (sec) { return __dayjs(Number(sec || 0) * 1000); };

  var __he = { decode: __decodeEntities, encode: __encodeEntities, escape: __encodeEntities, unescape: __decodeEntities };

  global.require = function (name) {
    var key = __toStr(name).trim().toLowerCase();
    if (key === 'axios') return __axios;
    if (key === 'cheerio') return __cheerio;
    if (key === 'crypto-js' || key === 'cryptojs') return global.CryptoJS || {};
    if (key === 'he') return __he;
    if (key === 'dayjs') return __dayjs;
    throw new Error('Unsupported module in MusicFree sandbox: ' + name);
  };

  global.__mfDrainHttp = function () {
    var out = __pendingHttp.slice();
    __pendingHttp.length = 0;
    return JSON.stringify(out);
  };

  global.__mfDeliverHttp = function (id, payload) {
    var cb = __httpCallbacks[id];
    if (!cb) return;
    delete __httpCallbacks[id];
    if (payload && payload.error) {
      cb.reject(new Error(String(payload.error)));
    } else {
      cb.resolve({
        status: payload.status || 200,
        statusText: payload.statusText || 'OK',
        headers: payload.headers || {},
        data: payload.data
      });
    }
  };

  global.__mfReadState = function () { return JSON.stringify(__state); };

  var module = { exports: {} };
  var exports = module.exports;
  try {
    (function (module, exports, require) {
$rawCode
    })(module, exports, global.require);
    var plugin = module.exports && module.exports.default ? module.exports.default : module.exports;
    global.__mfPlugin = plugin;

    var method = ${jsonEncode(method)};
    if (method === '__probe__') {
      var methods = [];
      var keys = ['search', 'getMediaSource', 'getLyric', 'getTopLists', 'getTopListDetail', 'getAlbumInfo', 'getMusicSheetInfo'];
      for (var i = 0; i < keys.length; i++) {
        if (plugin && typeof plugin[keys[i]] === 'function') methods.push(keys[i]);
      }
      __state = {
        done: true,
        result: {
          platform: plugin && plugin.platform ? String(plugin.platform) : '',
          version: plugin && plugin.version ? String(plugin.version) : '',
          author: plugin && plugin.author ? String(plugin.author) : '',
          srcUrl: plugin && plugin.srcUrl ? String(plugin.srcUrl) : '',
          supportedSearchType: plugin && Array.isArray(plugin.supportedSearchType) ? plugin.supportedSearchType : ['music'],
          methods: methods
        },
        error: null
      };
    } else {
      var args = JSON.parse(${jsonEncode(argsJson)} || '[]');
      if (!plugin || typeof plugin[method] !== 'function') {
        __state = { done: true, result: null, error: '插件未实现方法: ' + method };
      } else {
        Promise.resolve(plugin[method].apply(plugin, args))
          .then(function (res) { __state = { done: true, result: res === undefined ? null : res, error: null }; })
          .catch(function (err) { __state = { done: true, result: null, error: String((err && err.message) || err) }; });
      }
    }
  } catch (e) {
    __state = { done: true, result: null, error: String((e && e.message) || e) };
  }
})(typeof globalThis !== 'undefined' ? globalThis : this);
''';
  }

  static String jsonEncode(String value) =>
      convert.jsonEncode(value).replaceAll('\u2028', r'\u2028').replaceAll('\u2029', r'\u2029');
}
