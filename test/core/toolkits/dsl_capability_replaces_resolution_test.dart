import 'package:deepcloud_mobile/core/kernel/contribution_models.dart';
import 'package:deepcloud_mobile/core/kernel/contribution_registry.dart';
import 'package:deepcloud_mobile/core/toolkits/dsl_capability_install_helper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    ContributionRegistry.instance.resetAllForTest();
  });

  tearDown(() {
    ContributionRegistry.instance.resetAllForTest();
  });

  test('旧版分散底座依赖通过 replaces 自动命中合并底座并去重为单卡', () {
    final reg = ContributionRegistry.instance;
    reg.registerBundle(const ContributionBundle(
      providerId: 'toolkit-core-runtime',
      packageVersion: '1',
      replacedAppIds: {
        'toolkit-netdisk-accounts',
        'toolkit-netdisk-resolver',
        'toolkit-tvbox-live-hub',
        'toolkit-catvod-host',
        'toolkit-env-detector',
      },
      providers: [
        ContributedProviderDescriptor(id: 'p1', providerId: 'toolkit-core-runtime', role: 'stream-resolver', pipeline: 'resolveSharePlay'),
        ContributedProviderDescriptor(id: 'p2', providerId: 'toolkit-core-runtime', role: 'catalog-provider', pipeline: 'importSubscription'),
        ContributedProviderDescriptor(id: 'p3', providerId: 'toolkit-core-runtime', role: 'system-utility', pipeline: 'probeAll'),
      ],
    ));

    final snap = DslCapabilityInstallHelper.buildSnapshot(
      hostAppId: 'biecuile-shell-template',
      requirements: const [
        CapabilityRequirement(appId: 'toolkit-netdisk-accounts', role: 'stream-resolver', title: '网盘服务与账号登录'),
        CapabilityRequirement(appId: 'toolkit-netdisk-resolver', role: 'stream-resolver', title: '网盘分享直链提取'),
        CapabilityRequirement(appId: 'toolkit-catvod-host', role: 'searchable-source', title: 'CatVod 猫源扩展宿主'),
        CapabilityRequirement(appId: 'toolkit-tvbox-live-hub', role: 'catalog-provider', title: 'TVBox 与直播订阅扩展'),
        CapabilityRequirement(appId: 'toolkit-env-detector', role: 'system-utility', title: '运行环境检测组件'),
        CapabilityRequirement(appId: 'toolkit-tmdb-scraper', role: 'metadata-provider', title: 'TMDB 元数据刮削'),
      ],
    );

    expect(snap.dependencies.length, 2);
    final core = snap.dependencies.first;
    expect(core.resolvedAppId, 'toolkit-core-runtime');
    expect(core.isActiveForHost, isTrue);
    expect(
      core.rolesProvided,
      containsAll(['stream-resolver', 'catalog-provider', 'searchable-source', 'system-utility']),
    );

    final tmdb = snap.dependencies.last;
    expect(tmdb.resolvedAppId, 'toolkit-tmdb-scraper');
    expect(tmdb.installed, isFalse);
  });
}
