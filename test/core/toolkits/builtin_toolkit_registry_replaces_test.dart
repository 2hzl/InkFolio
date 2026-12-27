import 'package:flutter_test/flutter_test.dart';
import 'package:deepcloud_mobile/core/toolkits/builtin_toolkit_registry.dart';
import 'package:deepcloud_mobile/core/toolkits/dsl_core_runtime_aliases.dart';
import 'package:deepcloud_mobile/domain/dsl/deep_app_onboarding_guide.dart';
import 'package:deepcloud_mobile/domain/dsl/deep_page_models.dart';

void main() {
  test('BuiltinToolkitRegistry 重写网盘节点后完整保留 replaces 与 onboardingGuide', () {
    const pkg = DeepAppPackage(
      id: 'toolkit-core-runtime',
      name: '核心运行底座',
      version: 1,
      entryPage: 'home',
      onboardingGuide: DeepAppOnboardingGuide(
        version: 1,
        title: '底座引导',
        summary: '说明',
        steps: [],
      ),
      replaces: {
        'toolkit-catvod-host': (pipelinePrefix: 'catvod_', pagePrefix: 'catvod_'),
        'toolkit-tvbox-live-hub': (pipelinePrefix: 'tvbox_', pagePrefix: 'tvbox_'),
      },
      pipelines: {
        'importSubscription': [],
        'catvod_importSubscription': [],
        'tvbox_importSubscription': [],
      },
      pages: {
        'home': DeepPageDefinition(
          title: '首页',
          root: DeepNodeDefinition(
            id: 'nd_grp_accounts',
            type: 'Section',
            children: [],
          ),
        ),
      },
    );

    final normalized = BuiltinToolkitRegistry.preferNewerBuiltinIfOutdated(pkg);

    expect(normalized.replaces.containsKey('toolkit-catvod-host'), isTrue);
    expect(normalized.onboardingGuide?.title, '底座引导');
    expect(
      DslCoreRuntimeAliases.resolvePipelineName(
        normalized,
        'toolkit-catvod-host',
        'importSubscription',
      ),
      'catvod_importSubscription',
    );
    expect(
      DslCoreRuntimeAliases.resolvePipelineName(
        normalized,
        'toolkit-tvbox-live-hub',
        'importSubscription',
      ),
      'tvbox_importSubscription',
    );
  });
}
