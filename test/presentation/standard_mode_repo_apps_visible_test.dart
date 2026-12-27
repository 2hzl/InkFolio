import 'dart:convert';
import 'package:deepcloud_mobile/core/toolkits/capability_base_registry.dart';
import 'package:deepcloud_mobile/domain/models/rule.dart';
import 'package:deepcloud_mobile/presentation/components/hiker_accordion_sidebar.dart';
import 'package:deepcloud_mobile/presentation/components/sidebar_apps_tabbed_pane.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => CapabilityBaseRegistry.instance.resetForTesting());
  tearDown(() => CapabilityBaseRegistry.instance.resetForTesting());

  test('仅声明 sidebar.panel 的 deep_app 不再被自动判定为隐藏能力底座', () {
    final rule = HikerRule(
      id: 'tool:demo-sidebar-app',
      title: '演示侧栏应用',
      url: 'deepapp://demo-sidebar-app',
      type: 'deep_app',
      sourceJson: jsonEncode({
        'dslVersion': 2,
        'app': {'id': 'demo-sidebar-app', 'name': '演示侧栏应用'},
        'contributes': {
          'slots': [
            {'slot': 'sidebar.panel', 'entryPage': 'home', 'label': '演示'},
          ],
        },
      }),
    );
    expect(CapabilityBaseRegistry.instance.isHiddenCapabilityRule(rule), isFalse);
  });

  testWidgets('未开开发者模式下，已登记能力底座的仓库小程序仍在侧边栏「应用」中可见', (tester) async {
    final browserRule = HikerRule(
      id: 'deepapp_browser-workbench-v3',
      title: '墨海浏览器',
      url: 'deepapp://browser-workbench-v3',
      type: 'deep_app',
      sourceJson: jsonEncode({
        'dslVersion': 2,
        'capabilityBase': true,
        'app': {'id': 'browser-workbench-v3', 'name': '墨海浏览器'},
      }),
    );
    CapabilityBaseRegistry.instance.bindPersistenceForTesting(
      read: (_) async => null,
      write: (_, __) async {},
    );
    await CapabilityBaseRegistry.instance.registerRule(
      browserRule,
      extraRoles: const ['browser-provider'],
      source: 'market',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 560,
            height: 760,
            child: HikerAccordionSidebar(
              rules: [browserRule],
              currentRule: null,
              onSelectRule: (_) {},
              onRefreshRules: () {},
              onOpenImport: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(find.text('墨海浏览器'), findsOneWidget);

    final tabbed = tester.widget<SidebarAppsTabbedPane>(find.byType(SidebarAppsTabbedPane));
    expect(tabbed.showAllMarketRules, isTrue);
  });
}
