/// 纯中立经典 `drpy2` 声明式 `var rule = {...}` 本地适配器 JS 脚本
///
/// 零内置第三方站点 URL 或规则，直接复用宿主 `reqAsync`、`joinUrl`、`pdfa`、`pdfh`、`pd`、`xpath`。
class DrpyDeclarativeRuntimeScript {
  DrpyDeclarativeRuntimeScript._();

  static const String script = r'''
(function (global) {
  function _isPlainObj(v) {
    return v && typeof v === 'object' && !Array.isArray(v);
  }

  function _looksDeclarativeRule(obj) {
    if (!_isPlainObj(obj)) return false;
    var hints = ['host', 'homeUrl', 'url', 'searchUrl', 'class_name', 'class_parse', '推荐', '一级', '二级', '搜索'];
    var count = 0;
    for (var i = 0; i < hints.length; i++) {
      if (obj[hints[i]] !== undefined && obj[hints[i]] !== null && obj[hints[i]] !== '') count++;
    }
    return count >= 2;
  }

  function _absUrl(base, href) {
    var h = String(href || '').trim();
    if (!h) return '';
    if (/^https?:\/\//i.test(h)) return h;
    return global.joinUrl(String(base || ''), h);
  }

  function _replacePageToken(tpl, pg) {
    var s = String(tpl || '');
    var p = parseInt(pg || 1, 10) || 1;
    var m = s.match(/\[firstPage=([^\]]+)\]/);
    if (m) {
      if (p === 1) return m[1];
      s = s.replace(m[0], '');
    }
    return s.replace(/fypage/g, String(p));
  }

  function _parseClassPairs(rule) {
    var out = [];
    var names = String(rule.class_name || '').trim();
    var urls = String(rule.class_url || '').trim();
    if (!names || !urls) return out;
    var na = names.split('&');
    var ua = urls.split('&');
    var len = Math.min(na.length, ua.length);
    for (var i = 0; i < len; i++) {
      var n = na[i].trim();
      var u = ua[i].trim();
      if (n && u) out.push({ type_id: u, type_name: n });
    }
    return out;
  }

  function _pickText(html, sel, baseUrl, isUrl) {
    var s = String(sel || '').trim();
    if (!s) return '';
    if (/^xpath:/i.test(s)) {
      var xp = s.replace(/^xpath:/i, '').trim();
      var v = global.xpath(html, xp);
      return isUrl ? _absUrl(baseUrl, v) : String(v || '').trim();
    }
    if (isUrl) return String(global.pd(html, s, String(baseUrl || '')) || '').trim();
    return String(global.pdfh(html, s) || '').trim();
  }

  function _parseItems(html, expr, baseUrl) {
    var raw = String(expr || '').trim();
    if (!raw || raw === '*') return [];
    var parts = raw.split(';');
    var listSel = (parts[0] || '').trim();
    var titleSel = (parts[1] || '').trim();
    var picSel = (parts[2] || '').trim();
    var descSel = (parts[3] || '').trim();
    var linkSel = (parts[4] || '').trim();
    if (!listSel) return [];
    var nodes = /^xpath:/i.test(listSel)
      ? global.xpathArray(html, listSel.replace(/^xpath:/i, '').trim())
      : global.pdfa(html, listSel);
    if (!Array.isArray(nodes)) return [];
    var list = [];
    for (var i = 0; i < nodes.length; i++) {
      var node = String(nodes[i] || '');
      var vodName = titleSel ? _pickText(node, titleSel, baseUrl, false) : '';
      var vodId = linkSel ? _pickText(node, linkSel, baseUrl, true) : '';
      if (!vodName && !vodId) continue;
      list.push({
        vod_id: vodId,
        vod_name: vodName,
        vod_pic: picSel ? _pickText(node, picSel, baseUrl, true) : '',
        vod_remarks: descSel ? _pickText(node, descSel, baseUrl, false) : ''
      });
    }
    return list;
  }

  function _fetch(url, rule, extraHeaders) {
    var headers = {};
    if (_isPlainObj(rule.headers)) {
      for (var k in rule.headers) headers[k] = String(rule.headers[k]);
    }
    if (_isPlainObj(extraHeaders)) {
      for (var ek in extraHeaders) headers[ek] = String(extraHeaders[ek]);
    }
    return global.reqAsync(url, { headers: headers }).then(function (r) {
      return typeof r.content === 'string' ? r.content : JSON.stringify(r.content || '');
    });
  }

  function _parseDetail(html, rule, id) {
    var cfg = rule['二级'];
    var host = String(rule.host || '');
    if (!cfg || cfg === '*') {
      return {
        list: [{
          vod_id: String(id),
          vod_name: '',
          vod_play_from: '默认线路',
          vod_play_url: '正片$' + String(id)
        }]
      };
    }
    var titleSel = String(cfg.title || '');
    var imgSel = String(cfg.img || '');
    var descSel = String(cfg.desc || '');
    var contentSel = String(cfg.content || '');
    var titleParts = titleSel ? titleSel.split(';') : [];
    var vodName = titleParts.length ? _pickText(html, titleParts[0], host, false) : '';
    var typeName = titleParts.length > 1 ? _pickText(html, titleParts[1], host, false) : '';
    var vodPic = imgSel ? _pickText(html, imgSel, host, true) : '';
    var vodRemarks = descSel ? _pickText(html, descSel.split(';')[0], host, false) : '';
    var vodContent = contentSel ? _pickText(html, contentSel, host, false) : '';

    var tabs = [];
    if (cfg.tabs) {
      var tabNodes = global.pdfa(html, String(cfg.tabs).trim());
      if (Array.isArray(tabNodes)) {
        for (var ti = 0; ti < tabNodes.length; ti++) {
          var tName = _pickText(String(tabNodes[ti]), 'Text', host, false);
          tabs.push(tName || ('线路' + (ti + 1)));
        }
      }
    }

    var playUrls = [];
    if (cfg.lists) {
      var listExpr = String(cfg.lists).trim();
      var groups = [];
      if ((listExpr.indexOf('#idv') !== -1 || listExpr.indexOf('#id') !== -1) && tabs.length) {
        for (var gi = 0; gi < tabs.length; gi++) {
          var expanded = listExpr.replace(/#idv/g, String(gi + 1)).replace(/#id/g, String(gi));
          groups.push(global.pdfa(html, expanded));
        }
      } else {
        groups = [global.pdfa(html, listExpr)];
      }
      for (var g = 0; g < groups.length; g++) {
        var epNodes = Array.isArray(groups[g]) ? groups[g] : [];
        var eps = [];
        for (var ei = 0; ei < epNodes.length; ei++) {
          var eHtml = String(epNodes[ei]);
          var eName = _pickText(eHtml, 'a&&Text', host, false) || ('第' + (ei + 1) + '集');
          var eUrl = _pickText(eHtml, 'a&&href', id || host, true);
          if (eUrl) eps.push(eName + '$' + eUrl);
        }
        playUrls.push(eps.join('#'));
      }
    }
    if (!tabs.length && playUrls.length) {
      for (var p = 0; p < playUrls.length; p++) tabs.push('线路' + (p + 1));
    }
    return {
      list: [{
        vod_id: String(id),
        vod_name: vodName,
        type_name: typeName,
        vod_pic: vodPic,
        vod_remarks: vodRemarks,
        vod_content: vodContent,
        vod_play_from: tabs.join('$$$'),
        vod_play_url: playUrls.join('$$$')
      }]
    };
  }

  function _runLazy(rule, flag, id) {
    var lazy = rule.lazy;
    var input = String(id || '');
    if (typeof lazy === 'function') {
      return Promise.resolve(lazy(input, flag)).then(function (res) {
        if (typeof res === 'string') return { parse: 0, url: res, header: rule.headers || {} };
        return res || { parse: 0, url: input, header: rule.headers || {} };
      });
    }
    if (typeof lazy === 'string' && /^js:/i.test(lazy.trim())) {
      var code = lazy.trim().replace(/^js:/i, '');
      var fn = new Function('input', 'MY_URL', 'MY_FLAG', 'rule', 'reqAsync', 'request', 'pdfh', 'pdfa', 'pd', 'xpath', 'joinUrl',
        code + '\nreturn typeof input !== "undefined" ? input : MY_URL;'
      );
      return Promise.resolve(fn(input, input, flag, rule, global.reqAsync, global.request, global.pdfh, global.pdfa, global.pd, global.xpath, global.joinUrl))
        .then(function (res) {
          if (res && typeof res === 'object') return res;
          return { parse: 0, url: String(res || input), header: rule.headers || {} };
        });
    }
    return Promise.resolve({ parse: rule.play_parse ? 1 : 0, url: input, header: rule.headers || {} });
  }

  global.__drpyLooksDeclarativeRule = _looksDeclarativeRule;
  global.__drpyBuildDeclarativeEntry = function (rule) {
    var host = String(rule.host || '');
    var homeUrl = rule.homeUrl ? _absUrl(host, rule.homeUrl) : host;
    return {
      init: function () { return true; },
      home: function () {
        var classes = _parseClassPairs(rule);
        var needFetch = (classes.length === 0 && rule.class_parse) || (rule['推荐'] && rule['推荐'] !== '*');
        if (!needFetch || !homeUrl) {
          return Promise.resolve({ class: classes, list: [] });
        }
        return _fetch(homeUrl, rule).then(function (html) {
          if (classes.length === 0 && rule.class_parse) {
            var cp = String(rule.class_parse).split(';');
            var cNodes = cp[0] ? global.pdfa(html, cp[0].trim()) : [];
            if (Array.isArray(cNodes)) {
              for (var i = 0; i < cNodes.length; i++) {
                var cHtml = String(cNodes[i]);
                var cName = _pickText(cHtml, (cp[1] || 'a&&Text').trim(), host, false);
                var cUrl = _pickText(cHtml, (cp[2] || 'a&&href').trim(), host, false);
                if (cName && cUrl) classes.push({ type_id: cUrl, type_name: cName });
              }
            }
          }
          var recExpr = rule['推荐'] === '*' ? rule['一级'] : rule['推荐'];
          var list = recExpr ? _parseItems(html, recExpr, host) : [];
          return { class: classes, list: list };
        });
      },
      homeVod: function () {
        var recExpr = rule['推荐'] === '*' ? rule['一级'] : rule['推荐'];
        if (!recExpr || !homeUrl) return Promise.resolve({ list: [] });
        return _fetch(homeUrl, rule).then(function (html) {
          return { list: _parseItems(html, recExpr, host) };
        });
      },
      category: function (tid, pg) {
        var tpl = _replacePageToken(rule.url || '', pg).replace(/fyclass/g, String(tid || ''));
        var target = _absUrl(host, tpl);
        if (!target) return Promise.resolve({ page: Number(pg || 1), list: [] });
        return _fetch(target, rule).then(function (html) {
          return { page: Number(pg || 1), list: _parseItems(html, rule['一级'], host) };
        });
      },
      detail: function (id) {
        var url = _absUrl(host, id);
        if (!rule['二级'] || rule['二级'] === '*' || !url) {
          return Promise.resolve(_parseDetail('', rule, id));
        }
        return _fetch(url, rule).then(function (html) {
          return _parseDetail(html, rule, url);
        });
      },
      search: function (wd, quick, pg) {
        var tpl = _replacePageToken(rule.searchUrl || '', pg).replace(/\*\*/g, encodeURIComponent(String(wd || '')));
        var target = _absUrl(host, tpl);
        var expr = rule['搜索'] === '*' ? rule['一级'] : (rule['搜索'] || rule['一级']);
        if (!target || !expr) return Promise.resolve({ page: Number(pg || 1), list: [] });
        return _fetch(target, rule).then(function (html) {
          return { page: Number(pg || 1), list: _parseItems(html, expr, host) };
        });
      },
      play: function (flag, id) {
        return _runLazy(rule, flag, id);
      }
    };
  };
})(typeof globalThis !== 'undefined' ? globalThis : this);
''';
}
