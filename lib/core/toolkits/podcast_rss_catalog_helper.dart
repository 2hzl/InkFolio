import 'package:dio/dio.dart';
import 'package:xml/xml.dart';
import 'toolkit_models.dart';

/// 纯中立播客 RSS 2.0 / Atom / OPML 解析与目录适配器（零内置订阅源）
///
/// 使用已锁定的 `package:xml/xml.dart`，全平台零新增原生依赖。
class PodcastRssCatalogHelper {
  PodcastRssCatalogHelper._();

  static const Duration cacheTtl = Duration(minutes: 10);
  static final Map<String, ({Map<String, dynamic> feed, int expiresAtMs})> _feedCache = {};

  static void clearCache() => _feedCache.clear();

  static int invalidateBySourceId(String sourceId) {
    final prefix = '${sourceId.trim()}|';
    final keys = _feedCache.keys.where((k) => k.startsWith(prefix)).toList();
    for (final k in keys) {
      _feedCache.remove(k);
    }
    return keys.length;
  }

  static bool looksLikeOpml(String text) {
    final head = text.trimLeft();
    final sample = head.length > 1024 ? head.substring(0, 1024).toLowerCase() : head.toLowerCase();
    return sample.contains('<opml') && (sample.contains('<outline') || sample.contains('xmlurl'));
  }

  static bool looksLikePodcastFeed(String text) {
    final head = text.trimLeft();
    final sample = head.length > 1024 ? head.substring(0, 1024).toLowerCase() : head.toLowerCase();
    return sample.contains('<rss') || sample.contains('<feed');
  }

  /// 解析 OPML 批量订阅清单，提取所有带 `xmlUrl` 的 `<outline>` 节点
  static List<Map<String, String>> parseOpmlFeeds(String xmlText) {
    final doc = XmlDocument.parse(xmlText.replaceFirst('\uFEFF', '').trim());
    final out = <Map<String, String>>[];
    final seen = <String>{};
    for (final el in doc.findAllElements('outline')) {
      final xmlUrl = (el.getAttribute('xmlUrl') ?? el.getAttribute('xmlurl') ?? '').trim();
      if (xmlUrl.isEmpty || !seen.add(xmlUrl)) continue;
      final title = (el.getAttribute('title') ?? el.getAttribute('text') ?? xmlUrl).trim();
      final htmlUrl = (el.getAttribute('htmlUrl') ?? el.getAttribute('htmlurl') ?? '').trim();
      out.add({'title': title, 'xmlUrl': xmlUrl, 'htmlUrl': htmlUrl});
    }
    return out;
  }

  /// 解析 `itunes:duration`（支持 `"3661"`、`"12:34"`、`"01:02:03"`）为秒数
  static int parseDurationSeconds(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return 0;
    if (RegExp(r'^\d+$').hasMatch(s)) return int.tryParse(s) ?? 0;
    final parts = s.split(':').map((e) => int.tryParse(e.trim())).toList();
    if (parts.any((e) => e == null)) return 0;
    if (parts.length == 2) return parts[0]! * 60 + parts[1]!;
    if (parts.length == 3) return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
    return 0;
  }

  /// 解析 RSS 2.0 或 Atom XML 为标准化节目与剧集结构
  static Map<String, dynamic> parseFeed(String xmlText, {String feedUrl = ''}) {
    final doc = XmlDocument.parse(xmlText.replaceFirst('\uFEFF', '').trim());
    final root = doc.rootElement;
    if (root.localName.toLowerCase() == 'feed') {
      return _parseAtom(root, feedUrl: feedUrl);
    }
    return _parseRss2(root, feedUrl: feedUrl);
  }

  static Map<String, dynamic> _parseRss2(XmlElement root, {required String feedUrl}) {
    final channel = root.findElements('channel').firstOrNull ?? root;
    final feedTitle = _childText(channel, 'title');
    final feedDesc = _childText(channel, 'description');
    final feedCover = _findImageHref(channel);
    final feedAuthor = _childText(channel, 'author');

    final episodes = <Map<String, dynamic>>[];
    for (final item in channel.findElements('item')) {
      final enclosure = item.findElements('enclosure').firstOrNull;
      final audioUrl = (enclosure?.getAttribute('url') ?? '').trim();
      if (audioUrl.isEmpty) continue;
      final title = _childText(item, 'title');
      final guid = _childText(item, 'guid');
      final pubDate = _childText(item, 'pubDate');
      final summary = _childText(item, 'summary').isNotEmpty
          ? _childText(item, 'summary')
          : _childText(item, 'description');
      final durationSec = parseDurationSeconds(_childText(item, 'duration'));
      final cover = _findImageHref(item).isNotEmpty ? _findImageHref(item) : feedCover;
      episodes.add({
        'id': guid.isNotEmpty ? guid : audioUrl,
        'title': title.isNotEmpty ? title : '未命名单集',
        'url': audioUrl,
        'cover': cover,
        'description': _stripHtml(summary),
        'pubDate': pubDate,
        'durationSeconds': durationSec,
        'mimeType': (enclosure?.getAttribute('type') ?? 'audio/mpeg').trim(),
        'author': _childText(item, 'author').isNotEmpty ? _childText(item, 'author') : feedAuthor,
        'mediaType': 'audio',
      });
    }
    return {
      'title': feedTitle,
      'description': _stripHtml(feedDesc),
      'cover': feedCover,
      'author': feedAuthor,
      'feedUrl': feedUrl,
      'episodes': episodes,
    };
  }

  static Map<String, dynamic> _parseAtom(XmlElement root, {required String feedUrl}) {
    final feedTitle = _childText(root, 'title');
    final feedDesc = _childText(root, 'subtitle');
    final feedCover = _findImageHref(root).isNotEmpty
        ? _findImageHref(root)
        : _childText(root, 'logo');
    final episodes = <Map<String, dynamic>>[];
    for (final entry in root.findElements('entry')) {
      String audioUrl = '';
      String mimeType = 'audio/mpeg';
      for (final link in entry.findElements('link')) {
        final rel = (link.getAttribute('rel') ?? '').toLowerCase();
        final type = (link.getAttribute('type') ?? '').toLowerCase();
        final href = (link.getAttribute('href') ?? '').trim();
        if (href.isNotEmpty && (rel == 'enclosure' || type.startsWith('audio/'))) {
          audioUrl = href;
          mimeType = type.isNotEmpty ? type : mimeType;
          break;
        }
      }
      if (audioUrl.isEmpty) continue;
      final id = _childText(entry, 'id');
      final title = _childText(entry, 'title');
      final summary = _childText(entry, 'summary').isNotEmpty
          ? _childText(entry, 'summary')
          : _childText(entry, 'content');
      final durationSec = parseDurationSeconds(_childText(entry, 'duration'));
      episodes.add({
        'id': id.isNotEmpty ? id : audioUrl,
        'title': title.isNotEmpty ? title : '未命名单集',
        'url': audioUrl,
        'cover': _findImageHref(entry).isNotEmpty ? _findImageHref(entry) : feedCover,
        'description': _stripHtml(summary),
        'pubDate': _childText(entry, 'published').isNotEmpty
            ? _childText(entry, 'published')
            : _childText(entry, 'updated'),
        'durationSeconds': durationSec,
        'mimeType': mimeType,
        'author': '',
        'mediaType': 'audio',
      });
    }
    return {
      'title': feedTitle,
      'description': _stripHtml(feedDesc),
      'cover': feedCover,
      'author': '',
      'feedUrl': feedUrl,
      'episodes': episodes,
    };
  }

  /// 统一四段式目录路由适配（`categories` / `list` / `search` / `detail` / `play`）
  static Future<dynamic> handleStage(
    ToolkitResourceEntry entry, {
    required String stage,
    required Map<String, dynamic> step,
    required Dio dio,
    CancelToken? cancelToken,
  }) async {
    if (stage == 'categories') {
      return const [
        {'label': '全部单集', 'value': 'all'},
      ];
    }
    if (stage == 'play') {
      final url = '${step['url'] ?? step['id'] ?? ''}'.trim();
      if (url.isNotEmpty && (url.startsWith('http://') || url.startsWith('https://'))) {
        return {'url': url, 'mediaType': 'audio'};
      }
    }

    final feed = await _loadFeedCached(entry, dio, cancelToken: cancelToken);
    final episodes = (feed['episodes'] as List? ?? const []).whereType<Map>().toList();

    if (stage == 'list' || stage == 'browse') {
      return episodes
          .map((e) => {
                'id': e['id'],
                'title': e['title'],
                'cover': e['cover'],
                'url': e['url'],
                'remarks': e['durationSeconds'] is int && (e['durationSeconds'] as int) > 0
                    ? _formatDuration(e['durationSeconds'] as int)
                    : e['pubDate'],
                'description': e['description'],
                'mediaType': 'audio',
              })
          .toList();
    }
    if (stage == 'search') {
      final kw = '${step['keyword'] ?? ''}'.trim().toLowerCase();
      return episodes
          .where((e) =>
              kw.isEmpty ||
              '${e['title'] ?? ''}'.toLowerCase().contains(kw) ||
              '${e['description'] ?? ''}'.toLowerCase().contains(kw))
          .map((e) => {
                'id': e['id'],
                'title': e['title'],
                'cover': e['cover'],
                'url': e['url'],
                'mediaType': 'audio',
              })
          .toList();
    }
    if (stage == 'detail') {
      final itemId = '${step['id'] ?? ''}'.trim();
      final matched = episodes.where((e) => '${e['id']}' == itemId).firstOrNull ?? episodes.firstOrNull;
      return {
        'id': matched?['id'] ?? entry.id,
        'title': matched?['title'] ?? feed['title'] ?? entry.title,
        'cover': matched?['cover'] ?? feed['cover'] ?? '',
        'description': matched?['description'] ?? feed['description'] ?? '',
        'mediaType': 'audio',
        'playlists': [
          {
            'name': feed['title']?.toString().isNotEmpty == true ? feed['title'] : entry.title,
            'episodes': episodes
                .map((e) => {'name': e['title'], 'url': e['url'], 'id': e['id']})
                .toList(),
          }
        ],
      };
    }
    if (stage == 'play') {
      final itemId = '${step['id'] ?? ''}'.trim();
      final matched = episodes.where((e) => '${e['id']}' == itemId).firstOrNull ?? episodes.firstOrNull;
      if (matched == null) return {'error': '未找到可播放的播客单集'};
      return {'url': matched['url'], 'mediaType': 'audio'};
    }
    return const [];
  }

  static Future<Map<String, dynamic>> _loadFeedCached(
    ToolkitResourceEntry entry,
    Dio dio, {
    CancelToken? cancelToken,
  }) async {
    final key = '${entry.id}|${entry.baseUrl}';
    final now = DateTime.now().millisecondsSinceEpoch;
    final cached = _feedCache[key];
    if (cached != null && cached.expiresAtMs > now) return cached.feed;

    String xml = entry.scriptCode.trim();
    try {
      if (xml.isEmpty && entry.baseUrl.trim().startsWith('http')) {
        final resp = await dio
            .get<String>(
              entry.baseUrl.trim(),
              cancelToken: cancelToken,
              options: Options(responseType: ResponseType.plain, validateStatus: (c) => c != null && c < 400),
            )
            .timeout(const Duration(seconds: 12));
        xml = resp.data?.trim() ?? '';
      }
      if (xml.isEmpty) return const {'title': '', 'episodes': []};
      final parsed = parseFeed(xml, feedUrl: entry.baseUrl);
      _feedCache[key] = (feed: parsed, expiresAtMs: now + cacheTtl.inMilliseconds);
      return parsed;
    } catch (_) {
      return const {'title': '', 'episodes': []};
    }
  }

  static String _childText(XmlElement parent, String localName) {
    final target = localName.toLowerCase();
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.localName.toLowerCase() == target) {
        return child.innerText.trim();
      }
    }
    return '';
  }

  static String _findImageHref(XmlElement parent) {
    for (final child in parent.children.whereType<XmlElement>()) {
      final name = child.localName.toLowerCase();
      if (name == 'image' || name == 'thumbnail') {
        final href = child.getAttribute('href')?.trim() ?? '';
        if (href.isNotEmpty) return href;
        final urlAttr = child.getAttribute('url')?.trim() ?? '';
        if (urlAttr.isNotEmpty) return urlAttr;
        final urlChild = _childText(child, 'url');
        if (urlChild.isNotEmpty) return urlChild;
      }
    }
    return '';
  }

  static String _stripHtml(String raw) =>
      raw.replaceAll(RegExp(r'<[^>]*>'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _formatDuration(int totalSeconds) {
    final h = totalSeconds ~/ 3600;
    final m = (totalSeconds % 3600) ~/ 60;
    final s = totalSeconds % 60;
    String p2(int n) => n < 10 ? '0$n' : '$n';
    return h > 0 ? '$h:${p2(m)}:${p2(s)}' : '${p2(m)}:${p2(s)}';
  }
}
