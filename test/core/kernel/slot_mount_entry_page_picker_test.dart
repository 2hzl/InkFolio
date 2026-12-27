import 'dart:convert';
import 'package:deepcloud_mobile/core/kernel/contribution_registry.dart';
import 'package:deepcloud_mobile/core/kernel/custom_slot_models.dart';
import 'package:deepcloud_mobile/core/kernel/slot_mount_models.dart';
import 'package:deepcloud_mobile/domain/models/rule.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_management_domains.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

HikerRule _multiPageDeepApp() {
  final doc = {
    'kind': 'DeepApp',
    'app': {'id': 'demo-multi', 'name': '多页示例', 'entryPage': 'home'},
    'pages': {
      'home': {'title': '主页'},
      'overlay_card': {'title': '悬浮层页面'},
      'stats': {'title': ''},
    },
  };
  return HikerRule(
    id: 'deepapp_demo-multi',
    title: '多页示例',
    url: 'deepapp://demo-multi',
    type: 'deep_app',
    sourceJson: jsonEncode(doc),
  );
}

void main() {
  setUp(() {
    ContributionRegistry.instance.resetAllForTest();
    UserCustomSlotStore.instance.resetForTest();
    UserSlotMountStore.instance.resetForTest();
    UserSlotMountStore.instance.markLoadedForTest();
  });

  test('extractDeepAppPageOptions 正确解析多页与异常回退', () {
    final res = extractDeepAppPageOptions(_multiPageDeepApp());
    expect(res.defaultPage, 'home');
    expect(res.pages.map((p) => p.id).toList(), ['home', 'overlay_card', 'stats']);
    expect(res.pages[1].title, '悬浮层页面');

    final broken = HikerRule(
      id: 'bad',
      title: '坏规则',
      url: 'deepapp://bad',
      type: 'deep_app',
      sourceJson: '{invalid-json',
    );
    final fallback = extractDeepAppPageOptions(broken);
    expect(fallback.defaultPage, 'home');
    expect(fallback.pages, isEmpty);
  });

  testWidgets('手动挂载多页 DSL 小程序支持选择自定义子页面并自定义名称', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final rule = _multiPageDeepApp();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showMountRuleToSlotDialog(
                context,
                domain: SlotManageDomain.videoPlayer,
                presetSlotId: 'player.overlay',
                presetMediaType: 'video',
                lockSlot: true,
                rulesOverride: [rule],
              ),
              child: const Text('打开挂载'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开挂载'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('mount_dialog_page_dropdown')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mount_dialog_page_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('悬浮层页面 (overlay_card)').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('mount_dialog_label_input')),
      '我的视频浮层',
    );
    await tester.tap(find.byKey(const ValueKey('mount_dialog_confirm_btn')));
    await tester.pumpAndSettle();

    final mounts = UserSlotMountStore.instance.mounts;
    expect(mounts, hasLength(1));
    expect(mounts.single.slot, 'player.overlay');
    expect(mounts.single.carrier, SlotCarrier.dsl);
    expect(mounts.single.label, '我的视频浮层');
    expect(mounts.single.target['entryPage'], 'overlay_card');
    expect(mounts.single.when, "mediaType == 'video'");
  });
}
