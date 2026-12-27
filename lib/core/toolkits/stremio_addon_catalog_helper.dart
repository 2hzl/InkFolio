import 'dart:convert';
import 'package:dio/dio.dart';
import 'toolkit_models.dart';

/// 纯中立 Stremio Addon 协议适配器（零内置插件或域名）
///
/// 覆盖 `/manifest.json`、`/catalog/`、`/search=`、`/meta/`、`/stream/`、`/subtitles/`，
/// 自动将 `behaviorHints.proxyHeaders.request` 映射为播放器 `headers`，
/// 并将 `infoHash` 转为标准 `magnet:` 链接。
class StremioAddonCatalogHelper {
  StremioAddonCatalogHelper._();

  static bool looksLikeStremioManifest(dynamic decoded) {
    if (decoded is! Map) return false;
    final id = decoded['id'];
    final name = decoded['name'];
    final resources = decoded['resources'];
    final types = decoded['types'];
    return id is String &&
        id.trim().isNotEmpty &&
        name is String &&
        name.trim().isNotEmpty &&
        resources is List &&
        types is List;
  }

  static String normalizeBaseUrl(String rawUrl) {
    var out = rawUrl.trim();
    if (out.toLowerCase().endsWith('/manifest.json')) {
      out = out.substring(0, out.length - '/manifest.json'.length);
    }
    while (out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  static List<Map<String, dynamic>> parseCatalogDescriptors(Map<String, dynamic> manifest) {
    final raw = manifest['catalogs'];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((c) {
      final type = '${c['type'] ?? 'movie'}'.trim();
      final id = '${c['id'] ?? 'top'}'.trim();
      final name = '${c['name'] ?? '$type · $id'}'.trim();
      final extras = c['extra'] is List
          ? (c['extra'] as List).whereType<Map>().map((e) => '${e['name'] ?? ''}'.trim()).toSet()
          : <String>{};
      return {
        'type': type,
        'id': id,
        'name': name,
        'value': '$type::$id',
        'supportsSearch': extras.contains('search'),
      };
    }).toList();
  }

  static Future<dynamic> handleStage(
    ToolkitResourceEntry entry, {
    required String stage,
    required Map<String, dynamic> step,
    required Dio dio,
    CancelToken? cancelToken,
  }) async {
    final base = normalizeBaseUrl(entry.baseUrl);
    if (base.isEmpty) return stage == 'categories' ? const [] : const <String, dynamic>{};

    final manifest = await _loadManifest(entry, base, dio, cancelToken: cancelToken);
    final catalogs = parseCatalogDescriptors(manifest);
    final defaultCat = catalogs.isNotEmpty
        ? catalogs.first
        : const {'type': 'movie', 'id': 'top', 'name': '热门', 'value': 'movie::top', 'supportsSearch': true};

    if (stage == 'categories') {
      return catalogs.isNotEmpty
          ? catalogs.map((c) => {'label': c['name'], 'value': c['value']}).toList()
          : const [
              {'label': '热门', 'value': 'movie::top'}
            ];
    }

    if (stage == 'list' || stage == 'browse') {
      final rawCat = '${step['category'] ?? defaultCat['value']}'.trim();
      final parts = rawCat.contains('::') ? rawCat.split('::') : ['${defaultCat['type']}', rawCat];
      final type = parts[0].isNotEmpty ? parts[0] : '${defaultCat['type']}';
      final catId = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : '${defaultCat['id']}';
      final page = int.tryParse('${step['page'] ?? 1}') ?? 1;
      final skip = (page - 1) * 20;
      final path = skip > 0 ? '/catalog/$type/$catId/skip=$skip.json' : '/catalog/$type/$catId.json';
      final data = await _getJson('$base$path', dio, cancelToken: cancelToken);
      return _normalizeMetas(data is Map ? data['metas'] : null, fallbackType: type);
    }

    if (stage == 'search') {
      final keyword = '${step['keyword'] ?? ''}'.trim();
      if (keyword.isEmpty) return const [];
      final searchCat = catalogs.where((c) => c['supportsSearch'] == true).firstOrNull ?? defaultCat;
      final type = '${searchCat['type']}';
      final catId = '${searchCat['id']}';
      final enc = Uri.encodeComponent(keyword);
      final data = await _getJson('$base/catalog/$type/$catId/search=$enc.json', dio, cancelToken: cancelToken);
      return _normalizeMetas(data is Map ? data['metas'] : null, fallbackType: type);
    }

    if (stage == 'detail') {
      final rawId = '${step['id'] ?? step['detailUrl'] ?? ''}'.trim();
      final parsed = _splitTypeAndId(rawId, fallbackType: '${step['type'] ?? defaultCat['type']}');
      final data = await _getJson(
        '$base/meta/${parsed.type}/${Uri.encodeComponent(parsed.id)}.json',
        dio,
        cancelToken: cancelToken,
      );
      final meta = data is Map && data['meta'] is Map ? Map<String, dynamic>.from(data['meta'] as Map) : const <String, dynamic>{};
      final videos = meta['videos'] is List ? (meta['videos'] as List).whereType<Map>().toList() : const <Map>[];
      final episodes = videos.isNotEmpty
          ? videos
              .map((v) => {
                    'name': '${v['title'] ?? v['name'] ?? '第${v['episode'] ?? ''}集'}'.trim(),
                    'id': '${parsed.type}::${v['id'] ?? parsed.id}',
                  })
              .toList()
          : [
              {'name': '正片', 'id': '${parsed.type}::${parsed.id}'}
            ];
      return {
        'id': '${parsed.type}::${parsed.id}',
        'title': '${meta['name'] ?? step['title'] ?? ''}',
        'cover': '${meta['poster'] ?? meta['background'] ?? step['cover'] ?? ''}',
        'description': '${meta['description'] ?? ''}',
        'year': '${meta['year'] ?? meta['releaseInfo'] ?? ''}',
        'playlists': [
          {'name': entry.title, 'episodes': episodes}
        ],
      };
    }

    if (stage == 'play') {
      final rawId = '${step['id'] ?? step['url'] ?? ''}'.trim();
      final parsed = _splitTypeAndId(rawId, fallbackType: '${step['type'] ?? defaultCat['type']}');
      final data = await _getJson(
        '$base/stream/${parsed.type}/${Uri.encodeComponent(parsed.id)}.json',
        dio,
        cancelToken: cancelToken,
      );
      final streams = data is Map && data['streams'] is List ? (data['streams'] as List).whereType<Map>().toList() : const <Map>[];
      if (streams.isEmpty) return {'error': '未返回可用播放流'};
      final first = Map<String, dynamic>.from(streams.first);
      final resolvedUrl = _streamToPlayableUrl(first);
      final headers = _extractProxyHeaders(first);
      final subtitles = await _fetchSubtitles(base, parsed.type, parsed.id, dio, cancelToken: cancelToken);
      final out = <String, dynamic>{
        'url': resolvedUrl,
        if (headers.isNotEmpty) 'headers': headers,
        if (subtitles.isNotEmpty) 'subtitles': subtitles,
        'streams': streams.map((s) {
          final sm = Map<String, dynamic>.from(s);
          return {
            'title': '${sm['title'] ?? sm['name'] ?? ''}'.trim(),
            'url': _streamToPlayableUrl(sm),
            if (_extractProxyHeaders(sm).isNotEmpty) 'headers': _extractProxyHeaders(sm),
          };
        }).toList(),
      };
      return out;
    }

    return const [];
  }

  static String _streamToPlayableUrl(Map<String, dynamic> stream) {
    final direct = '${stream['url'] ?? stream['externalUrl'] ?? ''}'.trim();
    if (direct.isNotEmpty) return direct;
    final infoHash = '${stream['infoHash'] ?? ''}'.trim();
    if (infoHash.isEmpty) return '';
    final buffer = StringBuffer('magnet:?xt=urn:btih:$infoHash');
    final sources = stream['sources'] is List ? stream['sources'] as List : const [];
    for (final s in sources) {
      final str = '$s'.trim();
      if (str.startsWith('tracker:')) {
        buffer.write('&tr=${Uri.encodeComponent(str.substring('tracker:'.length))}');
      }
    }
    return buffer.toString();
  }

  static Map<String, String> _extractProxyHeaders(Map<String, dynamic> stream) {
    final bh = stream['behaviorHints'];
    if (bh is! Map) return const {};
    final ph = bh['proxyHeaders'];
    if (ph is! Map) return const {};
    final req = ph['request'];
    if (req is! Map) return const {};
    return {
      for (final e in req.entries)
        if ('${e.key}'.trim().isNotEmpty && '${e.value}'.trim().isNotEmpty)
          '${e.key}'.trim(): '${e.value}'.trim(),
    };
  }

  static Future<List<Map<String, dynamic>>> _fetchSubtitles(
    String base,
    String type,
    String id,
    Dio dio, {
    CancelToken? cancelToken,
  }) async {
    try {
      final data = await _getJson(
        '$base/subtitles/$type/${Uri.encodeComponent(id)}.json',
        dio,
        cancelToken: cancelToken,
      );
      final raw = data is Map && data['subtitles'] is List ? data['subtitles'] as List : const [];
      return raw.whereType<Map>().map((s) {
        return {
          'url': '${s['url'] ?? ''}'.trim(),
          'lang': '${s['lang'] ?? ''}'.trim(),
          'id': '${s['id'] ?? ''}'.trim(),
        };
      }).where((s) => (s['url'] as String).isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  static List<Map<String, dynamic>> _normalizeMetas(dynamic raw, {required String fallbackType}) {
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((m) {
      final type = '${m['type'] ?? fallbackType}'.trim();
      final id = '${m['id'] ?? ''}'.trim();
      return {
        'id': '$type::$id',
        'type': type,
        'title': '${m['name'] ?? ''}'.trim(),
        'cover': '${m['poster'] ?? m['background'] ?? ''}'.trim(),
        'remarks': '${m['releaseInfo'] ?? m['year'] ?? ''}'.trim(),
        'description': '${m['description'] ?? ''}'.trim(),
      };
    }).toList();
  }

  static ({String type, String id}) _splitTypeAndId(String raw, {required String fallbackType}) {
    if (raw.contains('::')) {
      final idx = raw.indexOf('::');
      return (type: raw.substring(0, idx), id: raw.substring(idx + 2));
    }
    return (type: fallbackType.isNotEmpty ? fallbackType : 'movie', id: raw);
  }

  static Future<Map<String, dynamic>> _loadManifest(
    ToolkitResourceEntry entry,
    String base,
    Dio dio, {
    CancelToken? cancelToken,
  }) async {
    if (entry.scriptCode.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(entry.scriptCode);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    final data = await _getJson('$base/manifest.json', dio, cancelToken: cancelToken);
    return data is Map ? Map<String, dynamic>.from(data) : const {};
  }

  static Future<dynamic> _getJson(String url, Dio dio, {CancelToken? cancelToken}) async {
    try {
      final resp = await dio
          .get<String>(
            url,
            cancelToken: cancelToken,
            options: Options(responseType: ResponseType.plain, validateStatus: (c) => c != null && c < 400),
          )
          .timeout(const Duration(seconds: 10));
      final text = resp.data?.trim() ?? '';
      if (text.isEmpty) return null;
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }
}
