import 'package:deepcloud_mobile/core/kernel/contribution_models.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_registry.dart';
import 'package:deepcloud_mobile/core/kernel/slot_mount_models.dart';
import 'package:deepcloud_mobile/core/kernel/slot_shortcut_codec.dart';
import 'package:deepcloud_mobile/presentation/kernel/browser_slot_hosts.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_appearance_dialog.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_icon_view.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_management_domains.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_management_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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

  group('SlotShortcutCodec 编解码与安全护卫', () {
    test('规范化组合键并识别非法输入', () {
      expect(SlotShortcutCodec.normalize('ctrl + shift + d'), 'Ctrl+Shift+D');
      expect(SlotShortcutCodec.normalize('cmd+k'), 'Meta+K');
      expect(SlotShortcutCodec.normalize('alt + 1'), 'Alt+1');
      expect(SlotShortcutCodec.normalize('f12'), 'F12');
      expect(SlotShortcutCodec.normalize('esc'), 'Escape');
      expect(SlotShortcutCodec.normalize('Ctrl+'), isNull);
      expect(SlotShortcutCodec.normalize('UnknownKey'), isNull);
    });

    test('无修饰普通单键在输入框聚焦时让位，F键与组合键保持可用', () {
      expect(SlotShortcutCodec.requiresNonEditableFocus('D'), isTrue);
      expect(SlotShortcutCodec.requiresNonEditableFocus('1'), isTrue);
      expect(SlotShortcutCodec.requiresNonEditableFocus('F12'), isFalse);
      expect(SlotShortcutCodec.requiresNonEditableFocus('Ctrl+Shift+D'), isFalse);
      expect(SlotShortcutCodec.requiresNonEditableFocus('Alt+1'), isFalse);
      expect(SlotShortcutCodec.isBrowserReserved('Ctrl+T'), isTrue);
      expect(SlotShortcutCodec.isBrowserReserved('Ctrl+Shift+D'), isFalse);
      expect(SlotShortcutCodec.formatWithShortcut('WASM 调试器', 'ctrl+shift+d'), 'WASM 调试器 (Ctrl+Shift+D)');
    });
  });

  group('SlotAndExtensionRegistry 图标覆盖与快捷键持久化', () {
    test('图标与快捷键支持覆盖、冲突检测、默认 F12 改绑与装配快照往返', () {
      final ext = ContributionRegistry.instance.extensions;
      ext.registerBundle(const ContributionBundle(
        providerId: 'demo',
        slots: [
          ContributedSlotDescriptor(
            id: 's1',
            providerId: 'demo',
            slot: 'browser.toolbar',
            label: '调试器',
            icon: 'bug_report',
          ),
          ContributedSlotDescriptor(
            id: 's2',
            providerId: 'demo',
            slot: 'sidebar.panel',
            label: '工具栏',
            icon: 'tune',
          ),
        ],
      ));

      final s1 = ext.allRegisteredSlots.first;
      expect(ext.effectiveIconOf(s1), 'bug_report');
      expect(ext.effectiveBrowserDevToolsShortcut(), 'F12');

      ext.setSlotIconOverride('demo::s1', 'emoji:🛠️');
      ext.setSlotShortcut('demo::s1', 'Ctrl+Shift+I');
      ext.setSlotShortcut(SlotShortcutCodec.browserDevToolsKey, 'Ctrl+Shift+D');

      expect(ext.effectiveIconOf(s1), 'emoji:🛠️');
      expect(ext.findShortcutConflict('Ctrl+Shift+D', excludeKey: 'demo::s2'), SlotShortcutCodec.browserDevToolsKey);
      expect(ext.findShortcutConflict('Ctrl+Shift+I', excludeKey: 'demo::s2'), 'demo::s1');
      expect(ext.findShortcutConflict('F12'), isNull);

      final exported = ext.exportAssembly();
      ext.clearAllForTest();
      ext.importAssembly(exported);
      expect(ext.effectiveBrowserDevToolsShortcut(), 'Ctrl+Shift+D');
      expect(ext.effectiveShortcutOf('demo::s1'), 'Ctrl+Shift+I');
      expect(ext.slotIconOverrides['demo::s1'], 'emoji:🛠️');

      // 清空默认浏览器调试键表示禁用（不会回弹到 F12）
      ext.setSlotShortcut(SlotShortcutCodec.browserDevToolsKey, '');
      expect(ext.effectiveBrowserDevToolsShortcut(), isNull);
    });
  });

  group('SlotIconView 与浏览器动态快捷键派发', () {
    testWidgets('SlotIconView 渲染预置图标、Emoji 与未知键兜底', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              SlotIconView(icon: 'terminal'),
              SlotIconView(icon: 'emoji:🐞'),
              SlotIconView(icon: 'unknown_icon_xyz'),
            ],
          ),
        ),
      ));
      expect(find.byIcon(Icons.terminal_rounded), findsOneWidget);
      expect(find.text('🐞'), findsOneWidget);
      expect(find.byIcon(Icons.extension_outlined), findsOneWidget);
    });

    testWidgets('BrowserResizableSlotLayout 按自定义快捷键触发对应插槽且旧 F12 失效', (tester) async {
      final ext = ContributionRegistry.instance.extensions;
      ext.setUserMounts(const [
        ContributedSlotDescriptor(
          id: 'dbg',
          providerId: 'demo',
          slot: 'browser.toolbar',
          label: '调试器',
          icon: 'emoji:🐞',
          carrier: 'webBundle',
        ),
      ]);
      ext.setSlotShortcut(SlotShortcutCodec.browserDevToolsKey, 'F10');
      ext.setSlotShortcut('demo::dbg', 'F9');

      var defaultToggled = 0;
      ContributedSlotDescriptor? specificToggled;
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BrowserResizableSlotLayout(
            browserBody: const Text('MainWeb'),
            activeSlot: null,
            currentUrl: 'https://example.com',
            currentTitle: 'Demo',
            onCloseSlot: () {},
            onShortcutToggle: () => defaultToggled++,
            onToggleSpecificSlot: (d) => specificToggled = d,
          ),
        ),
      ));

      await tester.sendKeyEvent(LogicalKeyboardKey.f12);
      expect(defaultToggled, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      expect(defaultToggled, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      expect(specificToggled?.uniqueKey, 'demo::dbg');
    });

    testWidgets('SlotManagementPage 展示浏览器调试键按钮、自定义按钮与快捷键徽章', (tester) async {
      final ext = ContributionRegistry.instance.extensions;
      ext.registerBundle(const ContributionBundle(
        providerId: 'demo',
        slots: [
          ContributedSlotDescriptor(
            id: 'dbg',
            providerId: 'demo',
            slot: 'browser.toolbar',
            label: 'WASM 调试器',
            icon: 'bug_report',
          ),
        ],
      ));
      ext.setSlotShortcut('demo::dbg', 'F9');

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(
        home: SlotManagementPage(initialDomain: SlotManageDomain.browser),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('browser_devtools_shortcut_chip')), findsOneWidget);
      expect(find.text('F9'), findsOneWidget);
      expect(find.byKey(const ValueKey('slot_customize_btn_demo::dbg')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('slot_customize_btn_demo::dbg')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('slot_icon_preset_terminal')));
      await tester.tap(find.text('F10'));
      await tester.tap(find.byKey(const ValueKey('slot_appearance_save_btn')));
      await tester.pumpAndSettle();

      expect(ext.slotIconOverrides['demo::dbg'], 'terminal');
      expect(ext.effectiveShortcutOf('demo::dbg'), 'F10');
      expect(find.text('F10'), findsOneWidget);

      // 打开全局浏览器调试键对话框并确认可渲染
      await tester.tap(find.byKey(const ValueKey('browser_devtools_shortcut_chip')));
      await tester.pumpAndSettle();
      expect(find.text('浏览器调试快捷键'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('浏览器调试快捷键'), findsNothing);
    });
  });

  testWidgets('showSlotAppearanceDialog 支持清空快捷键并恢复默认图标', (tester) async {
    const desc = ContributedSlotDescriptor(
      id: 'd1',
      providerId: 'demo',
      slot: 'sidebar.panel',
      label: '测试面板',
      icon: 'tune',
    );
    final ext = ContributionRegistry.instance.extensions;
    ext.registerBundle(const ContributionBundle(providerId: 'demo', slots: [desc]));
    ext.setSlotIconOverride('demo::d1', 'star');
    ext.setSlotShortcut('demo::d1', 'F9');

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => ElevatedButton(
            onPressed: () => showSlotAppearanceDialog(ctx, desc),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认图标'));
    await tester.tap(find.byKey(const ValueKey('slot_shortcut_clear_btn')));
    await tester.tap(find.byKey(const ValueKey('slot_appearance_save_btn')));
    await tester.pumpAndSettle();

    expect(ext.hasIconOverride('demo::d1'), isFalse);
    expect(ext.effectiveShortcutOf('demo::d1'), isNull);
  });
}
