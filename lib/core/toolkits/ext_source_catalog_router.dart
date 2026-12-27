import 'package:dio/dio.dart';
import '../engine/musicfree_plugin_runner.dart';
import 'podcast_rss_catalog_helper.dart';
import 'stremio_addon_catalog_helper.dart';
import 'subscription_url_classifier.dart';
import 'toolkit_models.dart';
import 'tvbox_live_parser.dart';
import 'unified_source_domain.dart';

/// 扩展协议目录路由器（独立拆分，保持 `DslToolkitCatalogRouter` ≤ 500 行）
///
/// 负责分发：
/// - `stremio_addon`（Stremio 插件）
/// - `podcast_rss`（播客 RSS 2.0 / Atom）
/// - `musicfree_plugin`（MusicFree JS 插件）
class ExtSourceCatalogRouter {
  ExtSourceCatalogRouter._();

  static const Set<String> supportedKinds = {
    'stremio_addon',
    'podcast_rss',
    'musicfree_plugin',
  };

  static bool handlesKind(String kind) => supportedKinds.contains(kind.trim().toLowerCase());

  /// 嗅探 MusicFree JS 插件，避免膨胀 `SubscriptionUrlClassifier`
  static SubscriptionClassifyResult? tryClassifyMusicFree({
    required String url,
    required String text,
    required AudioScriptMetadata audioMeta,
    required String defaultTitle,
    String customName = '',
  }) {
    if (!audioMeta.isMusicFreePlugin) return null;
    final title = customName.trim().isNotEmpty
        ? customName.trim()
        : (audioMeta.name.isNotEmpty ? audioMeta.name : defaultTitle);
    return SubscriptionClassifyResult(
      mode: 'single_entries',
      detectedKind: 'musicfree_plugin',
      summary: '已识别为 MusicFree 音乐插件：$title',
      entries: [
        ToolkitResourceEntry(
          id: TvBoxLiveParser.stableId('musicfree', '$url|$title'),
          kind: 'musicfree_plugin',
          domain: UnifiedSourceDomain.audio,
          title: title,
          baseUrl: url,
          group: 'MusicFree 插件',
          scriptCode: text,
          roles: const ['audio-search', 'audio-resolver', 'audio-discover', 'lyrics-provider'],
        ),
      ],
    );
  }

  /// 嗅探 OPML / RSS 2.0 / Atom 播客订阅源
  static SubscriptionClassifyResult? tryClassifyPodcastXml({
    required String url,
    required String text,
    required String defaultTitle,
    String customName = '',
  }) {
    if (PodcastRssCatalogHelper.looksLikeOpml(text)) {
      List<Map<String, String>> feeds = const [];
      try {
        feeds = PodcastRssCatalogHelper.parseOpmlFeeds(text);
      } catch (_) {}
      if (feeds.isNotEmpty) {
        final entries = feeds.map((f) {
          final feedUrl = f['xmlUrl'] ?? '';
          final feedTitle = (f['title']?.isNotEmpty == true) ? f['title']! : defaultTitle;
          return ToolkitResourceEntry(
            id: TvBoxLiveParser.stableId('podcast_rss', feedUrl),
            kind: 'podcast_rss',
            domain: UnifiedSourceDomain.audiobook,
            title: feedTitle,
            baseUrl: feedUrl,
            group: '播客订阅',
            roles: const ['audiobook-source'],
          );
        }).toList();
        return SubscriptionClassifyResult(
          mode: 'single_entries',
          detectedKind: 'podcast_rss',
          summary: '已解析 OPML 播客清单（${entries.length} 个订阅）',
          entries: entries,
        );
      }
    }
    if (PodcastRssCatalogHelper.looksLikePodcastFeed(text)) {
      try {
        final feed = PodcastRssCatalogHelper.parseFeed(text, feedUrl: url);
        final title = customName.trim().isNotEmpty
            ? customName.trim()
            : ('${feed['title'] ?? ''}'.trim().isNotEmpty ? '${feed['title']}'.trim() : defaultTitle);
        final episodes = feed['episodes'] is List ? (feed['episodes'] as List).length : 0;
        return SubscriptionClassifyResult(
          mode: 'single_entries',
          detectedKind: 'podcast_rss',
          summary: '已识别为播客 RSS 订阅（$episodes 集）：$title',
          entries: [
            ToolkitResourceEntry(
              id: TvBoxLiveParser.stableId('podcast_rss', url),
              kind: 'podcast_rss',
              domain: UnifiedSourceDomain.audiobook,
              title: title,
              baseUrl: url,
              group: '播客订阅',
              roles: const ['audiobook-source'],
            ),
          ],
        );
      } catch (_) {}
    }
    return null;
  }

  /// 嗅探 Stremio Addon `manifest.json`
  static SubscriptionClassifyResult? tryClassifyStremioManifest({
    required String url,
    required dynamic decoded,
    required String cleanedJson,
    required String defaultTitle,
    String customName = '',
  }) {
    if (!StremioAddonCatalogHelper.looksLikeStremioManifest(decoded)) return null;
    final manifest = Map<String, dynamic>.from(decoded as Map);
    final normUrl = StremioAddonCatalogHelper.normalizeBaseUrl(url);
    final title = customName.trim().isNotEmpty
        ? customName.trim()
        : ('${manifest['name'] ?? ''}'.trim().isNotEmpty ? '${manifest['name']}'.trim() : defaultTitle);
    return SubscriptionClassifyResult(
      mode: 'single_entries',
      detectedKind: 'stremio_addon',
      summary: '已识别为 Stremio 插件：$title',
      entries: [
        ToolkitResourceEntry(
          id: TvBoxLiveParser.stableId('stremio_addon', normUrl),
          kind: 'stremio_addon',
          domain: UnifiedSourceDomain.video,
          title: title,
          baseUrl: normUrl,
          group: 'Stremio 插件',
          scriptCode: cleanedJson,
          roles: const ['catalog-provider', 'searchable-source'],
        ),
      ],
    );
  }

  static Future<dynamic> handleStage(
    ToolkitResourceEntry entry, {
    required String stage,
    required Map<String, dynamic> step,
    required Dio dio,
    CancelToken? cancelToken,
  }) async {
    switch (entry.kind.trim().toLowerCase()) {
      case 'stremio_addon':
        return StremioAddonCatalogHelper.handleStage(
          entry,
          stage: stage,
          step: step,
          dio: dio,
          cancelToken: cancelToken,
        );
      case 'podcast_rss':
        return PodcastRssCatalogHelper.handleStage(
          entry,
          stage: stage,
          step: step,
          dio: dio,
          cancelToken: cancelToken,
        );
      case 'musicfree_plugin':
        return _handleMusicFreeStage(entry, stage: stage, step: step, dio: dio);
      default:
        return const [];
    }
  }

  static Future<dynamic> _handleMusicFreeStage(
    ToolkitResourceEntry entry, {
    required String stage,
    required Map<String, dynamic> step,
    required Dio dio,
  }) async {
    switch (stage) {
      case 'categories':
        final lists = await MusicFreePluginRunner.getTopLists(entry, dio);
        if (lists.isEmpty) {
          return const [
            {'label': '推荐', 'value': 'default'}
          ];
        }
        return lists
            .whereType<Map>()
            .map((g) => {'label': '${g['title'] ?? '榜单'}', 'value': '${g['title'] ?? ''}'})
            .toList();
      case 'search':
        final kw = '${step['keyword'] ?? ''}'.trim();
        final page = int.tryParse('${step['page'] ?? 1}') ?? 1;
        final type = '${step['type'] ?? 'music'}'.trim();
        final res = await MusicFreePluginRunner.search(entry, kw, dio, page: page, type: type);
        return res['data'] ?? const [];
      case 'list':
      case 'browse':
        final lists = await MusicFreePluginRunner.getTopLists(entry, dio);
        if (lists.isEmpty) return const [];
        final reqCat = '${step['category'] ?? ''}'.trim();
        Map targetGroup = lists.first is Map ? lists.first as Map : const {};
        if (reqCat.isNotEmpty && reqCat != 'default') {
          for (final g in lists.whereType<Map>()) {
            if ('${g['title'] ?? ''}'.trim() == reqCat) {
              targetGroup = g;
              break;
            }
          }
        }
        final items = targetGroup['data'] is List ? targetGroup['data'] as List : const [];
        if (items.isEmpty) return const [];
        final firstList = items.first is Map ? Map<String, dynamic>.from(items.first as Map) : const <String, dynamic>{};
        final detail = await MusicFreePluginRunner.getTopListDetail(entry, firstList, dio);
        return detail['musicList'] ?? const [];
      case 'play':
        final rawItem = step['musicItem'] is Map
            ? Map<String, dynamic>.from(step['musicItem'] as Map)
            : <String, dynamic>{
                'id': '${step['id'] ?? step['songId'] ?? ''}'.trim(),
                'title': '${step['title'] ?? ''}'.trim(),
                'artist': '${step['artist'] ?? ''}'.trim(),
              };
        final quality = '${step['quality'] ?? 'standard'}'.trim();
        return (await MusicFreePluginRunner.getMediaSource(entry, rawItem, quality, dio)) ??
            const {'error': '未解析到可用音频直链'};
      default:
        return const [];
    }
  }
}
