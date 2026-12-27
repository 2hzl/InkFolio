import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:deepcloud_mobile/core/download/download_content_executor.dart';
import 'package:deepcloud_mobile/core/download/download_hls_executor.dart';
import 'package:deepcloud_mobile/core/download/download_service.dart';
import 'package:deepcloud_mobile/core/player/audio_service.dart';
import 'package:deepcloud_mobile/core/player/audio_stream_resilience_helper.dart';
import 'package:deepcloud_mobile/core/player/player_stall_watchdog.dart';

void main() {
  test('PlayerStallWatchdog 捕获真实微步抽搐卡顿（播 300ms 卡一次），且仍放行 3s 健康推进', () {
    final watchdog = PlayerStallWatchdog();
    final t0 = DateTime(2026, 12, 27, 18, 0, 0);
    watchdog.resetForNewEpisode(t0);

    // 锚定首帧完成时间
    watchdog.evaluate(
      isBuffering: false,
      isPlaying: true,
      isInitialized: true,
      hasRenderedFirstFrame: true,
      isResolving: false,
      isRecovering: false,
      isSeeking: false,
      position: const Duration(seconds: 10),
      now: t0,
    );

    // 3 次抽搐：每次仅微步推进 300ms（累计推进 600ms < 2500ms），总跨度 >= 6.5s 必须触发 thrashFailover
    StallRecoveryAction lastAction = StallRecoveryAction.none;
    for (var i = 0; i < 3; i++) {
      final stallAt = t0.add(Duration(seconds: 5 + i * 4));
      final pos = Duration(milliseconds: 10000 + i * 300);
      lastAction = watchdog.evaluate(
        isBuffering: true,
        isPlaying: true,
        isInitialized: true,
        hasRenderedFirstFrame: true,
        isResolving: false,
        isRecovering: false,
        isSeeking: false,
        position: pos,
        now: stallAt,
      );
      if (i < 2) {
        expect(lastAction, StallRecoveryAction.none);
        watchdog.evaluate(
          isBuffering: false,
          isPlaying: true,
          isInitialized: true,
          hasRenderedFirstFrame: true,
          isResolving: false,
          isRecovering: false,
          isSeeking: false,
          position: pos + const Duration(milliseconds: 200),
          now: stallAt.add(const Duration(seconds: 1)),
        );
      }
    }
    expect(lastAction, StallRecoveryAction.thrashFailover);
  });

  test('DownloadService.selectBestPlayableTask 优先命中已存在文件，跳过 failed 与孤儿记录', () {
    final rows = [
      {
        'id': 't_failed',
        'series_title': '测试剧',
        'episode_title': '第1集',
        'video_url': 'https://example.com/ep1.m3u8',
        'status': 'failed',
        'local_path': '/tmp/failed.mp4',
      },
      {
        'id': 't_deleted',
        'series_title': '测试剧',
        'episode_title': '第1集',
        'video_url': 'https://example.com/ep1.m3u8',
        'status': 'completed',
        'local_path': '/tmp/missing.mp4',
      },
      {
        'id': 't_downloading',
        'series_title': '测试剧',
        'episode_title': '第1集',
        'video_url': 'https://example.com/ep1.m3u8',
        'status': 'downloading',
        'local_path': '',
      },
      {
        'id': 't_ok',
        'series_title': '测试剧',
        'episode_title': '第1集',
        'video_url': 'https://example.com/ep1.m3u8',
        'status': 'completed',
        'local_path': '/tmp/exists.mp4',
      },
    ];

    final pickedOk = DownloadService.selectBestPlayableTask(
      rows,
      seriesTitle: '测试剧',
      episodeTitle: '第1集',
      statusResolver: (_, fb) => fb,
      fileExistsOverride: (path) => path == '/tmp/exists.mp4',
    );
    expect(pickedOk?['id'], 't_ok');

    // 若所有 completed 均缺文件，则回退到活跃 downloading 边下边播，绝不返回 failed
    final pickedLive = DownloadService.selectBestPlayableTask(
      rows,
      seriesTitle: '测试剧',
      episodeTitle: '第1集',
      statusResolver: (_, fb) => fb,
      fileExistsOverride: (_) => false,
    );
    expect(pickedLive?['id'], 't_downloading');
  });

  test('AudioStreamResilienceHelper 过期报错识别与 HTTP 416 Content-Range 解析', () {
    expect(AudioStreamResilienceHelper.isExpiredUrlError('HTTP error 403 Forbidden'), isTrue);
    expect(AudioStreamResilienceHelper.isExpiredUrlError('410 Gone signature expired'), isTrue);
    expect(AudioStreamResilienceHelper.isExpiredUrlError('401 Unauthorized'), isTrue);
    expect(AudioStreamResilienceHelper.isExpiredUrlError('socket timeout'), isFalse);

    expect(DownloadContentExecutor.parseTotalBytesFrom416ContentRange('bytes */1048576'), 1048576);
    expect(DownloadContentExecutor.parseTotalBytesFrom416ContentRange('bytes */0'), isNull);
    expect(DownloadContentExecutor.parseTotalBytesFrom416ContentRange('invalid'), isNull);
  });

  test('AudioService stop/pause 同步 _userPaused 并清理防抖定时器', () async {
    final svc = AudioService();
    svc.seedStateForTest(
      track: const AudioTrack(
        id: 'radio_1',
        title: '测试电台',
        url: 'https://radio.example/live.aac',
        isLive: true,
      ),
      position: const Duration(seconds: 30),
    );
    await svc.pause();
    expect(svc.isUserPausedForTest, isTrue);
    expect(svc.hasPendingBreakpointTimerForTest, isFalse);
    await svc.stop();
    expect(svc.isUserPausedForTest, isTrue);
  });

  test('DownloadHlsExecutor 多密钥轮换分别落盘 enc_0.key/enc_1.key，且缺片严禁标记完成', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final tmpDir = await Directory.systemTemp.createTemp('hls_fix_test_');
    addTearDown(() async {
      await server.close(force: true);
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    server.listen((req) async {
      final path = req.uri.path;
      if (path == '/key1.bin') {
        req.response.add(utf8.encode('0123456789abcdef'));
      } else if (path == '/key2.bin') {
        req.response.add(utf8.encode('fedcba9876543210'));
      } else if (path == '/seg0.ts') {
        req.response.add(List<int>.filled(188, 0x47));
      } else {
        req.response.statusCode = HttpStatus.notFound;
      }
      await req.response.close();
    });

    final base = 'http://127.0.0.1:${server.port}';
    final m3u8 = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:4
#EXT-X-KEY:METHOD=AES-128,URI="$base/key1.bin"
#EXTINF:4.0,
$base/seg0.ts
#EXT-X-KEY:METHOD=AES-128,URI="$base/key2.bin"
#EXTINF:4.0,
$base/seg1_missing.ts
#EXT-X-ENDLIST
''';

    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 3),
      receiveTimeout: const Duration(seconds: 3),
    ));

    Object? caughtError;
    try {
      await DownloadHlsExecutor.execute(
        id: 'hls_partial_case',
        targetStreamUrl: '$base/index.m3u8',
        prefetchedContent: m3u8,
        headers: const {},
        taskDir: tmpDir,
        dio: dio,
        cancelToken: CancelToken(),
        onSessionReady: (_) {},
        onProgress: (_, __) async {},
      );
    } catch (e) {
      caughtError = e;
    }

    // 1) 缺片必须抛出明确未完整错误，绝不静默标 completed
    expect(caughtError, isNotNull);
    expect(caughtError.toString(), contains('下载未完整'));
    // 2) 多密钥分别落盘不互相覆盖，且已下载的 seg0 保留供续传
    final k0 = File(p.join(tmpDir.path, 'enc_0.key'));
    final k1 = File(p.join(tmpDir.path, 'enc_1.key'));
    final s0 = File(p.join(tmpDir.path, 'segment_00000.ts'));
    expect(await k0.exists(), isTrue);
    expect(await k1.exists(), isTrue);
    expect(await k0.readAsString(), '0123456789abcdef');
    expect(await k1.readAsString(), 'fedcba9876543210');
    expect(await s0.exists(), isTrue);
  });

  test('DownloadContentExecutor HTTP 416 大小不匹配时删除脏 .part 自动从 0 重下成功', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final tmpDir = await Directory.systemTemp.createTemp('direct_416_test_');
    addTearDown(() async {
      await server.close(force: true);
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    final payload = utf8.encode('VALID_MP4_PAYLOAD_BYTES');
    var requests = 0;
    server.listen((req) async {
      requests++;
      final range = req.headers.value(HttpHeaders.rangeHeader);
      if (range != null) {
        req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */${payload.length}');
      } else {
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentLength = payload.length;
        req.response.add(payload);
      }
      await req.response.close();
    });

    // 预埋大于远端总大小的脏 .part 文件
    final stalePart = File(p.join(tmpDir.path, 'media.part'));
    await stalePart.writeAsBytes(List<int>.filled(payload.length + 50, 0xFF));

    final res = await DownloadContentExecutor.executeDirectStream(
      id: 'direct_416',
      url: 'http://127.0.0.1:${server.port}/video.mp4',
      headers: const {},
      mediaType: DownloadMediaType.video,
      taskDir: tmpDir,
      cancelToken: CancelToken(),
      onDirectSession: (_) {},
      onProgress: (_, __) async {},
      retryBaseDelay: const Duration(milliseconds: 50),
    );

    expect(requests, 2);
    expect(res.localPath, isNotNull);
    expect(res.totalBytes, payload.length);
    expect(await File(res.localPath!).readAsBytes(), payload);
  });
}
