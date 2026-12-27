import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:deepcloud_mobile/core/player/audio_queue_ops_helper.dart';
import 'package:deepcloud_mobile/core/player/audio_service.dart';
import 'package:deepcloud_mobile/core/player/hiker_media_action.dart';
import 'package:deepcloud_mobile/core/player/local_media_proxy_service.dart';
import 'package:deepcloud_mobile/presentation/components/audio/audio_stage_controls_panel.dart';

void main() {
  group('AudioService 队列管理与模式测试', () {
    late AudioService service;

    setUp(() {
      service = AudioService();
      service.clearQueue();
    });

    test('循环模式顺次轮转 (cycleLoopMode)', () {
      service.setLoopMode(AudioLoopMode.sequence);
      expect(service.loopMode, AudioLoopMode.sequence);

      service.cycleLoopMode();
      expect(service.loopMode, AudioLoopMode.listLoop);

      service.cycleLoopMode();
      expect(service.loopMode, AudioLoopMode.singleLoop);

      service.cycleLoopMode();
      expect(service.loopMode, AudioLoopMode.shuffle);

      service.cycleLoopMode();
      expect(service.loopMode, AudioLoopMode.sequence);
    });

    test('队列操作: addToQueue, playNext 插队, reorderQueue, removeFromQueue', () {
      const t1 = AudioTrack(id: '1', title: '曲目1', url: 'https://example.com/1.mp3');
      const t2 = AudioTrack(id: '2', title: '曲目2', url: 'https://example.com/2.mp3');
      const t3 = AudioTrack(id: '3', title: '曲目3', url: 'https://example.com/3.mp3');

      service.addToQueue(t1);
      service.addToQueue(t2);
      expect(service.playlist.length, 2);
      expect(service.playlist[0].id, '1');
      expect(service.playlist[1].id, '2');

      // 插队：将 t3 插入为下一首
      service.playNext(t3);
      expect(service.playlist.length, 3);
      expect(service.playlist[1].id, '3');

      // 重排：将第 0 首移动到最后
      service.reorderQueue(0, 3);
      expect(service.playlist.map((t) => t.id).toList(), ['3', '2', '1']);

      // 移除指定歌曲
      service.removeFromQueue('2');
      expect(service.playlist.map((t) => t.id).toList(), ['3', '1']);

      // 清空队列
      service.clearQueue();
      expect(service.playlist.isEmpty, isTrue);
    });

    test('歌词同步与偏移微调 (adjustLyricOffset, resetLyricOffset)', () {
      const lrc = '''
[00:01.00]第一行歌词
[00:03.00]第二行歌词
[00:05.00]第三行歌词
''';
      service.setLyric(lrc);
      expect(service.parsedLyrics.length, 3);
      expect(service.lyricOffsetMs, 0);

      service.adjustLyricOffset(500);
      expect(service.lyricOffsetMs, 500);

      service.adjustLyricOffset(-200);
      expect(service.lyricOffsetMs, 300);

      service.resetLyricOffset();
      expect(service.lyricOffsetMs, 0);
    });

    test('听书正倒序与播完本集停止开关', () {
      expect(service.audiobookAscOrder, isTrue);
      service.setAudiobookAscOrder(false);
      expect(service.audiobookAscOrder, isFalse);

      expect(service.stopAfterCurrent, isFalse);
      service.setStopAfterCurrent(true);
      expect(service.stopAfterCurrent, isTrue);
    });

    test('未初始化播放器的 stop 与 seek 不会阻塞且快速返回', () async {
      await service.stop().timeout(const Duration(seconds: 1));
      await service.seek(const Duration(seconds: 5)).timeout(const Duration(seconds: 1));
      expect(service.currentTrack, isNull);
    });

    test('LocalMediaProxyService 并发 start 单飞返回一致端口', () async {
      final proxy = LocalMediaProxyService.instance;
      try {
        final ports = await Future.wait([
          proxy.start(preferredPort: 0),
          proxy.start(preferredPort: 0),
          proxy.start(preferredPort: 0),
        ]);
        expect(ports.toSet().length, 1);
        expect(ports.first, greaterThan(0));
      } finally {
        await proxy.stop();
      }
    });

    test('resolveHikerAudioSource 放行 LX 音源动态 .php 音频代理直链并继续拦截普通网页', () async {
      final lxProxy = await resolveHikerAudioSource(
        'http://audio-proxy.example/wy/wy.php?type=mp3&id=3446326232&level=exhigh',
        ruleTitle: '枕音',
      );
      expect(lxProxy, isNotNull);
      expect(lxProxy!.url, 'http://audio-proxy.example/wy/wy.php?type=mp3&id=3446326232&level=exhigh');

      final audioCtxProxy = await resolveHikerAudioSource(
        'http://audio-proxy.example/api/song.php?id=999',
        ruleTitle: '枕音',
        detailUrl: 'deepapp://zhenyin-music/detail?id=1&mediaType=audio',
      );
      expect(audioCtxProxy, isNotNull);

      final plainPhpPage = await resolveHikerAudioSource(
        'http://site.example/play.php?id=123',
        ruleTitle: '未知站点',
      );
      expect(plainPhpPage, isNull);

      final htmlPage = await resolveHikerAudioSource(
        'http://site.example/song.html?type=mp3',
        ruleTitle: '枕音',
        detailUrl: 'deepapp://zhenyin-music/detail?id=1&mediaType=audio',
      );
      expect(htmlPage, isNull);
    });

    test('列表循环回归：Duration.zero 不覆盖已知时长，重复 completed 冷却去重', () {
      expect(
        AudioQueueOpsHelper.resolveEffectiveDuration(
          incoming: Duration.zero,
          current: const Duration(seconds: 215),
          trackDuration: const Duration(seconds: 200),
        ),
        const Duration(seconds: 215),
      );
      expect(
        AudioQueueOpsHelper.resolveEffectiveDuration(
          incoming: Duration.zero,
          current: Duration.zero,
          trackDuration: const Duration(seconds: 180),
        ),
        const Duration(seconds: 180),
      );
      expect(
        AudioQueueOpsHelper.resolveEffectiveDuration(
          incoming: const Duration(seconds: 240),
          current: const Duration(seconds: 215),
        ),
        const Duration(seconds: 240),
      );

      expect(
        AudioQueueOpsHelper.shouldAcceptTrackCompletion(
          hasTrack: true,
          requestMatched: true,
          duration: const Duration(seconds: 7),
          position: const Duration(seconds: 7),
          playRequest: 3,
          lastCompletedRequest: -1,
          lastCompletedAtMs: 0,
          nowMs: 10000,
        ),
        isTrue,
      );
      // 同一请求 1200ms 内重复 completed 被拦
      expect(
        AudioQueueOpsHelper.shouldAcceptTrackCompletion(
          hasTrack: true,
          requestMatched: true,
          duration: const Duration(seconds: 7),
          position: const Duration(seconds: 7),
          playRequest: 3,
          lastCompletedRequest: 3,
          lastCompletedAtMs: 10000,
          nowMs: 10500,
        ),
        isFalse,
      );
      // 超过冷却期或切到新请求后放行
      expect(
        AudioQueueOpsHelper.shouldAcceptTrackCompletion(
          hasTrack: true,
          requestMatched: true,
          duration: const Duration(seconds: 7),
          position: const Duration(seconds: 7),
          playRequest: 3,
          lastCompletedRequest: 3,
          lastCompletedAtMs: 10000,
          nowMs: 12000,
        ),
        isTrue,
      );
      expect(
        AudioQueueOpsHelper.shouldAcceptTrackCompletion(
          hasTrack: true,
          requestMatched: true,
          duration: Duration.zero,
          position: const Duration(seconds: 7),
          playRequest: 4,
          lastCompletedRequest: 3,
          lastCompletedAtMs: 10000,
          nowMs: 10100,
        ),
        isTrue,
      );
    });

    testWidgets('AudioStageSeekBar 在总时长未知(00:00)时不将滑块钉在最右侧并显示 --:--', (tester) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      service.seedStateForTest(
        track: const AudioTrack(id: 'unk_dur', title: '未知时长测试', url: 'https://example.com/a.mp3'),
        position: const Duration(seconds: 7),
        duration: Duration.zero,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AudioStageSeekBar(audio: service, focusNode: focusNode),
          ),
        ),
      );

      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value, 0.0);
      expect(slider.onChanged, isNull);
      expect(find.text('00:07'), findsOneWidget);
      expect(find.text('--:--'), findsOneWidget);
      expect(find.text('00:00'), findsNothing);
    });

    test('上下切换与播控闭环：clampSeekTarget / resolvePlaylistIndex / 连按上一曲 / 随机回溯历史', () {
      expect(AudioQueueOpsHelper.clampSeekTarget(const Duration(seconds: -10), const Duration(seconds: 120)), Duration.zero);
      expect(AudioQueueOpsHelper.clampSeekTarget(const Duration(seconds: 999), const Duration(seconds: 120)), const Duration(seconds: 120));
      expect(AudioQueueOpsHelper.clampSeekTarget(const Duration(seconds: 30), Duration.zero), const Duration(seconds: 30));

      const dupList = [
        AudioTrack(id: 'same', title: '曲目A', url: 'https://example.com/a.mp3'),
        AudioTrack(id: 'same', title: '曲目B', url: 'https://example.com/b.mp3'),
      ];
      expect(AudioQueueOpsHelper.resolvePlaylistIndex(dupList, dupList[1], preferredIndex: 1), 1);

      // 播放 >3s 首次点上一曲重播当前曲，2.5s 内再次点上一曲直切上一首
      expect(
        AudioQueueOpsHelper.shouldRestartCurrentOnPrevious(
          position: const Duration(seconds: 15),
          playlistLength: 3,
          hasPlaybackError: false,
          isCompleted: false,
          lastPrevRestartAtMs: 0,
          nowMs: 10000,
        ),
        isTrue,
      );
      expect(
        AudioQueueOpsHelper.shouldRestartCurrentOnPrevious(
          position: const Duration(seconds: 15),
          playlistLength: 3,
          hasPlaybackError: false,
          isCompleted: false,
          lastPrevRestartAtMs: 10000,
          nowMs: 11000,
        ),
        isFalse,
      );
      // 错误态或已播完 EOF 时直接切回上一曲，绝不卡死在当前曲
      expect(
        AudioQueueOpsHelper.shouldRestartCurrentOnPrevious(
          position: const Duration(seconds: 20),
          playlistLength: 3,
          hasPlaybackError: true,
          isCompleted: false,
          lastPrevRestartAtMs: 0,
          nowMs: 10000,
        ),
        isFalse,
      );
      expect(
        AudioQueueOpsHelper.shouldRestartCurrentOnPrevious(
          position: const Duration(seconds: 7),
          playlistLength: 3,
          hasPlaybackError: false,
          isCompleted: true,
          lastPrevRestartAtMs: 0,
          nowMs: 10000,
        ),
        isFalse,
      );

      // 随机模式优先弹出历史栈中的真实上一曲
      final history = [2, 0];
      expect(
        AudioQueueOpsHelper.resolvePreviousTargetIndex(
          length: 4,
          currentIndex: 1,
          loopMode: AudioLoopMode.shuffle,
          historyIndices: history,
        ),
        0,
      );
      expect(
        AudioQueueOpsHelper.resolvePreviousTargetIndex(
          length: 4,
          currentIndex: 0,
          loopMode: AudioLoopMode.shuffle,
          historyIndices: history,
        ),
        2,
      );
      // 顺序/列表循环在索引 0 点上一曲回绕到最后一曲
      expect(
        AudioQueueOpsHelper.resolvePreviousTargetIndex(
          length: 4,
          currentIndex: 0,
          loopMode: AudioLoopMode.listLoop,
          historyIndices: [],
        ),
        3,
      );
    });
  });
}
