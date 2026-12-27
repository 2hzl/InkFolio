import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_js/flutter_js.dart';
import 'package:path/path.dart' as p;
import 'js_engine/js_engine_runtime_factory.dart';
import 'sandbox/hiker_dom_bridge.dart';
import '../toolkits/toolkit_models.dart';
import 'musicfree_shim_prelude.dart';

/// 隔离 JS 沙箱 MusicFree CommonJS 插件执行器（零内置插件或第三方域名）
///
/// 采用同步 QuickJS / JSC 泵站队列模型，通过受控 `Dio` 通道执行 `axios` 请求，
/// 复用 `HikerDomBridge` 提供 `cheerio` DOM 查询，并提供 128 条 / 15 分钟 TTL LRU 直链缓存。
class MusicFreePluginRunner {
  MusicFreePluginRunner._();

  static const Duration defaultTimeout = Duration(seconds: 8);
  static const Duration urlCacheTtl = Duration(minutes: 15);
  static const int _maxCacheEntries = 128;

  static final Map<String, ({Map<String, dynamic> data, int expiresAtMs})> _mediaCache = {};
  static final HikerDomBridge _domBridge = HikerDomBridge();
  static String? _cachedCryptoJs;
  static String? lastDiagnostic;

  static int get cacheLength => _mediaCache.length;

  static void clearCache() => _mediaCache.clear();

  /// 按源 ID 精确清除内存缓存（删源/停用时级联调用）
  static int invalidateBySourceId(String sourceId) {
    final prefix = '${sourceId.trim()}|';
    if (prefix == '|') return 0;
    final keys = _mediaCache.keys.where((k) => k.startsWith(prefix)).toList();
    for (final k in keys) {
      _mediaCache.remove(k);
    }
    return keys.length;
  }

  /// 探测插件导出能力与元信息
  static Future<Map<String, dynamic>> probePlugin(
    ToolkitResourceEntry entry,
    Dio dio, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final res = await _invokeMethod(entry, '__probe__', const [], dio, timeout: timeout);
    if (res is Map) {
      return {'ok': true, ...Map<String, dynamic>.from(res)};
    }
    return {
      'ok': false,
      'error': lastDiagnostic ?? '未能读取 MusicFree 插件信息',
      'methods': const <String>[],
    };
  }

  /// 搜索音乐/专辑/歌单
  static Future<Map<String, dynamic>> search(
    ToolkitResourceEntry entry,
    String query,
    Dio dio, {
    int page = 1,
    String type = 'music',
    Duration timeout = defaultTimeout,
  }) async {
    final res = await _invokeMethod(entry, 'search', [query, page, type], dio, timeout: timeout);
    if (res is Map) {
      final data = res['data'] is List ? res['data'] as List : const [];
      return {'isEnd': res['isEnd'] == true, 'data': data};
    }
    return {'isEnd': true, 'data': const []};
  }

  /// 解析音频直链（带 128 条 / 15 分钟 TTL LRU 缓存）
  static Future<Map<String, dynamic>?> getMediaSource(
    ToolkitResourceEntry entry,
    Map<String, dynamic> musicItem,
    String quality,
    Dio dio, {
    Duration timeout = defaultTimeout,
  }) async {
    final normQ = quality.trim().isEmpty ? 'standard' : quality.trim().toLowerCase();
    final itemId = '${musicItem['id'] ?? musicItem['songmid'] ?? ''}'.trim();
    final cacheKey = '${entry.id}|$itemId|$normQ';
    final now = DateTime.now().millisecondsSinceEpoch;
    final cached = itemId.isNotEmpty ? _mediaCache.remove(cacheKey) : null;
    if (cached != null && cached.expiresAtMs > now) {
      _mediaCache[cacheKey] = cached; // 刷新 LRU 位置
      return Map<String, dynamic>.from(cached.data);
    }

    final res = await _invokeMethod(entry, 'getMediaSource', [musicItem, normQ], dio, timeout: timeout);
    if (res is! Map) return null;
    final url = '${res['url'] ?? ''}'.trim();
    if (url.isEmpty) return null;
    final out = <String, dynamic>{
      'url': url,
      'quality': normQ,
      if (res['headers'] is Map) 'headers': Map<String, dynamic>.from(res['headers'] as Map),
      if (res['userAgent'] != null) 'userAgent': '${res['userAgent']}',
      'sourceId': entry.id,
      'sourceTitle': entry.title,
    };
    if (itemId.isNotEmpty) {
      while (_mediaCache.length >= _maxCacheEntries) {
        _mediaCache.remove(_mediaCache.keys.first);
      }
      _mediaCache[cacheKey] = (data: out, expiresAtMs: now + urlCacheTtl.inMilliseconds);
    }
    return out;
  }

  /// 获取歌词
  static Future<Map<String, dynamic>?> getLyric(
    ToolkitResourceEntry entry,
    Map<String, dynamic> musicItem,
    Dio dio, {
    Duration timeout = defaultTimeout,
  }) async {
    final res = await _invokeMethod(entry, 'getLyric', [musicItem], dio, timeout: timeout);
    if (res is Map) return Map<String, dynamic>.from(res);
    return null;
  }

  /// 获取榜单分组
  static Future<List<dynamic>> getTopLists(
    ToolkitResourceEntry entry,
    Dio dio, {
    Duration timeout = defaultTimeout,
  }) async {
    final res = await _invokeMethod(entry, 'getTopLists', const [], dio, timeout: timeout);
    return res is List ? res : const [];
  }

  /// 获取榜单详情歌曲列表
  static Future<Map<String, dynamic>> getTopListDetail(
    ToolkitResourceEntry entry,
    Map<String, dynamic> topListItem,
    Dio dio, {
    int page = 1,
    Duration timeout = defaultTimeout,
  }) async {
    final res = await _invokeMethod(entry, 'getTopListDetail', [topListItem, page], dio, timeout: timeout);
    return res is Map ? Map<String, dynamic>.from(res) : const {'musicList': []};
  }

  /// 获取专辑详情
  static Future<Map<String, dynamic>> getAlbumInfo(
    ToolkitResourceEntry entry,
    Map<String, dynamic> albumItem,
    Dio dio, {
    int page = 1,
    Duration timeout = defaultTimeout,
  }) async {
    final res = await _invokeMethod(entry, 'getAlbumInfo', [albumItem, page], dio, timeout: timeout);
    return res is Map ? Map<String, dynamic>.from(res) : const {'musicList': []};
  }

  /// 获取歌单详情
  static Future<Map<String, dynamic>> getMusicSheetInfo(
    ToolkitResourceEntry entry,
    Map<String, dynamic> sheetItem,
    Dio dio, {
    int page = 1,
    Duration timeout = defaultTimeout,
  }) async {
    final res = await _invokeMethod(entry, 'getMusicSheetInfo', [sheetItem, page], dio, timeout: timeout);
    return res is Map ? Map<String, dynamic>.from(res) : const {'musicList': []};
  }

  static Future<dynamic> _invokeMethod(
    ToolkitResourceEntry entry,
    String method,
    List<dynamic> args,
    Dio dio, {
    required Duration timeout,
  }) async {
    final code = await _loadScriptCode(entry, dio);
    if (code.trim().isEmpty) {
      lastDiagnostic = '${entry.title}: 缺少 MusicFree 插件源码';
      return null;
    }

    final rt = (Platform.isWindows || Platform.isLinux)
        ? (QuickJsRuntime2(stackSize: 2 * 1024 * 1024)..enableHandlePromises())
        : JsEngineRuntimeFactory.createSafeJsRuntime();
    try {
      _domBridge.registerChannels(rt);
      final cryptoJs = await _loadCryptoJs();
      if (cryptoJs.isNotEmpty) rt.evaluate(cryptoJs);

      final bootRes = rt.evaluate(MusicFreeShimPrelude.build(
        rawCode: code,
        method: method,
        argsJson: jsonEncode(args),
      ));
      if (bootRes.isError) {
        lastDiagnostic = '${entry.title}($method): JS 语法或初始化错误 ${bootRes.stringResult}';
        debugPrint('[MusicFreePluginRunner] $lastDiagnostic');
        return null;
      }

      final deadline = DateTime.now().add(timeout);
      for (var hop = 0; hop < 8; hop++) {
        rt.executePendingJob();
        final reqsRaw = rt.evaluate('globalThis.__mfDrainHttp()').stringResult;
        final pending = reqsRaw.startsWith('[')
            ? (jsonDecode(reqsRaw) as List).whereType<Map>().toList()
            : const <Map>[];
        if (pending.isNotEmpty) {
          final remaining = deadline.difference(DateTime.now());
          if (remaining.isNegative) break;
          final replies = await Future.wait(pending.map((r) => _performHttp(dio, r, remaining)));
          for (final item in replies) {
            rt.evaluate('globalThis.__mfDeliverHttp(${item.id}, ${jsonEncode(item.payload)})');
          }
          rt.executePendingJob();
          continue;
        }
        final stateRaw = rt.evaluate('globalThis.__mfReadState()').stringResult;
        if (stateRaw.startsWith('{')) {
          final state = jsonDecode(stateRaw) as Map<String, dynamic>;
          if (state['done'] == true) {
            if (state['error'] != null) {
              lastDiagnostic = '${entry.title}($method): ${state['error']}';
              debugPrint('[MusicFreePluginRunner] $lastDiagnostic');
              return null;
            }
            lastDiagnostic = null;
            return state['result'];
          }
        }
        if (DateTime.now().isAfter(deadline)) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      lastDiagnostic = '${entry.title}($method): 执行超时';
      return null;
    } catch (e) {
      lastDiagnostic = '${entry.title}($method): 沙箱异常 $e';
      debugPrint('[MusicFreePluginRunner] $lastDiagnostic');
      return null;
    } finally {
      try {
        rt.dispose();
      } catch (_) {}
    }
  }

  static Future<({int id, Map<String, dynamic> payload})> _performHttp(
    Dio dio,
    Map req,
    Duration timeout,
  ) async {
    final id = int.tryParse('${req['id'] ?? 0}') ?? 0;
    final url = '${req['url'] ?? ''}'.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return (id: id, payload: {'error': 'INVALID_URL', 'status': 0, 'data': null});
    }
    final method = '${req['method'] ?? 'GET'}'.toUpperCase();
    final headers = req['headers'] is Map
        ? Map<String, dynamic>.from(req['headers'] as Map)
        : <String, dynamic>{};
    dynamic body = req['data'];
    if (body is Map || body is List) {
      body = jsonEncode(body);
      if (!headers.keys.any((k) => k.toLowerCase() == 'content-type')) {
        headers['Content-Type'] = Headers.jsonContentType;
      }
    }
    try {
      final resp = await dio
          .request<String>(
            url,
            data: body,
            options: Options(
              method: method,
              headers: headers,
              responseType: ResponseType.plain,
              sendTimeout: timeout,
              receiveTimeout: timeout,
              validateStatus: (code) => code != null && code < 600,
            ),
          )
          .timeout(timeout);
      final rawText = resp.data ?? '';
      final respHeaders = <String, String>{};
      resp.headers.forEach((k, v) {
        if (v.isNotEmpty) respHeaders[k.toLowerCase()] = v.join(', ');
      });
      dynamic parsed = rawText;
      final responseType = '${req['responseType'] ?? 'json'}'.toLowerCase();
      final ct = respHeaders['content-type'] ?? '';
      if (responseType != 'text' && (ct.contains('json') || rawText.trimLeft().startsWith('{') || rawText.trimLeft().startsWith('['))) {
        try {
          parsed = jsonDecode(rawText);
        } catch (_) {}
      }
      return (
        id: id,
        payload: {
          'status': resp.statusCode ?? 0,
          'statusText': resp.statusMessage ?? '',
          'headers': respHeaders,
          'data': parsed,
        }
      );
    } catch (e) {
      return (id: id, payload: {'error': '$e', 'status': 0, 'data': null});
    }
  }

  static Future<String> _loadScriptCode(ToolkitResourceEntry entry, Dio dio) async {
    if (entry.scriptCode.trim().isNotEmpty) return entry.scriptCode;
    final url = entry.baseUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) return '';
    try {
      final resp = await dio
          .get<String>(url, options: Options(responseType: ResponseType.plain))
          .timeout(const Duration(seconds: 6));
      return resp.data?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<String> _loadCryptoJs() async {
    if (_cachedCryptoJs != null) return _cachedCryptoJs!;
    String text = '';
    try {
      text = await rootBundle.loadString('assets/shims/crypto-js.js');
    } catch (_) {
      final f = File(p.joinAll(const ['assets', 'shims', 'crypto-js.js']));
      if (await f.exists()) text = await f.readAsString();
    }
    _cachedCryptoJs = text;
    return text;
  }
}
