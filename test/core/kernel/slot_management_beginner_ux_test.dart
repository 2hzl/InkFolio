import 'package:deepcloud_mobile/core/kernel/contribution_models.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_registry.dart';
import 'package:deepcloud_mobile/core/kernel/custom_slot_models.dart';
import 'package:deepcloud_mobile/core/kernel/slot_mount_models.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_management_domains.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_management_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    ContributionRegistry.instance.resetAllForTest();
    UserCustomSlotStore.instance.resetForTest();
    UserSlotMountStore.instance.resetForTest();
  });

  testWidgets('默认精简模式隐藏技术标签与空预留插槽，开启开发者详情后完整展示', (tester) async {
    ContributionRegistry.instance.extensions.registerBundle(
      const ContributionBundle(
        providerId: 'demo-player-addon',
        slots: [
          ContributedSlotDescriptor(
            id: 'v_overlay',
            providerId: 'demo-player-addon',
            slot: 'player.overlay',
            label: '观影浮层',
            when: "mediaType == 'video'",
          ),
        ],
      ),
    );

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const MaterialApp(
      home: SlotManagementPage(initialDomain: SlotManageDomain.videoPlayer),
    ));
    await tester.pumpAndSettle();

    // 精简视图：已挂载项直达，无技术徽章堆砌与裸露 providerId
    expect(find.text('观影浮层'), findsOneWidget);
    expect(find.text('规则自带 · 仅视频'), findsOneWidget);
    expect(find.text('规则声明'), findsNothing);
    expect(find.textContaining('来源：demo-player-addon'), findsNothing);

    // 其余 7 个空插槽默认折叠收纳
    expect(find.text('未使用的预留位置（7 个）'), findsOneWidget);
    expect(find.text('底部预留插槽 1'), findsNothing);

    // 展开空预留插槽后可见并支持挂载
    await tester.tap(find.byKey(const ValueKey('slot_unused_toggle_videoPlayer')));
    await tester.pumpAndSettle();
    expect(find.text('底部预留插槽 1'), findsOneWidget);

    // 开启「开发者详情」后显示完整技术徽章与来源 ID
    await tester.tap(find.byKey(const ValueKey('slot_page_dev_details_chip')));
    await tester.pumpAndSettle();
    expect(find.text('规则声明'), findsOneWidget);
    expect(find.textContaining('来源：demo-player-addon'), findsOneWidget);

    // 打开新手说明弹窗
    await tester.tap(find.byKey(const ValueKey('slot_page_help_btn')));
    await tester.pumpAndSettle();
    expect(find.text('什么是插槽？'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text('什么是插槽？'), findsNothing);
  });
}
