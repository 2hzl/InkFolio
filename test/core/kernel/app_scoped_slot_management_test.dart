import 'package:deepcloud_mobile/core/kernel/app_slot_host_scanner.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_models.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_registry.dart';
import 'package:deepcloud_mobile/core/kernel/slot_mount_models.dart';
import 'package:deepcloud_mobile/domain/dsl/deep_page_models.dart';
import 'package:deepcloud_mobile/presentation/kernel/app_scoped_slot_pane.dart';
import 'package:deepcloud_mobile/presentation/kernel/dsl_extension_slot_widget.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_management_domains.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_management_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DeepAppPackage _sampleApp() => const DeepAppPackage(
      id: 'slot-demo-app',
      name: '插槽演示主控台',
      version: 1,
      entryPage: 'home',
      components: {
        'panelBox': CompositeComponentDef(
          name: 'panelBox',
          root: DeepNodeDefinition(
            id: 'comp_slot',
            type: 'ExtensionSlot',
            props: {'slot': 'comp_panel', 'layout': 'row'},
          ),
        ),
      },
      pages: {
        'home': DeepPageDefinition(
          title: '主页',
          root: DeepNodeDefinition(
            id: 'root',
            type: 'Column',
            children: [
              DeepNodeDefinition(
                id: 's_app',
                type: 'ExtensionSlot',
                props: {'slot': 'demo_panel', 'layout': 'column', 'emptyFallback': 'placeholder'},
              ),
              DeepNodeDefinition(
                id: 's_dup',
                type: 'ExtensionSlot',
                props: {'slot': 'app:slot-demo-app.demo_panel'},
              ),
              DeepNodeDefinition(
                id: 's_host',
                type: 'ExtensionSlot',
                props: {'slot': 'player.overlay', 'scope': 'host'},
              ),
              DeepNodeDefinition(
                id: 's_custom',
                type: 'ExtensionSlot',
                props: {'slot': 'custom.shared_card'},
              ),
            ],
          ),
        ),
      },
    );

void main() {
  setUp(() {
    ContributionRegistry.instance.extensions.clearAllForTest();
    UserSlotMountStore.instance
      ..resetForTest()
      ..markLoadedForTest();
  });

  tearDown(() {
    ContributionRegistry.instance.extensions.clearAllForTest();
    UserSlotMountStore.instance
      ..resetForTest()
      ..markLoadedForTest();
  });

  test('scanDeclaredAppSlots 扫描页面与组件内 ExtensionSlot 并排除 host/custom', () {
    final pkg = _sampleApp();
    final scanned = scanDeclaredAppSlots(pkg);
    expect(
      scanned.map((e) => e.slotId).toList(),
      ['app:slot-demo-app.demo_panel', 'app:slot-demo-app.comp_panel'],
    );
    expect(scanned.first.appName, '插槽演示主控台');
    expect(scanned.first.description, contains('页面「home」'));
    expect(scanned.last.description, contains('组件「panelBox」'));

    final bundle = ContributionBundle.fromDeepApp(pkg);
    final ext = ContributionRegistry.instance.extensions;
    ext.registerBundle(bundle);
    expect(ext.declaredAppSlots.length, 2);

    ext.unregisterByProvider('slot-demo-app');
    expect(ext.declaredAppSlots, isEmpty);
  });

  test('collectAppScopedSlotGroups 合并空声明插槽与外部引用 app:* 插槽', () {
    final groups = collectAppScopedSlotGroups(
      declared: scanDeclaredAppSlots(_sampleApp()),
      allSlots: const [
        ContributedSlotDescriptor(
          id: 'ext_1',
          providerId: 'other-plugin',
          slot: 'app:other-host.extra_area',
          label: '外部插件卡片',
          carrier: 'dsl',
        ),
      ],
    );
    expect(groups.keys.toSet(), {'slot-demo-app', 'other-host'});
    expect(groups['slot-demo-app']!.defs.length, 2);
    expect(groups['other-host']!.defs.single.id, 'app:other-host.extra_area');
  });

  testWidgets('SlotManagementPage 小程序页签展示空声明与已挂载插件', (tester) async {
    final ext = ContributionRegistry.instance.extensions;
    ext.registerBundle(ContributionBundle.fromDeepApp(_sampleApp()));
    ext.registerBundle(const ContributionBundle(
      providerId: 'plugin-card',
      slots: [
        ContributedSlotDescriptor(
          id: 'card_1',
          providerId: 'plugin-card',
          slot: 'app:slot-demo-app.demo_panel',
          label: 'DSL 双向卡片',
          carrier: 'dsl',
          source: 'author',
        ),
      ],
    ));

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const MaterialApp(
      home: SlotManagementPage(
        initialDomain: SlotManageDomain.apps,
        focusSlotId: 'app:slot-demo-app.demo_panel',
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('小程序'), findsOneWidget);
    expect(find.byKey(const ValueKey('app_slot_card_app:slot-demo-app.demo_panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('app_slot_card_app:slot-demo-app.comp_panel')), findsOneWidget);
    expect(find.text('DSL 双向卡片'), findsOneWidget);
    expect(find.byKey(const ValueKey('mount_app_slot_app:slot-demo-app.comp_panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('copy_app_slot_snippet_app:slot-demo-app.demo_panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('slot_customize_btn_plugin-card::card_1')), findsOneWidget);
  });

  testWidgets('ExtensionSlot 占位按钮直达「小程序」页签并显示对应槽位', (tester) async {
    ContributionRegistry.instance.extensions
        .registerBundle(ContributionBundle.fromDeepApp(_sampleApp()));

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: DslExtensionSlotWidget(
          hostAppId: 'slot-demo-app',
          props: {'slot': 'demo_panel', 'emptyFallback': 'placeholder'},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('添加扩展插槽'));
    await tester.pumpAndSettle();

    expect(find.byType(SlotManagementPage), findsOneWidget);
    expect(find.byKey(const ValueKey('app_slot_card_app:slot-demo-app.demo_panel')), findsOneWidget);
  });
}
