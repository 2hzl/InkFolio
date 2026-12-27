import 'package:deepcloud_mobile/core/dsl/dsl_capability_policy.dart';
import 'package:deepcloud_mobile/core/dsl/dsl_episode_play_resolver.dart';
import 'package:deepcloud_mobile/core/player/danmaku_plugin_provider.dart';
import 'package:deepcloud_mobile/core/sync/sync_shortcut_classifier.dart';
import 'package:deepcloud_mobile/core/together/together_models.dart';
import 'package:deepcloud_mobile/core/together/together_room_service.dart';
import 'package:deepcloud_mobile/presentation/dsl/dsl_shell_window_bar.dart';
import 'package:deepcloud_mobile/presentation/theme/cover_ambient_palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() async {
    CoverAmbientPalette.clearCache();
    await TogetherRoomService.instance.resetForTesting();
  });

  testWidgets('DslShellWindowBar renders cleanly on narrow non-desktop viewport without flex crash',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const SizedBox.expand(),
              DslShellWindowBar(
                enableDragBar: true,
                onOpenRuleDrawer: () => tapped = true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.apps_rounded));
    expect(tapped, isTrue);
  });

  testWidgets('TogetherRoomService.updateActiveRuleMedia during build defers notifyListeners safely',
      (tester) async {
    var didTrigger = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: TogetherRoomService.instance,
            builder: (context, _) {
              final title = TogetherRoomService.instance.activeRuleMedia?.title ?? 'none';
              return Builder(
                builder: (_) {
                  if (!didTrigger) {
                    didTrigger = true;
                    TogetherRoomService.instance.updateActiveRuleMedia(
                      const TogetherActiveRuleMedia(
                        title: '测试影片',
                        artist: '测试规则',
                        playUrl: 'https://example.com/a.m3u8',
                        mediaKind: 'VIDEO',
                      ),
                    );
                  }
                  return Text('MEDIA=$title');
                },
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('MEDIA=测试影片'), findsOneWidget);
  });

  test('DanmakuPluginProvider skips VOD auto-match for live streams', () async {
    expect(
      DanmakuPluginProvider.isLiveStreamCandidate('http://x1.example.com/live/12345.flv#isVideo=true#'),
      isTrue,
    );
    expect(
      DanmakuPluginProvider.isLiveStreamCandidate('rtmp://live.example.com/app/stream'),
      isTrue,
    );
    expect(
      DanmakuPluginProvider.isLiveStreamCandidate(
        'https://cdn.example.com/live/index.m3u8',
      ),
      isTrue,
    );
    expect(
      DanmakuPluginProvider.isLiveStreamCandidate(
        'https://cdn.example.com/vod/ep1.m3u8',
        extra: const {'isLive': true},
      ),
      isTrue,
    );
    expect(
      DanmakuPluginProvider.isLiveStreamCandidate('https://cdn.example.com/vod/ep1.m3u8'),
      isFalse,
    );
    expect(
      DanmakuPluginProvider.isLiveStreamCandidate('https://cdn.example.com/live/ep1.mp4'),
      isFalse,
    );

    final res = await DanmakuPluginProvider.instance.loadDanmaku(
      videoUrl: 'http://x1.example.com/live/12345.flv#isVideo=true#',
      seriesTitle: '测试主播',
      bypassLocalCache: true,
    );
    expect(res, isNull);
  });

  test('SyncShortcutClassifier merges string-encoded timestamps and progress safely', () {
    final merged = SyncShortcutClassifier.mergeRecentHistory(
      const [
        {
          'id': 'h1',
          'ruleTitle': '示例源',
          'title': '凡人修仙传',
          'detailUrl': 'https://example.com/1',
          'progressMs': '12000',
          'durationMs': '60000',
          'updatedAt': '1735200000000',
        },
      ],
      const [
        {
          'id': 'h1',
          'ruleTitle': '示例源',
          'title': '凡人修仙传',
          'detailUrl': 'https://example.com/1',
          'progressMs': '24000',
          'durationMs': '60000',
          'updatedAt': '1735200005000',
        },
      ],
    );
    expect(merged.length, 1);
    expect(merged.first['progressMs'], 24000);
    expect(merged.first['updatedAt'], 1735200005000);
  });

  test('DslEpisodePlayResolver exposes silentTrusted capability policy scope safely', () async {
    expect(
      DslEpisodePlayResolver.needsDslResolution('https://pan.quark.cn/s/abc123', pageParams: null),
      isTrue,
    );
    final policy = DslCapabilityPolicy.silentTrusted();
    expect(policy.silentTrusted, isTrue);
  });

  test('CoverAmbientPalette returns null safely on invalid URL scheme', () async {
    final accent = await CoverAmbientPalette.resolveAccent(
      imageUrl: 'not-a-valid-url',
      brightness: Brightness.dark,
    );
    expect(accent, isNull);
  });
}
