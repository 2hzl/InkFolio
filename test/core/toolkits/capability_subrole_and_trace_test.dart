import 'package:deepcloud_mobile/core/dsl/dsl_isolate_executor.dart';
import 'package:deepcloud_mobile/core/dsl/dsl_role_dispatcher.dart';
import 'package:deepcloud_mobile/core/dsl/role_call_trace_hub.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_models.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_registry.dart';
import 'package:deepcloud_mobile/core/toolkits/dsl_app_capability_binding_store.dart';
import 'package:deepcloud_mobile/core/toolkits/dsl_capability_install_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:deepcloud_mobile/presentation/toolkits/dsl_capability_providers_widgets.dart';

void main() {
  setUp(() {
    ContributionRegistry.instance.resetAllForTest();
    DslAppCapabilityBindingStore.resetForTest();
    DslRoleDispatcher.resetMissingRolePromptsForTest();
    RoleCallTraceHub.instance.clear();
  });

  tearDown(() {
    ContributionRegistry.instance.resetAllForTest();
    DslAppCapabilityBindingStore.resetForTest();
    RoleCallTraceHub.instance.clear();
  });

  group('Per-role capability toggle decoupling', () {
    test('停用合并底座的单个子角色不影响兄弟角色与其它宿主', () async {
      final reg = ContributionRegistry.instance;
      reg.registerBundle(ContributionBundle(
        providerId: 'toolkit-core-runtime',
        packageVersion: '1',
        replacedAppIds: const {
          'toolkit-netdisk-resolver',
          'toolkit-catvod-host',
          'toolkit-tvbox-live-hub',
          'toolkit-env-detector',
        },
        providers: [
          ContributedProviderDescriptor(
            id: 'sr',
            providerId: 'toolkit-core-runtime',
            role: 'stream-resolver',
            pipeline: 'resolve',
            customInvoker: (_) async => {'url': 'https://example.com/ok.mp4'},
          ),
          ContributedProviderDescriptor(
            id: 'ss',
            providerId: 'toolkit-core-runtime',
            role: 'searchable-source',
            pipeline: 'search',
            customInvoker: (_) async => [{'title': 'catvod-hit'}],
          ),
        ],
      ));

      await DslAppCapabilityBindingStore.setRoleEnabled(
        'host-a',
        'toolkit-core-runtime',
        'searchable-source',
        false,
      );

      final snapA = DslCapabilityInstallHelper.buildSnapshot(
        hostAppId: 'host-a',
        requirements: const [
          CapabilityRequirement(appId: 'toolkit-core-runtime', role: 'stream-resolver', title: '核心运行底座'),
        ],
      );
      expect(snapA.dependencies.single.isActiveForHost, isTrue);
      expect(snapA.dependencies.single.isPartiallyActiveForHost, isTrue);
      expect(snapA.dependencies.single.activeRolesForHost, {'stream-resolver'});

      final statusA = await DslAppCapabilityBindingStore.computeCapabilityStatus('host-a');
      expect(statusA['hasNetdiskResolver'], isTrue);
      expect(statusA['hasCatvod'], isFalse);

      // host-a 调用 searchable-source 必须跳过 toolkit-core-runtime
      await expectLater(
        () => DslRoleDispatcher.executeCallRole(
          {'role': 'searchable-source', 'pipeline': 'search'},
          DslIsolateExecutor(),
          hostAppId: 'host-a',
        ),
        throwsStateError,
      );

      // host-a 调用 stream-resolver 仍正常返回
      final res = await DslRoleDispatcher.executeCallRole(
        {'role': 'stream-resolver', 'pipeline': 'resolve'},
        DslIsolateExecutor(),
        hostAppId: 'host-a',
      );
      expect(res, {'url': 'https://example.com/ok.mp4'});

      // host-b 不受影响
      final hostBRes = await DslRoleDispatcher.executeCallRole(
        {'role': 'searchable-source', 'pipeline': 'search'},
        DslIsolateExecutor(),
        hostAppId: 'host-b',
      );
      expect(hostBRes, [{'title': 'catvod-hit'}]);
    });

    test('整包停用后再开启单个子角色仅启用该子角色并关闭其他子角色', () async {
      await DslAppCapabilityBindingStore.setDependencyEnabled('host-a', 'toolkit-core-runtime', false);
      expect(DslAppCapabilityBindingStore.isRoleDisabledSync('host-a', 'toolkit-core-runtime', 'stream-resolver'), isTrue);
      expect(DslAppCapabilityBindingStore.isRoleDisabledSync('host-a', 'toolkit-core-runtime', 'catalog-provider'), isTrue);

      await DslAppCapabilityBindingStore.setRoleEnabled(
        'host-a',
        'toolkit-core-runtime',
        'stream-resolver',
        true,
        allRoles: const ['stream-resolver', 'catalog-provider', 'searchable-source'],
      );
      expect(DslAppCapabilityBindingStore.isRoleDisabledSync('host-a', 'toolkit-core-runtime', 'stream-resolver'), isFalse);
      expect(DslAppCapabilityBindingStore.isRoleDisabledSync('host-a', 'toolkit-core-runtime', 'catalog-provider'), isTrue);
      expect(DslAppCapabilityBindingStore.isRoleDisabledSync('host-a', 'toolkit-core-runtime', 'searchable-source'), isTrue);
    });
  });

  group('Unbound repository explicit failure', () {
    test('未绑定规则仓库且无 installUrl 时返回明确失败与 needsBindRepo', () async {
      final res = await DslCapabilityInstallHelper.installDependencyInPlace(
        const CapabilityRequirement(
          appId: 'toolkit-tmdb-scraper',
          role: 'metadata-provider',
          title: 'TMDB 元数据刮削',
        ),
        hostAppId: 'host-a',
        repoUrlsLoader: () async => <String>{},
        skipContributionSync: true,
      );

      expect(res.ok, isFalse);
      expect(res.needsBindRepo, isTrue);
      expect(res.needsManualImport, isFalse);
      expect(res.message, contains('规则仓库'));
    });
  });

  group('RoleCallTraceHub recording & sanitization', () {
    test('记录成功/缺失/失败并自动脱敏与限制上限 50 条', () async {
      final hub = RoleCallTraceHub.instance;
      for (var i = 0; i < 60; i++) {
        hub.record(
          callerAppId: 'host-a',
          role: 'stream-resolver',
          pipeline: 'pipe_$i',
          providerId: 'prov',
          ok: i.isEven,
          durationMs: i,
          error: 'cookie=secret123&token=abc999 failed at $i',
        );
      }

      expect(hub.entries.length, RoleCallTraceHub.maxEntries);
      expect(hub.entries.first.pipeline, 'pipe_59');
      expect(hub.entries.first.error, isNot(contains('secret123')));
      expect(hub.entries.first.error, isNot(contains('abc999')));
      expect(hub.entries.first.error, contains('cookie=***'));
      expect(hub.entries.first.error, contains('token=***'));
    });
  });

  testWidgets('多角色插件卡渲染独立子角色切换胶囊', (tester) async {
    String? toggledRole;
    bool? toggledEnabled;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapabilityPluginCard(
            plugin: const DependencyPluginItem(
              requirement: CapabilityRequirement(
                appId: 'toolkit-core-runtime',
                role: 'stream-resolver',
                title: '核心运行底座',
              ),
              resolvedAppId: 'toolkit-core-runtime',
              displayTitle: '核心运行底座',
              packageVersion: '1',
              rolesProvided: ['catalog-provider', 'stream-resolver'],
              activeRolesForHost: {'stream-resolver'},
              installed: true,
              packageEnabled: true,
              enabledForHost: true,
              providers: [],
            ),
            allowToggle: true,
            allowQuickInstall: true,
            busy: false,
            onInstall: () {},
            onOpen: () {},
            onToggle: (_) {},
            onToggleRole: (role, enabled) {
              toggledRole = role;
              toggledEnabled = enabled;
            },
          ),
        ),
      ),
    );

    expect(find.text('部分启用 (1/2)'), findsOneWidget);
    await tester.tap(find.text('媒体目录与源解析服务'));
    await tester.pump();
    expect(toggledRole, 'catalog-provider');
    expect(toggledEnabled, isTrue);
  });
}
