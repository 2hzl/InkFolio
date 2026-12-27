import 'package:deepcloud_mobile/core/kernel/contribution_models.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_registry.dart';
import 'package:deepcloud_mobile/core/kernel/custom_slot_models.dart';
import 'package:deepcloud_mobile/core/kernel/slot_mount_models.dart';
import 'package:deepcloud_mobile/core/kernel/web_bundle_permission_store.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_management_domains.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_management_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    ContributionRegistry.instance.extensions.clearAllForTest();
    UserSlotMountStore.instance
      ..resetForTest()
      ..markLoadedForTest();
    UserCustomSlotStore.instance.resetForTest();
    WebBundlePermissionStore.instance.configureForTest(
      read: (_) async => null,
      write: (_, __) async {},
    );
  });

  tearDown(() {
    ContributionRegistry.instance.extensions.clearAllForTest();
    UserSlotMountStore.instance
      ..resetForTest()
      ..markLoadedForTest();
    UserCustomSlotStore.instance.resetForTest();
  });

  test('filterDomainSlotEntries separates video vs audio vs shared slots cleanly', () {
    const slots = [
      ContributedSlotDescriptor(
        id: 'videoOnly',
        providerId: 'p1',
        slot: 'player.controlBar',
        label: '仅视频',
        when: "mediaType == 'video'",
      ),
      ContributedSlotDescriptor(
        id: 'audioOnly',
        providerId: 'p2',
        slot: 'player.overlay',
        label: '仅音频',
        when: "mediaType == 'audio'",
      ),
      ContributedSlotDescriptor(
        id: 'shared',
        providerId: 'p3',
        slot: 'player.overlay',
        label: '音视频通用',
        when: "mediaType == 'video' || mediaType == 'audio'",
      ),
    ];

    final videoOverlayMeta = kSlotDomainDefinitions[SlotManageDomain.videoPlayer]!
        .firstWhere((m) => m.id == 'player.overlay');
    final audioOverlayMeta = kSlotDomainDefinitions[SlotManageDomain.audioPlayer]!
        .firstWhere((m) => m.id == 'player.overlay');
    final videoBarMeta = kSlotDomainDefinitions[SlotManageDomain.videoPlayer]!
        .firstWhere((m) => m.id == 'player.controlBar');

    expect(filterDomainSlotEntries(slots, videoBarMeta).map((e) => e.id).toList(), ['videoOnly']);
    expect(filterDomainSlotEntries(slots, videoOverlayMeta).map((e) => e.id).toList(), ['shared']);
    expect(filterDomainSlotEntries(slots, audioOverlayMeta).map((e) => e.id).toList(), ['audioOnly', 'shared']);

    final homeDefs = kSlotDomainDefinitions[SlotManageDomain.home]!;
    expect(homeDefs.map((d) => d.id).toList(), ['home.surface']);

    final sidebarDefs = kSlotDomainDefinitions[SlotManageDomain.sidebar]!;
    expect(sidebarDefs.length, 1);
    expect(sidebarDefs.first.label, '侧边栏扩展');
    const sidebarSlots = [
      ContributedSlotDescriptor(id: 'p1', providerId: 'a', slot: 'sidebar.panel', label: 'P1'),
      ContributedSlotDescriptor(id: 'n1', providerId: 'b', slot: 'sidebar.nav', label: 'N1'),
    ];
    expect(
      filterDomainSlotEntries(sidebarSlots, sidebarDefs.first).map((e) => e.uniqueKey).toList(),
      ['a::p1', 'b::n1'],
    );
  });

  testWidgets('SlotManagementPage cleans shells, supports DSL copy, and revokes WebBundle permissions',
      (tester) async {
    UserCustomSlotStore.instance.seedForTest(const [
      CustomSlotDefinition(
        id: 'custom.demo_card',
        label: '自定义卡片',
        domain: CustomSlotDomainKey.home,
      ),
    ]);
    await WebBundlePermissionStore.instance.recordDecision(
      providerId: 'bundle-demo',
      granted: const ['net.request'],
      denied: const [],
    );

    ContributionRegistry.instance.extensions.registerBundle(
      const ContributionBundle(
        providerId: 'demo-app',
        slots: [
          ContributedSlotDescriptor(
            id: 'side_ext',
            providerId: 'demo-app',
            slot: 'sidebar.panel',
            label: '示例侧栏扩展',
            source: 'author',
          ),
          ContributedSlotDescriptor(
            id: 'bundle_home',
            providerId: 'bundle-demo',
            slot: 'custom.demo_card',
            label: '编译卡片包',
            carrier: 'webBundle',
            source: 'bundle',
            permissions: ['player.read', 'net.request'],
          ),
          ContributedSlotDescriptor(
            id: 'video_ov',
            providerId: 'demo-app',
            slot: 'player.overlay',
            label: '视频专属浮层',
            when: "mediaType == 'video'",
            source: 'author',
          ),
          ContributedSlotDescriptor(
            id: 'audio_ov',
            providerId: 'demo-app',
            slot: 'player.overlay',
            label: '音频专属浮层',
            when: "mediaType == 'audio'",
            source: 'author',
          ),
        ],
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: SlotManagementPage()));
    await tester.pumpAndSettle();

    // Unmounted home.widgets & home.quickActions shells are removed from UI definitions
    expect(find.textContaining('home.widgets'), findsNothing);
    expect(find.textContaining('home.quickActions'), findsNothing);
    expect(find.text('自定义卡片（自定义）  ·  custom.demo_card'), findsOneWidget);
    expect(find.byKey(const ValueKey('copy_custom_slot_dsl_custom.demo_card')), findsOneWidget);
    expect(find.text('编译卡片包'), findsOneWidget);

    // WebBundle permission inspection & revoke
    await tester.tap(find.byKey(const ValueKey('slot_bundle_perms_bundle-demo')));
    await tester.pumpAndSettle();
    expect(find.text('已授权'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('revoke_bundle_perms_bundle-demo')));
    await tester.pumpAndSettle();
    expect(WebBundlePermissionStore.instance.recordOf('bundle-demo').granted, isEmpty);

    // Switch to 侧边栏 tab and toggle author slot
    await tester.tap(find.text('侧边栏'));
    await tester.pumpAndSettle();
    expect(find.text('示例侧栏扩展'), findsOneWidget);
    expect(find.byType(Switch), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(ContributionRegistry.instance.extensions.isSlotEnabled('demo-app::side_ext'), isFalse);

    // Switch to 视频播放器 tab
    await tester.tap(find.text('视频播放器'));
    await tester.pumpAndSettle();
    expect(find.text('视频专属浮层'), findsOneWidget);
    expect(find.text('音频专属浮层'), findsNothing);

    // Switch to 音频播放器 tab
    await tester.tap(find.text('音频播放器'));
    await tester.pumpAndSettle();
    expect(find.text('音频专属浮层'), findsOneWidget);
    expect(find.text('视频专属浮层'), findsNothing);

    // Switch to 媒体管线 tab -> read-only status (no mount or custom-create buttons)
    await tester.tap(find.text('媒体管线'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('slot_page_mount_rule_btn')), findsNothing);
    expect(find.byKey(const ValueKey('slot_page_create_custom_btn')), findsNothing);
    expect(find.text('挂载'), findsNothing);
    expect(
      find.text('仅展示已通过规则声明的流变换算子；请于规则或 URL 中使用 #pipe=<id> 显式启用'),
      findsNWidgets(2),
    );
  });
}
