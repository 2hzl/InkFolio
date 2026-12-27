import 'package:flutter_test/flutter_test.dart';
import 'package:deepcloud_mobile/core/toolkits/dsl_source_projection_service.dart';
import 'package:deepcloud_mobile/core/toolkits/toolkit_models.dart';
import 'package:deepcloud_mobile/core/toolkits/unified_source_domain.dart';

void main() {
  test('DslSourceProjectionService.projectSources 排除弹幕通道与纯弹幕角色源，保留影视与直播源', () {
    final sources = [
      const ToolkitResourceEntry(
        id: 'danmaku_fallback_a',
        kind: 'danmaku_api',
        domain: UnifiedSourceDomain.video,
        originType: UnifiedSourceDomain.originUserImported,
        title: '默认弹幕通道 A',
        baseUrl: 'https://api.danmaku.example',
        roles: ['danmaku-provider'],
      ),
      const ToolkitResourceEntry(
        id: 'dm_rule_1',
        kind: 'danmaku_rule',
        domain: UnifiedSourceDomain.video,
        originType: UnifiedSourceDomain.originUserImported,
        title: 'dm盒子',
        baseUrl: 'hiker://empty',
        roles: ['danmaku-provider'],
      ),
      const ToolkitResourceEntry(
        id: 'custom_dm_only',
        kind: 'custom_api',
        domain: UnifiedSourceDomain.video,
        originType: UnifiedSourceDomain.originUserImported,
        title: '自定义弹幕接口',
        baseUrl: 'https://dm.example',
        roles: ['danmaku-provider'],
      ),
      const ToolkitResourceEntry(
        id: 'tvbox_py_1',
        kind: 'tvbox_py',
        domain: UnifiedSourceDomain.video,
        originType: UnifiedSourceDomain.originUserImported,
        title: '测试影视源',
        baseUrl: 'https://vod.example/py',
      ),
      const ToolkitResourceEntry(
        id: 'live_1',
        kind: 'live_playlist',
        domain: UnifiedSourceDomain.video,
        originType: UnifiedSourceDomain.originUserImported,
        title: '测试直播源',
        baseUrl: 'https://live.example/list.m3u',
      ),
    ];

    final projected = DslSourceProjectionService.projectSources(
      hostAppId: 'biecuile-shell-template',
      toolkitSources: sources,
    );
    final ids = projected.map((e) => e['id']).toList();

    expect(ids, isNot(contains('danmaku_fallback_a')));
    expect(ids, isNot(contains('dm_rule_1')));
    expect(ids, isNot(contains('custom_dm_only')));
    expect(ids, containsAll(['tvbox_py_1', 'live_1']));
  });
}
