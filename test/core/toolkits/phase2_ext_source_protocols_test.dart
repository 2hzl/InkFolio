import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:deepcloud_mobile/core/database/app_database.dart';
import 'package:deepcloud_mobile/core/database/database_schema_migrator.dart';
import 'package:deepcloud_mobile/core/engine/musicfree_plugin_runner.dart';
import 'package:deepcloud_mobile/core/toolkits/dsl_toolkit_catalog_router.dart';
import 'package:deepcloud_mobile/core/toolkits/podcast_rss_catalog_helper.dart';
import 'package:deepcloud_mobile/core/toolkits/subscription_url_classifier.dart';
import 'package:deepcloud_mobile/core/toolkits/unified_source_domain.dart';
import 'package:deepcloud_mobile/core/toolkits/unified_source_ingestor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late HttpServer server;
  late String baseUrl;
  HttpOverrides? prevHttpOverrides;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    prevHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    db = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(version: 1, onCreate: DatabaseSchemaMigrator.createDB),
    );
    await DatabaseSchemaMigrator.ensureTableColumns(db);
    AppDatabase.instance.setDatabaseForTesting(db);

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final path = req.uri.path;
      req.response.headers.contentType = ContentType.json;
      if (path == '/mf/search') {
        req.response.write(jsonEncode({
          'items': [
            {'id': 'm1', 'title': '回环夜曲', 'artist': '测试乐队', 'album': 'Demo'},
          ]
        }));
      } else if (path == '/mf/play') {
        req.response.write(jsonEncode({'url': '$baseUrl/audio/m1.mp3'}));
      } else if (path == '/mf/lyric') {
        req.response.write(jsonEncode({'lrc': '[00:00.00]Hello MusicFree'}));
      } else if (path == '/mf/toplists') {
        req.response.write(jsonEncode([
          {'title': '热歌榜', 'data': [{'id': 't1', 'title': '本地热榜'}]}
        ]));
      } else if (path == '/mf/html') {
        req.response.headers.contentType = ContentType.html;
        req.response.write('<ul><li><a href="/x">歌名A</a></li><li><a href="/y">歌名B</a></li></ul>');
      } else if (path == '/stremio/manifest.json') {
        req.response.write(jsonEncode({
          'id': 'org.demo.stremio',
          'name': 'Demo Addon',
          'version': '1.0.0',
          'resources': ['catalog', 'meta', 'stream', 'subtitles'],
          'types': ['movie', 'series'],
          'catalogs': [
            {'type': 'movie', 'id': 'top', 'name': '热门电影', 'extra': [{'name': 'search'}, {'name': 'skip'}]},
          ]
        }));
      } else if (path == '/stremio/catalog/movie/top.json') {
        req.response.write(jsonEncode({
          'metas': [
            {'id': 'tt001', 'type': 'movie', 'name': '星际测试', 'poster': '$baseUrl/p.jpg', 'releaseInfo': '2026'}
          ]
        }));
      } else if (path == '/stremio/catalog/movie/top/search=%E6%98%9F%E9%99%85.json' ||
          req.uri.toString().contains('search=')) {
        req.response.write(jsonEncode({
          'metas': [
            {'id': 'tt001', 'type': 'movie', 'name': '星际测试'}
          ]
        }));
      } else if (path == '/stremio/meta/movie/tt001.json') {
        req.response.write(jsonEncode({
          'meta': {
            'id': 'tt001',
            'type': 'movie',
            'name': '星际测试',
            'description': '描述文本',
            'videos': [{'id': 'tt001:1', 'title': '正片 4K'}]
          }
        }));
      } else if (path == '/stremio/stream/movie/tt001%3A1.json' || path == '/stremio/stream/movie/tt001:1.json') {
        req.response.write(jsonEncode({
          'streams': [
            {
              'title': '1080p Direct',
              'url': '$baseUrl/video/tt001.mp4',
              'behaviorHints': {
                'proxyHeaders': {'request': {'Referer': '$baseUrl/'}}
              }
            },
            {
              'title': 'Magnet Backup',
              'infoHash': '0123456789abcdef0123456789abcdef01234567',
              'sources': ['tracker:udp://tracker.demo:6969']
            }
          ]
        }));
      } else if (path.startsWith('/stremio/subtitles/')) {
        req.response.write(jsonEncode({
          'subtitles': [{'id': 'zh', 'lang': 'zho', 'url': '$baseUrl/sub/zh.srt'}]
        }));
      } else if (path == '/podcast.xml') {
        req.response.headers.contentType = ContentType('application', 'rss+xml', charset: 'utf-8');
        req.response.write('''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>测试播客</title>
    <description>频道简介</description>
    <itunes:image href="$baseUrl/cover.jpg"/>
    <item>
      <title>第1期：开场</title>
      <guid>ep-1</guid>
      <enclosure url="$baseUrl/ep1.mp3" type="audio/mpeg"/>
      <itunes:duration>01:02:03</itunes:duration>
      <description><![CDATA[<p>单集简介</p>]]></description>
    </item>
  </channel>
</rss>''');
      } else {
        req.response.statusCode = 404;
        req.response.write('{}');
      }
      await req.response.close();
    });
  });

  tearDown(() async {
    MusicFreePluginRunner.clearCache();
    PodcastRssCatalogHelper.clearCache();
    await server.close(force: true);
    HttpOverrides.global = prevHttpOverrides;
    await db.close();
  });

  test('MusicFree 插件元数据识别、与 LX v2 互斥、ingestor 落库及沙箱能力闭环', () async {
    const lxCode = '''
// @name LX Test
const { EVENT_NAMES, on } = globalThis.lx;
lx.on(EVENT_NAMES.request, ({ action }) => Promise.resolve(''));
''';
    final lxMeta = AudioScriptMetadata.parse(lxCode);
    expect(lxMeta.looksLikeAudioScript, isTrue);
    expect(lxMeta.isMusicFreePlugin, isFalse);

    final mfCode = '''
const axios = require('axios');
const cheerio = require('cheerio');
module.exports = {
  platform: '本地演示音源',
  version: '0.2.0',
  author: 'UnitTester',
  async search(query, page, type) {
    const res = await axios.get('$baseUrl/mf/search', { params: { q: query, page } });
    const htmlRes = await axios.get('$baseUrl/mf/html', { responseType: 'text' });
    const \$ = cheerio.load(htmlRes.data);
    const scraped = [];
    \$('ul&&li').each(function () { scraped.push(\$(this).find('a').text()); });
    return { isEnd: true, data: res.data.items.map(x => Object.assign(x, { note: scraped.join(',') })) };
  },
  async getMediaSource(musicItem, quality) {
    const res = await axios.get('$baseUrl/mf/play', { params: { id: musicItem.id, q: quality } });
    return { url: res.data.url, headers: { 'X-Demo': '1' } };
  },
  async getLyric(musicItem) {
    const res = await axios.get('$baseUrl/mf/lyric');
    return { rawLrc: res.data.lrc };
  },
  async getTopLists() {
    const res = await axios.get('$baseUrl/mf/toplists');
    return res.data;
  }
};
''';
    final mfMeta = AudioScriptMetadata.parse(mfCode);
    expect(mfMeta.isMusicFreePlugin, isTrue);
    expect(mfMeta.name, '本地演示音源');
    expect(mfMeta.version, '0.2.0');

    final entry = await UnifiedSourceIngestor.tryImportJsSource('$baseUrl/demo.js', mfCode);
    expect(entry, isNotNull);
    expect(entry!.kind, 'musicfree_plugin');
    expect(entry.roles, containsAll(['audio-search', 'audio-resolver', 'audio-discover', 'lyrics-provider']));

    final dio = Dio();
    addTearDown(() => dio.close(force: true));

    final probe = await MusicFreePluginRunner.probePlugin(entry, dio);
    expect(probe['ok'], isTrue, reason: '$probe');
    expect(probe['platform'], '本地演示音源');
    expect(probe['methods'], containsAll(['search', 'getMediaSource', 'getLyric', 'getTopLists']));

    final search = await MusicFreePluginRunner.search(entry, '夜曲', dio);
    expect((search['data'] as List).length, 1);
    expect((search['data'] as List).first['title'], '回环夜曲');
    expect((search['data'] as List).first['note'], contains('歌名A'));

    final media = await MusicFreePluginRunner.getMediaSource(entry, {'id': 'm1'}, '320k', dio);
    expect(media?['url'], '$baseUrl/audio/m1.mp3');
    expect(MusicFreePluginRunner.cacheLength, 1);
    MusicFreePluginRunner.invalidateBySourceId(entry.id);
    expect(MusicFreePluginRunner.cacheLength, 0);

    final lyric = await MusicFreePluginRunner.getLyric(entry, {'id': 'm1'}, dio);
    expect(lyric?['rawLrc'], '[00:00.00]Hello MusicFree');

    final topLists = await MusicFreePluginRunner.getTopLists(entry, dio);
    expect(topLists.length, 1);

    final classified = await SubscriptionUrlClassifier.classifyAndBuild('$baseUrl/demo.js', rawText: mfCode);
    expect(classified.detectedKind, 'musicfree_plugin');
  });

  test('Podcast RSS 2.0 / Atom / OPML 解析、时长转换与目录路由', () async {
    expect(PodcastRssCatalogHelper.parseDurationSeconds('3661'), 3661);
    expect(PodcastRssCatalogHelper.parseDurationSeconds('12:34'), 754);
    expect(PodcastRssCatalogHelper.parseDurationSeconds('01:02:03'), 3723);

    const opml = '''<?xml version="1.0" encoding="UTF-8"?>
<opml version="2.0"><body>
  <outline text="科技播客" title="科技播客" xmlUrl="https://example.invalid/feed1.xml" />
  <outline text="重复项" xmlUrl="https://example.invalid/feed1.xml" />
  <outline text="故事播客" xmlUrl="https://example.invalid/feed2.xml" />
</body></opml>''';
    final opmlRes = await SubscriptionUrlClassifier.classifyAndBuild('https://example.invalid/subs.opml', rawText: opml);
    expect(opmlRes.detectedKind, 'podcast_rss');
    expect(opmlRes.entries.length, 2);

    const atom = '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Atom 播客</title>
  <entry>
    <id>a1</id><title>Atom 第1期</title>
    <link rel="enclosure" type="audio/mpeg" href="https://example.invalid/a1.mp3"/>
    <summary>测试摘要</summary>
  </entry>
</feed>''';
    final atomFeed = PodcastRssCatalogHelper.parseFeed(atom);
    expect(atomFeed['title'], 'Atom 播客');
    expect((atomFeed['episodes'] as List).first['url'], 'https://example.invalid/a1.mp3');

    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    final fetched = await SubscriptionUrlClassifier.fetchAndClassify('$baseUrl/podcast.xml', dio);
    expect(fetched.detectedKind, 'podcast_rss');
    final entry = fetched.entries.single;
    final list = await DslToolkitCatalogRouter.handleCatalogStage(entry, stage: 'list', step: const {}, dio: dio) as List;
    expect(list.length, 1);
    expect(list.first['mediaType'], 'audio');
    expect(list.first['remarks'], '1:02:03');

    final detail = await DslToolkitCatalogRouter.handleCatalogStage(entry, stage: 'detail', step: const {'id': 'ep-1'}, dio: dio) as Map;
    expect(detail['title'], '第1期：开场');
    expect((detail['playlists'] as List).isNotEmpty, isTrue);

    final play = await DslToolkitCatalogRouter.handleCatalogStage(entry, stage: 'play', step: const {'id': 'ep-1'}, dio: dio) as Map;
    expect(play['url'], '$baseUrl/ep1.mp3');
  });

  test('Stremio Addon 嗅探与五阶段目录路由（含 proxyHeaders 与 infoHash 转磁力）', () async {
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    final classified = await SubscriptionUrlClassifier.fetchAndClassify('$baseUrl/stremio/manifest.json', dio);
    expect(classified.detectedKind, 'stremio_addon');
    final entry = classified.entries.single;
    expect(entry.baseUrl, '$baseUrl/stremio');

    final cats = await DslToolkitCatalogRouter.handleCatalogStage(entry, stage: 'categories', step: const {}, dio: dio) as List;
    expect(cats.first['value'], 'movie::top');

    final list = await DslToolkitCatalogRouter.handleCatalogStage(entry, stage: 'list', step: const {'category': 'movie::top'}, dio: dio) as List;
    expect(list.first['title'], '星际测试');

    final search = await DslToolkitCatalogRouter.handleCatalogStage(entry, stage: 'search', step: const {'keyword': '星际'}, dio: dio) as List;
    expect(search.length, 1);

    final detail = await DslToolkitCatalogRouter.handleCatalogStage(entry, stage: 'detail', step: const {'id': 'movie::tt001'}, dio: dio) as Map;
    expect(detail['title'], '星际测试');
    expect(((detail['playlists'] as List).first['episodes'] as List).first['id'], 'movie::tt001:1');

    final play = await DslToolkitCatalogRouter.handleCatalogStage(entry, stage: 'play', step: const {'id': 'movie::tt001:1'}, dio: dio) as Map;
    expect(play['url'], '$baseUrl/video/tt001.mp4');
    expect(play['headers']['Referer'], '$baseUrl/');
    expect((play['subtitles'] as List).first['lang'], 'zho');
    expect('${(play['streams'] as List)[1]['url']}', startsWith('magnet:?xt=urn:btih:0123456789abcdef'));
  });

  test('iOS 构建工作流默认最低版本已对齐为 14.0', () {
    final wf = File('.github/workflows/build-ios-apple-jvm.yml');
    expect(wf.existsSync(), isTrue);
    final text = wf.readAsStringSync();
    expect(text, contains("default: '14.0'"));
    expect(text, isNot(contains("default: '15.5'")));
  });
}
