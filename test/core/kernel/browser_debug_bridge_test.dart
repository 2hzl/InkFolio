import 'package:deepcloud_mobile/core/kernel/browser_debug_bridge.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_models.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_registry.dart';
import 'package:deepcloud_mobile/core/kernel/custom_slot_models.dart';
import 'package:deepcloud_mobile/core/kernel/web_bundle_bridge_dispatcher.dart';
import 'package:deepcloud_mobile/core/kernel/web_bundle_manifest.dart';
import 'package:deepcloud_mobile/core/kernel/web_bundle_permission_store.dart';
import 'package:deepcloud_mobile/presentation/kernel/browser_slot_hosts.dart';
import 'package:deepcloud_mobile/presentation/kernel/slot_management_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final bridge = BrowserDebugBridge.instance;

  setUp(() {
    bridge.resetForTest();
    ContributionRegistry.instance.extensions.clearAllForTest();
    UserCustomSlotStore.instance.seedForTest(const []);
  });

  tearDown(() {
    bridge.resetForTest();
    ContributionRegistry.instance.extensions.clearAllForTest();
    UserCustomSlotStore.instance.seedForTest(const []);
  });

  group('BrowserDebugBridge 权限与脱敏', () {
    test('browser.debug 登记在清单白名单与敏感权限列表', () {
      expect(WebBundleManifest.allowedPermissions.contains('browser.debug'), isTrue);
      expect(WebBundlePermissionStore.sensitivePermissions.contains('browser.debug'), isTrue);
      expect(WebBundlePermissionStore.permissionLabels['browser.debug'], isNotEmpty);
    });

    test('未授权 browser.debug 时 fail-closed 拒绝所有调试动作', () async {
      for (final action in ['getState', 'setCapture', 'getConsole', 'getNetwork', 'eval', 'clear']) {
        final res = await bridge.dispatchBridgeAction(
          action,
          const {'enabled': true, 'code': '1+1'},
          grantedPermissions: const ['host.toast'],
        );
        expect(res['ok'], isFalse, reason: '$action should fail closed');
        expect('${res['message']}', contains('browser.debug'));
      }
    });

    test('敏感请求头与响应头一律脱敏为 [REDACTED]', () {
      final sanitized = BrowserDebugBridge.sanitizeHeaders({
        'Cookie': 'sid=secret',
        'Set-Cookie': 'token=abc',
        'Authorization': 'Bearer xyz',
        'Proxy-Authorization': 'Basic 123',
        'X-Auth-Token': 't1',
        'X-Api-Key': 'k1',
        'Accept': 'application/json',
      });
      expect(sanitized['Cookie'], '[REDACTED]');
      expect(sanitized['Set-Cookie'], '[REDACTED]');
      expect(sanitized['Authorization'], '[REDACTED]');
      expect(sanitized['Proxy-Authorization'], '[REDACTED]');
      expect(sanitized['X-Auth-Token'], '[REDACTED]');
      expect(sanitized['X-Api-Key'], '[REDACTED]');
      expect(sanitized['Accept'], 'application/json');
    });

    test('环形缓冲上限 300 条并支持 sinceId 增量游标', () {
      for (var i = 1; i <= 320; i++) {
        bridge.recordConsole(level: 'log', message: 'msg-$i');
        bridge.recordNetwork(url: 'https://example.com/$i', method: 'GET', status: 200);
      }
      expect(bridge.consoleCount, BrowserDebugBridge.maxEntries);
      expect(bridge.networkCount, BrowserDebugBridge.maxEntries);

      final allCon = bridge.getConsoleLogs(limit: 300);
      expect(allCon.first['id'], 21);
      expect(allCon.last['id'], 320);

      final incNet = bridge.getNetworkRequests(sinceId: 318);
      expect(incNet.map((e) => e['id']).toList(), [319, 320]);

      bridge.clear(scope: 'console');
      expect(bridge.consoleCount, 0);
      expect(bridge.networkCount, 300);
    });

    test('evalInActiveTab 校验未挂载/超限/正常求值/异常回传', () async {
      final unattached = await bridge.evalInActiveTab('document.title');
      expect(unattached['ok'], isFalse);

      final tooBig = await bridge.evalInActiveTab('a' * (BrowserDebugBridge.maxEvalBytes + 10));
      expect(tooBig['ok'], isFalse);
      expect('${tooBig['message']}', contains('8KB'));

      String? injected;
      final token = bridge.attachTab(
        url: 'https://example.com',
        title: 'Demo',
        evalJs: (code) async => code.contains('boom')
            ? '{"ok":false,"error":"ReferenceError: boom"}'
            : '{"ok":true,"value":"Demo"}',
        injectHook: (js) async => injected = js,
      );

      await bridge.setCaptureEnabled(true);
      expect(injected, contains('__mohaiDbgHooked'));

      final okRes = await bridge.evalInActiveTab('document.title');
      expect(okRes['ok'], isTrue);
      expect((okRes['data'] as Map)['value'], 'Demo');

      final errRes = await bridge.evalInActiveTab('boom()');
      expect(errRes['ok'], isFalse);
      expect('${errRes['message']}', contains('ReferenceError'));

      bridge.detachTab(token);
      expect(bridge.isAttached, isFalse);
    });

    test('WebBundleBridgeDispatcher 路由 browser.* 并强制校验权限', () async {
      final denied = WebBundleBridgeDispatcher(
        providerId: 'demo.wasm',
        permissions: const [],
        browserDebugHandler: (action, payload) =>
            bridge.dispatchBridgeAction(action, payload, grantedPermissions: const []),
      );
      expect((await denied.dispatch('browser.getState', const {}))['ok'], isFalse);

      final allowed = WebBundleBridgeDispatcher(
        providerId: 'demo.wasm',
        permissions: const ['browser.debug'],
        browserDebugHandler: (action, payload) => bridge.dispatchBridgeAction(
          action,
          payload,
          grantedPermissions: const ['browser.debug'],
        ),
      );
      final stateRes = await allowed.dispatch('browser.getState', const {});
      expect(stateRes['ok'], isTrue);
      expect((stateRes['data'] as Map)['attached'], isFalse);
      expect((stateRes['data'] as Map)['preserveLog'], isFalse);
    });

    test('preserveLog 控制跨页导航清屏，短窗口去重合并 resource + fetch', () {
      final token = bridge.attachTab(
        url: 'https://example.com/a',
        evalJs: (_) async => null,
        injectHook: (_) async {},
      );
      bridge.recordConsole(level: 'info', message: 'page-a');
      bridge.onMainFrameNavigation(token, 'https://example.com/b');
      expect(bridge.consoleCount, 0);

      bridge.recordConsole(level: 'warn', message: 'keep-me');
      bridge.setPreserveLog(true);
      bridge.onMainFrameNavigation(token, 'https://example.com/c');
      expect(bridge.consoleCount, 1);

      bridge.recordNetwork(
        url: 'https://example.com/api/item',
        initiatorType: 'resource',
        responseBytes: 512,
        durationMs: 30,
      );
      bridge.recordNetwork(
        url: 'https://example.com/api/item',
        method: 'POST',
        status: 200,
        initiatorType: 'fetch',
        requestBody: '{"id":1}',
        responsePreview: '{"ok":true}',
      );
      expect(bridge.networkCount, 1);
      final req = bridge.getNetworkRequests().single;
      expect(req['initiatorType'], 'fetch');
      expect(req['responseBytes'], 512);
      expect(req['requestBody'], '{"id":1}');
      expect(req['responsePreview'], '{"ok":true}');
      bridge.detachTab(token);
    });

    test('inspectDom / inspectStorage 执行脱敏并校验 browser.debug 权限', () async {
      final deniedDom = await bridge.dispatchBridgeAction(
        'inspectDom',
        const {'selector': 'video'},
        grantedPermissions: const [],
      );
      expect(deniedDom['ok'], isFalse);

      final deniedStore = await bridge.dispatchBridgeAction(
        'inspectStorage',
        const {},
        grantedPermissions: const [],
      );
      expect(deniedStore['ok'], isFalse);

      final token = bridge.attachTab(
        url: 'https://example.com',
        evalJs: (js) async {
          if (js.contains('querySelectorAll')) {
            return '{"ok":true,"data":{"summary":{"totalNodes":12,"maxDepth":4},"selector":"video","matchedCount":1,"matches":[{"index":0,"tag":"video"}]}}';
          }
          return '{"ok":true,"data":{"url":"https://example.com","cookieCount":2,"localStorage":[{"key":"access_token","size":9,"value":"secret123"},{"key":"theme","size":4,"value":"dark"}],"sessionStorage":[{"key":"Authorization","size":10,"value":"Bearer abc"}]}}';
        },
        injectHook: (_) async {},
      );

      final domRes = await bridge.dispatchBridgeAction(
        'inspectDom',
        const {'selector': 'video'},
        grantedPermissions: const ['browser.debug'],
      );
      expect(domRes['ok'], isTrue);
      expect((domRes['data'] as Map)['matchedCount'], 1);

      final storeRes = await bridge.dispatchBridgeAction(
        'inspectStorage',
        const {},
        grantedPermissions: const ['browser.debug'],
      );
      expect(storeRes['ok'], isTrue);
      final data = storeRes['data'] as Map;
      final ls = data['localStorage'] as List;
      expect((ls[0] as Map)['value'], '[REDACTED]');
      expect((ls[0] as Map)['redacted'], isTrue);
      expect((ls[1] as Map)['value'], 'dark');
      final ss = data['sessionStorage'] as List;
      expect((ss[0] as Map)['value'], '[REDACTED]');
      bridge.detachTab(token);
    });
  });

  group('墨海浏览器插槽 UI 与管理页', () {
    testWidgets('BrowserResizableSlotLayout 支持右侧/底部停靠切换', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BrowserResizableSlotLayout(
            browserBody: const Text('MainWeb'),
            activeSlot: const ContributedSlotDescriptor(
              id: 'dbg',
              slot: 'browser.toolbar',
              label: 'WASM 调试器',
              providerId: 'demo',
              carrier: 'action',
            ),
            currentUrl: 'https://example.com',
            currentTitle: 'Demo',
            onCloseSlot: () {},
            onShortcutToggle: () {},
          ),
        ),
      ));
      await tester.pump();
      expect(find.byType(Row), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('browser_slot_dock_toggle')));
      await tester.pump();
      expect(find.byIcon(Icons.vertical_split_rounded), findsOneWidget);
    });
    testWidgets('BrowserToolbarSlotButtons 空挂载零占位、挂载后显示按钮并触发回调', (tester) async {
      ContributedSlotDescriptor? tapped;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BrowserToolbarSlotButtons(onTogglePanel: (d) => tapped = d),
        ),
      ));
      expect(find.byType(IconButton), findsNothing);

      ContributionRegistry.instance.extensions.setUserMounts(const [
        ContributedSlotDescriptor(
          id: 'wasm_dbg',
          slot: 'browser.toolbar',
          label: 'WASM 调试器',
          icon: 'bug_report',
          providerId: 'test.browser.ext',
          carrier: 'webBundle',
        ),
      ]);
      ContributionRegistry.instance.notifyContributionChanged();
      await tester.pump();
      expect(find.byType(IconButton), findsOneWidget);

      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(tapped?.id, 'wasm_dbg');
    });

    testWidgets('SlotManagementPage 展示「浏览器」域名页签', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const MaterialApp(home: SlotManagementPage()));
      await tester.pump();
      expect(find.text('浏览器'), findsOneWidget);
    });
  });
}
