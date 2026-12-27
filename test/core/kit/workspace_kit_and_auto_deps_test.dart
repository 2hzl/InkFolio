import 'dart:convert';
import 'dart:io';
import 'package:deepcloud_mobile/core/config/workspace_mode_preferences.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_models.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_registry.dart';
import 'package:deepcloud_mobile/core/kernel/custom_slot_models.dart';
import 'package:deepcloud_mobile/core/kernel/slot_mount_models.dart';
import 'package:deepcloud_mobile/core/kit/slot_auto_mount_helper.dart';
import 'package:deepcloud_mobile/core/kit/workspace_kit_applier.dart';
import 'package:deepcloud_mobile/core/kit/workspace_kit_exporter.dart';
import 'package:deepcloud_mobile/core/kit/workspace_kit_models.dart';
import 'package:deepcloud_mobile/core/kit/workspace_kit_security.dart';
import 'package:deepcloud_mobile/core/market/market_kit_fetcher.dart';
import 'package:deepcloud_mobile/core/market/rule_clipboard_detector.dart';
import 'package:deepcloud_mobile/core/toolkits/dsl_capability_install_helper.dart';
import 'package:deepcloud_mobile/core/toolkits/dsl_dependency_resolver.dart';
import 'package:deepcloud_mobile/domain/models/rule.dart';
import 'package:deepcloud_mobile/presentation/kit/workspace_extensions_page.dart';
import 'package:deepcloud_mobile/presentation/kit/workspace_kit_preview_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final memVars = <String, String>{};

  setUp(() {
    memVars.clear();
    ContributionRegistry.instance.resetAllForTest();
    UserSlotMountStore.instance
      ..resetForTest()
      ..markLoadedForTest();
    UserCustomSlotStore.instance.resetForTest();
    WorkspaceModePreferences.instance.resetForTest(freeAssemblyMode: false);
    WorkspaceKitApplier.debugReadVarOverride = (k) async => memVars[k];
    WorkspaceKitApplier.debugWriteVarOverride = (k, v) async => memVars[k] = v;
    RuleClipboardDetector.instance.resetHistory();
  });

  tearDown(() {
    WorkspaceKitApplier.debugReadVarOverride = null;
    WorkspaceKitApplier.debugWriteVarOverride = null;
  });

  test('WorkspaceKitExporter 严苛脱敏剥离凭据/路径/WebBundle权限，且 dckit1: 往返无损', () async {
    final exported = await WorkspaceKitExporter.exportCurrent(
      name: '极简测试方案',
      id: 'kit-demo',
      rulesOverride: [
        HikerRule(
          id: 'demo-app',
          title: '示例应用',
          url: 'https://example.com/app.json?token=secret123',
        ),
        HikerRule(
          id: 'clean-app',
          title: '公开应用',
          url: 'https://example.com/clean.json',
        ),
      ],
      assemblyOverride: {
        'activeHomeSurface': 'demo-app::home',
        'cookie': 'SESSION=abc',
        'apiKey': 'sk-live-999',
        'localFile': r'C:\Users\secret\file.json',
      },
      mountsOverride: const [
        SlotMountDescriptor(
          id: 'wb_tool',
          providerId: 'bundle-a',
          slot: 'browser.toolbar',
          carrier: SlotCarrier.webBundle,
          label: '抓包器',
          target: {
            'bundlePath': '/data/user/0/slot_bundles/bundle-a',
            'sourceUrl': 'https://example.com/devtools.zip',
          },
          permissions: ['browser.debug', 'net.request'],
        ),
        SlotMountDescriptor(
          id: 'side_card',
          providerId: 'demo-app',
          slot: 'sidebar.panel',
          carrier: SlotCarrier.dsl,
          label: '侧栏卡片',
          target: {'entryPage': 'card', 'secretToken': 'should_drop'},
          permissions: ['net.request'],
        ),
      ],
    );

    final jsonText = jsonEncode(exported.toJson());
    expect(jsonText, isNot(contains('secret123')));
    expect(jsonText, isNot(contains('SESSION=abc')));
    expect(jsonText, isNot(contains('sk-live-999')));
    expect(jsonText, isNot(contains('should_drop')));
    expect(jsonText, isNot(contains('slot_bundles')));
    expect(jsonText, isNot(contains('browser.debug')));

    // 含 token 查询参数的 URL 被剔除降级为 repo 引用；干净公开 URL 保留
    final r0 = exported.rules.firstWhere((r) => r.id == 'demo-app');
    final r1 = exported.rules.firstWhere((r) => r.id == 'clean-app');
    expect(r0.source, 'repo');
    expect(r0.url, isEmpty);
    expect(r1.source, 'url');
    expect(r1.url, 'https://example.com/clean.json');
    expect(exported.webBundles.length, 1);

    final shareCode = WorkspaceKitCodec.encodeShareCode(exported);
    expect(shareCode.startsWith('dckit1:'), isTrue);
    final decoded = WorkspaceKitCodec.tryDecode(shareCode);
    expect(decoded, isNotNull);
    expect(decoded!.id, 'kit-demo');
    expect(decoded.name, '极简测试方案');
    expect(decoded.activeHomeSurface, 'demo-app::home');

    // 剪贴板自动识别 dckit1: 短口令
    final detection = await RuleClipboardDetector.instance.detectText(shareCode);
    expect(detection, isNotNull);
    expect(detection!.kindBadge, '开箱方案');
    expect(detection.title, '极简测试方案');
  });

  test('WorkspaceKitApplier 事务应用与一键回滚 100% 恢复先前布局（保留最近 3 份快照）', () async {
    final ext = ContributionRegistry.instance.extensions;
    ext.setActiveHomeSurface('old-app::home_v1');
    ext.setActiveAudioBackground('old-bg::vinyl');

    const kit = WorkspaceKitManifest(
      id: 'kit-cinema',
      name: '极简影音方案',
      rules: [WorkspaceKitRuleRef(id: 'new-app', title: '新应用')],
      assembly: {
        'activeHomeSurface': 'new-app::home_v2',
        'activeAudioBackground': 'new-bg::aurora',
      },
    );

    final diff = await WorkspaceKitApplier.preflight(
      kit,
      existingRulesOverride: const [],
    );
    expect(diff.missingRules.length, 1);
    expect(diff.willChangeHomeSurface, isTrue);
    expect(diff.willChangeAudioBackground, isTrue);

    final res = await WorkspaceKitApplier.apply(
      kit,
      mode: WorkspaceKitApplyMode.fullSwitch,
      persistStores: false,
      ruleInstallerOverride: (ref) async => HikerRule(id: ref.id, title: ref.title, url: ''),
      dependencyResolverOverride: (_) async => const DependencyResolveSummary(),
    );

    expect(res.ok, isTrue);
    expect(res.installedRuleCount, 1);
    expect(res.canRollback, isTrue);
    expect(ext.activeHomeSurfaceKey, 'new-app::home_v2');
    expect(ext.activeAudioBackgroundKey, 'new-bg::aurora');

    final rolledBack = await WorkspaceKitApplier.rollbackLatest(persistStores: false);
    expect(rolledBack, isTrue);
    expect(ext.activeHomeSurfaceKey, 'old-app::home_v1');
    expect(ext.activeAudioBackgroundKey, 'old-bg::vinyl');
  });

  test('DslDependencyResolver 自动识别 replaces 合并底座去重并仅安装缺失依赖', () async {
    ContributionRegistry.instance.registerBundle(
      const ContributionBundle(
        providerId: 'toolkit-core-runtime',
        replacedAppIds: {'toolkit-netdisk-accounts', 'toolkit-catvod-host'},
      ),
    );

    final hostRule = HikerRule(
      id: 'sample-host',
      title: '宿主程序',
      url: '',
      type: 'deep_app',
      sourceJson: jsonEncode({
        'kind': 'DeepApp',
        'app': {'id': 'sample-host', 'name': '宿主程序'},
        'dependencies': [
          {'appId': 'toolkit-netdisk-accounts', 'title': '旧网盘账号底座'},
          {'appId': 'toolkit-catvod-host', 'title': '旧CatVod底座'},
          {'appId': 'toolkit-tmdb-scraper', 'title': 'TMDB 刮削底座'},
        ],
      }),
    );

    final installedIds = <String>[];
    final progressEvents = <DependencyResolveProgress>[];
    final summary = await DslDependencyResolver.ensureDependenciesForRules(
      [hostRule],
      onProgress: progressEvents.add,
      installerOverride: (req, hostId) async {
        installedIds.add(req.appId);
        return CapabilityInstallResult(ok: true, message: '已安装 ${req.title}');
      },
    );

    expect(summary.allSatisfied, isTrue);
    // 两个旧拆分底座合并去重为 toolkit-core-runtime 并判定已满足，仅安装缺失的 TMDB 底座
    expect(installedIds, ['toolkit-tmdb-scraper']);
    expect(summary.installedTitles, ['TMDB 刮削底座']);
    expect(summary.skippedAlreadyReady.length, 1);
    expect(progressEvents, isNotEmpty);
  });

  test('SlotAutoMountHelper 空互斥槽自动激活，已占用互斥槽返回切换建议而不覆盖', () async {
    final ext = ContributionRegistry.instance.extensions;
    ext.registerBundle(
      const ContributionBundle(
        providerId: 'home-a',
        slots: [
          ContributedSlotDescriptor(
            id: 'surface_a',
            providerId: 'home-a',
            slot: 'home.surface',
            label: '主页 A',
          ),
          ContributedSlotDescriptor(
            id: 'tool_a',
            providerId: 'home-a',
            slot: 'browser.toolbar',
            label: '工具 A',
          ),
        ],
      ),
    );

    final firstReport = await SlotAutoMountHelper.applyPostInstallDefaults(
      installedProviderIds: const {'home-a'},
      persist: false,
    );
    expect(ext.activeHomeSurfaceKey, 'home-a::surface_a');
    expect(firstReport.autoActivatedExclusiveSlots.length, 1);
    expect(firstReport.autoEnabledSlots.length, 1);
    expect(firstReport.switchSuggestions, isEmpty);

    ext.registerBundle(
      const ContributionBundle(
        providerId: 'home-b',
        slots: [
          ContributedSlotDescriptor(
            id: 'surface_b',
            providerId: 'home-b',
            slot: 'home.surface',
            label: '主页 B',
          ),
        ],
      ),
    );

    final secondReport = await SlotAutoMountHelper.applyPostInstallDefaults(
      installedProviderIds: const {'home-b'},
      persist: false,
    );
    // 保留原主页 A，不为后装的 B 强行覆盖，而是返回轻量切换建议
    expect(ext.activeHomeSurfaceKey, 'home-a::surface_a');
    expect(secondReport.switchSuggestions.length, 1);
    expect(secondReport.switchSuggestions.first.uniqueKey, 'home-b::surface_b');
  });

  test('MarketKitFetcher 向后兼容解析外部仓库可选 kits[] 数组', () {
    final empty = MarketKitFetcher.parseKitsPayload({'rules': []});
    expect(empty, isEmpty);

    final items = MarketKitFetcher.parseKitsPayload({
      'rules': [],
      'kits': [
        {
          'id': 'kit-starter',
          'name': '新手极简套装',
          'description': '一键配齐常用主页与小工具',
          'itemCount': 3,
          'kitUrl': 'https://example.com/kits/starter.dckit.json',
        },
      ],
    });
    expect(items.length, 1);
    expect(items.first.id, 'kit-starter');
    expect(items.first.itemCount, 3);
  });

  testWidgets('WorkspaceExtensionsPage 标准模式隐藏开发者插槽术语并支持预览确认卡', (tester) async {
    ContributionRegistry.instance.extensions.registerBundle(
      const ContributionBundle(
        providerId: 'demo-addon',
        slots: [
          ContributedSlotDescriptor(
            id: 'home_1',
            providerId: 'demo-addon',
            slot: 'home.surface',
            label: '清爽主页',
          ),
          ContributedSlotDescriptor(
            id: 'tb_1',
            providerId: 'demo-addon',
            slot: 'browser.toolbar',
            label: '网络抓包',
          ),
        ],
      ),
    );

    await tester.binding.setSurfaceSize(const Size(1280, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(home: WorkspaceExtensionsPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('界面与扩展'), findsOneWidget);
    expect(find.text('主页风格'), findsOneWidget);
    expect(find.text('音频播放背景'), findsOneWidget);
    expect(find.text('已安装的小工具'), findsOneWidget);
    expect(find.text('网络抓包'), findsOneWidget);
    expect(find.text('位置：墨海浏览器工具栏'), findsOneWidget);
    // 标准模式绝不出现开发者空预留槽或手动挂载按钮
    expect(find.text('未使用的预留位置'), findsNothing);
    expect(find.text('挂载规则'), findsNothing);
    expect(find.byKey(const ValueKey('ext_simple_free_mode_hint')), findsOneWidget);

    // 打开人话预览确认卡并执行一键应用
    const previewKit = WorkspaceKitManifest(
      id: 'kit-ui-test',
      name: '测试一键方案',
      description: '验证人话预览确认卡',
      assembly: {'activeHomeSurface': 'demo-addon::home_1'},
    );
    var applied = false;
    final ctx = tester.element(find.byType(WorkspaceExtensionsPage));
    final future = showWorkspaceKitPreviewDialog(
      ctx,
      previewKit,
      preflightOverride: (k) async => const WorkspaceKitDiff(
        kit: previewKit,
        missingRules: [],
        reusedRules: [],
        webBundleCount: 0,
        mountCount: 0,
        willChangeHomeSurface: true,
        willChangeAudioBackground: false,
      ),
      applierOverride: (k, mode, onProgress) async {
        applied = true;
        return const WorkspaceKitApplyResult(
          ok: true,
          message: '已应用方案「测试一键方案」',
          canRollback: true,
        );
      },
    );
    await tester.pumpAndSettle();

    expect(find.text('测试一键方案'), findsOneWidget);
    expect(find.text('将自动切换为方案推荐的默认主页'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kit_preview_apply_btn')));
    await tester.pumpAndSettle();
    final res = await future;
    expect(applied, isTrue);
    expect(res?.ok, isTrue);
  });

  test('安全加固：Zip-Bomb 有界中止、SSRF 拦截、SHA-256 校验与值级 Bearer 凭据脱敏', () async {
    // 1) Zip-Bomb 防御：超过 512 KiB 解压负载在流式阶段即刻熔断返回 null
    final oversizedJson = jsonEncode({
      'schema': WorkspaceKitManifest.schemaVersion,
      'id': 'bomb',
      'name': 'bomb',
      'description': 'A' * (WorkspaceKitManifest.maxDecodedBytes + 8192),
    });
    final bombCode =
        'dckit1:${base64Url.encode(zlib.encode(utf8.encode(oversizedJson))).replaceAll('=', '')}';
    expect(WorkspaceKitCodec.tryDecode(bombCode), isNull);

    // 2) SSRF 与端口 18100 拦截
    expect(WorkspaceKitSecurity.isSafePublicUrl('https://example.com/a.json'), isTrue);
    expect(WorkspaceKitSecurity.isSafePublicUrl('http://127.0.0.1:18100/mcp'), isFalse);
    expect(WorkspaceKitSecurity.isSafePublicUrl('http://169.254.169.254/latest'), isFalse);
    expect(WorkspaceKitSecurity.isSafePublicUrl('http://100.64.0.1/internal'), isFalse);
    expect(WorkspaceKitSecurity.isSafePublicUrl('http://[::ffff:127.0.0.1]/x'), isFalse);
    expect(WorkspaceKitSecurity.isSafePublicUrl('http://192.168.1.1/x'), isFalse);
    expect(WorkspaceKitSecurity.isSafePublicUrl('http://localhost/x'), isFalse);

    // 3) SHA-256 校验与值级 Bearer 脱敏
    expect(WorkspaceKitSecurity.verifyOptionalSha256(utf8.encode('hello'), ''), isTrue);
    expect(
      WorkspaceKitSecurity.verifyOptionalSha256(
        utf8.encode('hello'),
        '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824',
      ),
      isTrue,
    );
    expect(WorkspaceKitSecurity.verifyOptionalSha256(utf8.encode('hello'), 'deadbeef'), isFalse);

    final sanitized = WorkspaceKitExporter.sanitizeMap({
      'note': 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9',
      'safe': 'hello world',
      'leakyUrl': 'https://example.com/r.json?apiKey=abc12345',
    });
    expect(sanitized.containsKey('note'), isFalse);
    expect(sanitized.containsKey('leakyUrl'), isFalse);
    expect(sanitized['safe'], 'hello world');
  });

  test('真实传递依赖 BFS (A -> B -> C) 与 WebBundle 方案安装计数 + 持久化回滚 mounts', () async {
    final appA = HikerRule(
      id: 'app-a',
      title: 'App A',
      url: '',
      type: 'deep_app',
      sourceJson: jsonEncode({
        'kind': 'DeepApp',
        'dependencies': [{'appId': 'dep-b', 'title': '底座 B'}],
      }),
    );
    final depB = HikerRule(
      id: 'dep-b',
      title: '底座 B',
      url: '',
      type: 'deep_app',
      sourceJson: jsonEncode({
        'kind': 'DeepApp',
        'dependencies': [{'appId': 'dep-c', 'title': '底层底座 C'}],
      }),
    );
    final depC = HikerRule(id: 'dep-c', title: '底层底座 C', url: '', type: 'deep_app', sourceJson: '{"kind":"DeepApp"}');

    final installOrder = <String>[];
    final summary = await DslDependencyResolver.ensureDependenciesForRules(
      [appA],
      installerOverride: (req, _) async {
        installOrder.add(req.appId);
        return const CapabilityInstallResult(ok: true, message: 'ok');
      },
      ruleLoaderOverride: (id) async => id == 'dep-b' ? depB : (id == 'dep-c' ? depC : null),
    );
    expect(installOrder, ['dep-b', 'dep-c']);
    expect(summary.installedTitles, ['底座 B', '底层底座 C']);

    // 持久化回滚验证：先放 1 个旧挂载，应用方案新增挂载与 WebBundle 后，回滚必须还原 UserSlotMountStore.mounts
    await UserSlotMountStore.instance.replaceAllMounts(const [
      SlotMountDescriptor(
        id: 'old_m',
        providerId: 'old-p',
        slot: 'sidebar.panel',
        carrier: SlotCarrier.dsl,
        label: '旧挂件',
      ),
    ]);
    const kit = WorkspaceKitManifest(
      id: 'kit-bundle-test',
      name: '含前端包方案',
      webBundles: [
        WorkspaceKitBundleRef(
          id: 'bundle-x',
          title: '调试包',
          url: 'https://example.com/bundle.zip',
          optional: false,
        ),
      ],
      mounts: [
        {
          'id': 'new_m',
          'providerId': 'new-p',
          'slot': 'sidebar.panel',
          'carrier': 'dsl',
          'label': '新挂件',
        },
      ],
    );
    final applyRes = await WorkspaceKitApplier.apply(
      kit,
      persistStores: false,
      bundleInstallerOverride: (_) async => 1,
    );
    expect(applyRes.ok, isTrue);
    expect(applyRes.installedBundleCount, 1);

    final rolled = await WorkspaceKitApplier.rollbackLatest(persistStores: false);
    expect(rolled, isTrue);
    expect(UserSlotMountStore.instance.mounts.map((m) => m.id).toList(), ['old_m']);
  });
}
