import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'browser_debug_hook_scripts.dart';

typedef BrowserEvalJsFn = Future<String?> Function(String js);
typedef BrowserInjectHookFn = Future<void> Function(String js);

class _AttachedBrowserTab {
  final Object token;
  String url;
  String title;
  final BrowserEvalJsFn evalJs;
  final BrowserInjectHookFn injectHook;

  _AttachedBrowserTab({
    required this.token,
    required this.url,
    required this.title,
    required this.evalJs,
    required this.injectHook,
  });
}

/// 墨海浏览器受控调试桥（默认关闭零开销；敏感权限 `browser.debug` fail-closed；请求头与存储敏感键自动脱敏）
class BrowserDebugBridge extends ChangeNotifier {
  BrowserDebugBridge._();
  static final BrowserDebugBridge instance = BrowserDebugBridge._();

  static const int maxEntries = 300;
  static const int maxEvalBytes = 8 * 1024;
  static const int maxEvalResultBytes = 16 * 1024;
  static const int maxMessageChars = 4000;
  static const int maxRequestBodyChars = 2000;
  static const int dedupeWindowMs = 3000;

  static const Set<String> _redactedHeaderKeys = {
    'cookie',
    'set-cookie',
    'authorization',
    'proxy-authorization',
    'x-auth-token',
    'x-api-key',
  };

  static final RegExp _sensitiveStorageKeyRe = RegExp(
    r'(token|auth|cookie|session|secret|api[-_]?key|passwd|password|jwt|bearer)',
    caseSensitive: false,
  );

  _AttachedBrowserTab? _activeTab;
  bool _captureEnabled = false;
  bool _preserveLog = false;
  int _seq = 0;
  int _consoleSeq = 0;
  int _networkSeq = 0;
  final List<Map<String, dynamic>> _consoleLogs = [];
  final List<Map<String, dynamic>> _networkRequests = [];

  bool get isAttached => _activeTab != null;
  bool get captureEnabled => _captureEnabled;
  bool get preserveLog => _preserveLog;
  String get activeUrl => _activeTab?.url ?? '';
  String get activeTitle => _activeTab?.title ?? '';
  int get consoleCount => _consoleLogs.length;
  int get networkCount => _networkRequests.length;

  /// 对请求/响应头执行敏感字段脱敏（Cookie/Auth/API Key 一律替换为 `[REDACTED]`）
  static Map<String, String> sanitizeHeaders(Map<String, dynamic>? raw) {
    if (raw == null || raw.isEmpty) return const {};
    final out = <String, String>{};
    raw.forEach((k, v) {
      final key = k.trim();
      if (key.isEmpty) return;
      out[key] = _redactedHeaderKeys.contains(key.toLowerCase()) ? '[REDACTED]' : '$v';
    });
    return out;
  }

  /// 判断存储键名是否包含敏感词
  static bool isSensitiveKeyName(String key) => _sensitiveStorageKeyRe.hasMatch(key.trim());

  /// 对 `localStorage`/`sessionStorage` 快照中的敏感键执行脱敏
  static Map<String, dynamic> sanitizeStorageSnapshot(Map<String, dynamic> raw) {
    List<Map<String, dynamic>> cleanList(dynamic list) {
      if (list is! List) return const [];
      return list.whereType<Map>().map((item) {
        final key = '${item['key'] ?? ''}';
        final sensitive = isSensitiveKeyName(key);
        return <String, dynamic>{
          'key': key,
          'size': int.tryParse('${item['size'] ?? 0}') ?? 0,
          'value': sensitive ? '[REDACTED]' : '${item['value'] ?? ''}',
          'redacted': sensitive,
        };
      }).toList();
    }

    return {
      ...raw,
      'localStorage': cleanList(raw['localStorage']),
      'sessionStorage': cleanList(raw['sessionStorage']),
    };
  }

  static String _clip(String raw, [int max = maxMessageChars]) =>
      raw.length <= max ? raw : '${raw.substring(0, max)}…(已截断)';

  static bool _isRichInitiator(String t) => t == 'fetch' || t == 'xhr' || t == 'xmlhttprequest';
  static bool _isLightInitiator(String t) => t == 'resource' || t == 'perf';

  /// 幂等轻量页面 Hook 脚本（委托给 `BrowserDebugHookScripts`）
  static String buildCaptureHookJs() => BrowserDebugHookScripts.buildCaptureHookJs();

  Object attachTab({
    required String url,
    String title = '',
    required BrowserEvalJsFn evalJs,
    required BrowserInjectHookFn injectHook,
  }) {
    final token = Object();
    _activeTab = _AttachedBrowserTab(
      token: token,
      url: url,
      title: title,
      evalJs: evalJs,
      injectHook: injectHook,
    );
    _seq++;
    notifyListeners();
    if (_captureEnabled) {
      injectHook(buildCaptureHookJs()).catchError((_) {});
    }
    return token;
  }

  void updateTabMeta(Object? token, {String? url, String? title}) {
    final cur = _activeTab;
    if (cur == null || !identical(cur.token, token)) return;
    var changed = false;
    if (url != null && url != cur.url) {
      cur.url = url;
      changed = true;
    }
    if (title != null && title != cur.title) {
      cur.title = title;
      changed = true;
    }
    if (changed) {
      _seq++;
      notifyListeners();
    }
  }

  /// 主框架导航变更时按 `preserveLog` 决定是否清空历史日志与网络记录
  void onMainFrameNavigation(Object? token, String nextUrl) {
    final cur = _activeTab;
    if (cur == null || !identical(cur.token, token)) return;
    final cleanNext = nextUrl.trim();
    if (cleanNext.isEmpty || cleanNext == 'about:blank' || cur.url == cleanNext) return;
    final prevUrl = cur.url.trim();
    if (prevUrl.isNotEmpty && prevUrl != 'about:blank' && !_preserveLog) {
      _consoleLogs.clear();
      _networkRequests.clear();
    }
    cur.url = cleanNext;
    _seq++;
    notifyListeners();
  }

  void detachTab(Object? token) {
    final cur = _activeTab;
    if (cur == null || !identical(cur.token, token)) return;
    _activeTab = null;
    _seq++;
    notifyListeners();
  }

  Future<void> setCaptureEnabled(bool enabled) async {
    _captureEnabled = enabled;
    _seq++;
    if (enabled && _activeTab != null) {
      try {
        await _activeTab!.injectHook(buildCaptureHookJs());
      } catch (_) {}
    }
    notifyListeners();
  }

  void setPreserveLog(bool enabled) {
    if (_preserveLog == enabled) return;
    _preserveLog = enabled;
    _seq++;
    notifyListeners();
  }

  void _pushBounded(List<Map<String, dynamic>> list, Map<String, dynamic> entry) {
    list.add(entry);
    if (list.length > maxEntries) {
      list.removeRange(0, list.length - maxEntries);
    }
    _seq++;
    notifyListeners();
  }

  void recordConsole({
    required String level,
    required String message,
    String source = '',
    int? lineNumber,
  }) {
    final cleanLevel = level.trim().toLowerCase();
    _pushBounded(_consoleLogs, {
      'id': ++_consoleSeq,
      'level': const {'log', 'info', 'warn', 'error', 'debug'}.contains(cleanLevel)
          ? cleanLevel
          : 'log',
      'message': _clip(message),
      'source': source,
      if (lineNumber != null) 'lineNumber': lineNumber,
      'timestampMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void recordNetwork({
    required String url,
    String method = 'GET',
    int? status,
    String initiatorType = 'resource',
    int? durationMs,
    Map<String, dynamic>? requestHeaders,
    Map<String, dynamic>? responseHeaders,
    int? responseBytes,
    String? requestBody,
    String? responsePreview,
    int? startTimeMs,
    String? error,
  }) {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final cleanInit = initiatorType.trim().isEmpty ? 'resource' : initiatorType.trim().toLowerCase();
    final cleanMethod = method.trim().isEmpty ? 'GET' : method.trim().toUpperCase();
    final cleanReqHdrs = sanitizeHeaders(requestHeaders);
    final cleanResHdrs = sanitizeHeaders(responseHeaders);
    final cleanReqBody = (requestBody != null && requestBody.isNotEmpty)
        ? _clip(requestBody, maxRequestBodyChars)
        : '';
    final cleanPreview = (responsePreview != null && responsePreview.isNotEmpty)
        ? _clip(responsePreview, maxMessageChars)
        : '';
    final cleanErr = (error != null && error.trim().isNotEmpty) ? _clip(error.trim(), 500) : '';

    // 短窗口（3s）去重合并：优先保留 fetch/xhr 详情，同时吸收 resource/perf 补齐字节与耗时
    final scanStart = _networkRequests.length > 40 ? _networkRequests.length - 40 : 0;
    for (var i = _networkRequests.length - 1; i >= scanStart; i--) {
      final ex = _networkRequests[i];
      if (ex['url'] != cleanUrl) continue;
      final exTs = (ex['timestampMs'] as int?) ?? 0;
      if ((nowMs - exTs).abs() > dedupeWindowMs) continue;
      final exInit = '${ex['initiatorType'] ?? ''}'.toLowerCase();
      if (_isLightInitiator(cleanInit) && _isRichInitiator(exInit)) {
        if (((ex['responseBytes'] as int?) ?? 0) == 0 && (responseBytes ?? 0) > 0) {
          ex['responseBytes'] = responseBytes;
        }
        if (((ex['durationMs'] as int?) ?? 0) == 0 && (durationMs ?? 0) > 0) {
          ex['durationMs'] = durationMs;
        }
        _seq++;
        notifyListeners();
        return;
      }
      if (_isRichInitiator(cleanInit) && _isLightInitiator(exInit)) {
        ex['method'] = cleanMethod;
        ex['status'] = status ?? ex['status'] ?? 0;
        ex['initiatorType'] = cleanInit;
        ex['durationMs'] = (durationMs ?? 0) > 0 ? durationMs : ex['durationMs'];
        ex['requestHeaders'] = cleanReqHdrs;
        ex['responseHeaders'] = cleanResHdrs;
        if ((responseBytes ?? 0) > 0) ex['responseBytes'] = responseBytes;
        if (cleanReqBody.isNotEmpty) ex['requestBody'] = cleanReqBody;
        if (cleanPreview.isNotEmpty) ex['responsePreview'] = cleanPreview;
        if (startTimeMs != null) ex['startTimeMs'] = startTimeMs;
        if (cleanErr.isNotEmpty) ex['error'] = cleanErr;
        _seq++;
        notifyListeners();
        return;
      }
    }

    _pushBounded(_networkRequests, {
      'id': ++_networkSeq,
      'url': cleanUrl,
      'method': cleanMethod,
      'status': status ?? 0,
      'initiatorType': cleanInit,
      'startTimeMs': startTimeMs ?? nowMs,
      'durationMs': durationMs ?? 0,
      'requestHeaders': cleanReqHdrs,
      'responseHeaders': cleanResHdrs,
      'responseBytes': responseBytes ?? 0,
      if (cleanReqBody.isNotEmpty) 'requestBody': cleanReqBody,
      if (cleanPreview.isNotEmpty) 'responsePreview': cleanPreview,
      if (cleanErr.isNotEmpty) 'error': cleanErr,
      'timestampMs': nowMs,
    });
  }

  void clear({String scope = 'all'}) {
    final s = scope.trim().toLowerCase();
    if (s == 'console' || s == 'all') _consoleLogs.clear();
    if (s == 'network' || s == 'all') _networkRequests.clear();
    _seq++;
    notifyListeners();
  }

  Map<String, dynamic> buildStateSnapshot() => {
        'attached': _activeTab != null,
        'captureEnabled': _captureEnabled,
        'preserveLog': _preserveLog,
        'url': _activeTab?.url ?? '',
        'title': _activeTab?.title ?? '',
        'consoleCount': _consoleLogs.length,
        'networkCount': _networkRequests.length,
        'seq': _seq,
      };

  List<Map<String, dynamic>> getConsoleLogs({int sinceId = 0, int limit = 200}) {
    final safeLimit = limit.clamp(1, maxEntries);
    final filtered = sinceId > 0
        ? _consoleLogs.where((e) => (e['id'] as int) > sinceId).toList()
        : List<Map<String, dynamic>>.from(_consoleLogs);
    return filtered.length <= safeLimit ? filtered : filtered.sublist(filtered.length - safeLimit);
  }

  List<Map<String, dynamic>> getNetworkRequests({int sinceId = 0, int limit = 200}) {
    final safeLimit = limit.clamp(1, maxEntries);
    final filtered = sinceId > 0
        ? _networkRequests.where((e) => (e['id'] as int) > sinceId).toList()
        : List<Map<String, dynamic>>.from(_networkRequests);
    return filtered.length <= safeLimit ? filtered : filtered.sublist(filtered.length - safeLimit);
  }

  Future<Map<String, dynamic>> _runJsonProbe(
    String js, {
    Map<String, dynamic> Function(Map<String, dynamic> data)? transform,
  }) async {
    final tab = _activeTab;
    if (tab == null) return {'ok': false, 'message': '当前没有已挂载的墨海浏览器网页标签'};
    try {
      final raw = await tab.evalJs(js);
      if (raw == null || raw.trim().isEmpty) return {'ok': false, 'message': '页面未返回诊断结果'};
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        if (decoded['ok'] == true && decoded['data'] is Map) {
          final data = Map<String, dynamic>.from(decoded['data'] as Map);
          return {'ok': true, 'data': transform != null ? transform(data) : data};
        }
        return {'ok': false, 'message': '${decoded['message'] ?? '诊断失败'}'};
      }
      return {'ok': false, 'message': '诊断返回格式异常'};
    } catch (e) {
      return {'ok': false, 'message': '$e'};
    }
  }

  /// 获取当前网页 DOM 摘要、Meta、媒体链接与 CSS 选择器匹配结果
  Future<Map<String, dynamic>> inspectDom({String selector = '', int limit = 25}) =>
      _runJsonProbe(BrowserDebugHookScripts.buildInspectDomJs(selector: selector, limit: limit));

  /// 获取当前网页环境、Navigation Timing 与脱敏后的 Storage 快照
  Future<Map<String, dynamic>> inspectStorage() => _runJsonProbe(
        BrowserDebugHookScripts.buildInspectStorageJs(),
        transform: sanitizeStorageSnapshot,
      );

  Future<Map<String, dynamic>> evalInActiveTab(String expression) async {
    final code = expression.trim();
    if (code.isEmpty) return {'ok': false, 'message': '调试脚本不能为空'};
    if (utf8.encode(code).length > maxEvalBytes) return {'ok': false, 'message': '调试脚本超过 8KB 安全上限'};
    final tab = _activeTab;
    if (tab == null) return {'ok': false, 'message': '当前没有已挂载的墨海浏览器网页标签'};
    recordConsole(level: 'debug', message: '> $code', source: 'eval');
    final exprLiteral = jsonEncode(code);
    final wrapped = '''
(function(){
  try {
    var __r = eval($exprLiteral);
    var __s = '';
    if (__r === undefined) __s = 'undefined';
    else if (typeof __r === 'string') __s = __r;
    else { try { __s = JSON.stringify(__r, null, 2); } catch (_) { __s = String(__r); } }
    return JSON.stringify({ ok: true, value: __s });
  } catch (e) {
    return JSON.stringify({ ok: false, error: (e && e.stack) ? String(e.stack) : String(e) });
  }
})();
''';
    try {
      final raw = await tab.evalJs(wrapped);
      if (raw == null || raw.trim().isEmpty) return {'ok': true, 'data': {'value': 'undefined'}};
      final clipped = utf8.encode(raw).length > maxEvalResultBytes
          ? '${raw.substring(0, 4000)}…(输出过长已截断)'
          : raw;
      try {
        final decoded = jsonDecode(clipped);
        if (decoded is Map) {
          final ok = decoded['ok'] == true;
          final msg = ok ? '${decoded['value'] ?? ''}' : '${decoded['error'] ?? '执行失败'}';
          recordConsole(level: ok ? 'info' : 'error', message: '< $msg', source: 'eval');
          return ok ? {'ok': true, 'data': {'value': msg}} : {'ok': false, 'message': msg};
        }
      } catch (_) {}
      recordConsole(level: 'info', message: '< $clipped', source: 'eval');
      return {'ok': true, 'data': {'value': clipped}};
    } catch (e) {
      final msg = '$e';
      recordConsole(level: 'error', message: '< $msg', source: 'eval');
      return {'ok': false, 'message': msg};
    }
  }

  /// 供 `WebBundleBridgeDispatcher` 统一调用（严格校验 `browser.debug` 敏感权限）
  Future<Map<String, dynamic>> dispatchBridgeAction(
    String action,
    Map<String, dynamic> payload, {
    required List<String> grantedPermissions,
  }) async {
    if (!grantedPermissions.contains('browser.debug')) {
      return {'ok': false, 'message': '未授权 browser.debug'};
    }
    switch (action) {
      case 'getState':
        return {'ok': true, 'data': buildStateSnapshot()};
      case 'setCapture':
        await setCaptureEnabled(payload['enabled'] == true);
        return {'ok': true, 'data': buildStateSnapshot()};
      case 'setPreserveLog':
        setPreserveLog(payload['enabled'] == true);
        return {'ok': true, 'data': buildStateSnapshot()};
      case 'getConsole':
        final sinceId = int.tryParse('${payload['sinceId'] ?? 0}') ?? 0;
        final limit = int.tryParse('${payload['limit'] ?? 200}') ?? 200;
        return {'ok': true, 'data': getConsoleLogs(sinceId: sinceId, limit: limit)};
      case 'getNetwork':
        final sinceId = int.tryParse('${payload['sinceId'] ?? 0}') ?? 0;
        final limit = int.tryParse('${payload['limit'] ?? 200}') ?? 200;
        return {'ok': true, 'data': getNetworkRequests(sinceId: sinceId, limit: limit)};
      case 'eval':
        return evalInActiveTab('${payload['code'] ?? payload['expression'] ?? ''}');
      case 'inspectDom':
        return inspectDom(
          selector: '${payload['selector'] ?? ''}',
          limit: int.tryParse('${payload['limit'] ?? 25}') ?? 25,
        );
      case 'inspectStorage':
        return inspectStorage();
      case 'clear':
        clear(scope: '${payload['scope'] ?? 'all'}');
        return {'ok': true, 'data': buildStateSnapshot()};
      default:
        return {'ok': false, 'message': '未知浏览器调试方法: $action'};
    }
  }

  @visibleForTesting
  void resetForTest() {
    _activeTab = null;
    _captureEnabled = false;
    _preserveLog = false;
    _seq = 0;
    _consoleSeq = 0;
    _networkSeq = 0;
    _consoleLogs.clear();
    _networkRequests.clear();
  }
}
