import 'dart:convert';
import 'package:deepcloud_mobile/core/kernel/contribution_models.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_registry.dart';
import 'package:deepcloud_mobile/core/toolkits/capability_base_registry.dart';
import 'package:deepcloud_mobile/domain/models/rule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    CapabilityBaseRegistry.instance.resetForTesting();
    ContributionRegistry.instance.resetAllForTest();
  });

  test('normalizeCapabilityKey 同时剥离 category: 与 deepapp_ 前缀', () {
    expect(CapabilityBaseRegistry.normalizeKey('tool:browser-workbench-v3'), 'browser-workbench-v3');
    expect(CapabilityBaseRegistry.normalizeKey('deepapp_browser-workbench-v3'), 'browser-workbench-v3');
    expect(CapabilityBaseRegistry.normalizeKey('hiker:video:cy-deepcloud'), 'cy-deepcloud');
  });

  test('ensureLoaded 自动合并 deepapp_ 与 tool: 同源底座并去重', () async {
    final payload = jsonEncode({
      'entries': [
        {
          'key': 'deepapp_browser-workbench-v3',
          'ruleId': 'deepapp_browser-workbench-v3',
          'appId': 'deepapp_browser-workbench-v3',
          'title': '墨海浏览器',
          'roles': [],
          'customRoles': ['browser-provider'],
          'customRolesOverridden': true,
          'source': 'manual',
          'registeredAtMs': 1000,
        },
        {
          'key': 'browser-workbench-v3',
          'ruleId': 'tool:browser-workbench-v3',
          'appId': 'browser-workbench-v3',
          'title': '墨海浏览器',
          'roles': ['browser-provider'],
          'source': 'market',
          'registeredAtMs': 2000,
        },
      ],
      'unhiddenKeys': [],
    });

    final reg = CapabilityBaseRegistry.instance;
    reg.bindPersistenceForTesting(read: (_) async => payload, write: (_, __) async {});
    await reg.ensureLoaded();

    final rule = HikerRule(
      id: 'deepapp_browser-workbench-v3',
      title: '墨海浏览器',
      type: 'deep_app',
      url: 'deepapp://browser-workbench-v3',
    );
    final snaps = reg.buildSnapshots([rule]);
    expect(snaps, hasLength(1));
    expect(snaps.single.key, 'browser-workbench-v3');
    expect(snaps.single.roles, contains('browser-provider'));
  });

  test('buildSnapshots 隐藏已被 replaces 取代或未安装的 market 孤儿条目', () async {
    ContributionRegistry.instance.registerBundle(const ContributionBundle(
      providerId: 'toolkit-core-runtime',
      packageVersion: '1',
      replacedAppIds: {'toolkit-netdisk-accounts'},
    ));

    final payload = jsonEncode({
      'entries': [
        {
          'key': 'toolkit-netdisk-accounts',
          'ruleId': 'tool:toolkit-netdisk-accounts',
          'appId': 'toolkit-netdisk-accounts',
          'title': '网盘服务',
          'source': 'market',
          'registeredAtMs': 1000,
        },
        {
          'key': 'cy-deepcloud',
          'ruleId': 'video:cy-deepcloud',
          'appId': 'hiker:video:cy-deepcloud',
          'title': '哔哩.cy',
          'source': 'market',
          'registeredAtMs': 1000,
        },
      ],
      'unhiddenKeys': [],
    });

    final reg = CapabilityBaseRegistry.instance;
    reg.bindPersistenceForTesting(read: (_) async => payload, write: (_, __) async {});
    await reg.ensureLoaded();

    final snaps = reg.buildSnapshots(const []);
    expect(snaps, isEmpty);
  });
}
