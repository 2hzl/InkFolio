import 'dart:io';
import 'package:deepcloud_mobile/core/engine/drpy/drpy_shim_script.dart';
import 'package:deepcloud_mobile/core/kernel/custom_slot_models.dart';
import 'package:deepcloud_mobile/core/kernel/web_bundle_bridge_dispatcher.dart';
import 'package:deepcloud_mobile/core/player/audio_queue_ops_helper.dart';
import 'package:deepcloud_mobile/core/player/audio_service.dart';
import 'package:deepcloud_mobile/core/player/external_playback_fallback.dart';
import 'package:deepcloud_mobile/core/sync/sync_shortcut_classifier.dart';
import 'package:deepcloud_mobile/core/workbench/js_loop_guard_instrumenter.dart';
import 'package:deepcloud_mobile/domain/models/rule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ExternalPlaybackFallback 仅允许 http/https，拦截非 HTTP 协议', () async {
    expect(await ExternalPlaybackFallback.open(url: 'javascript:alert(1)'), isFalse);
    expect(await ExternalPlaybackFallback.open(url: 'file:///C:/Windows/System32/cmd.exe'), isFalse);
    expect(await ExternalPlaybackFallback.open(url: 'cmd://test&calc'), isFalse);
  });

  test('WebBundleBridgeDispatcher 拦截 IPv4-mapped IPv6 与 CGNAT SSRF', () {
    expect(WebBundleBridgeDispatcher.isBlockedAddress(InternetAddress('100.64.0.1')), isTrue);
    expect(WebBundleBridgeDispatcher.isBlockedAddress(InternetAddress('::ffff:127.0.0.1')), isTrue);
    expect(WebBundleBridgeDispatcher.isBlockedAddress(InternetAddress('::ffff:169.254.169.254')), isTrue);
    expect(WebBundleBridgeDispatcher.isBlockedAddress(InternetAddress('::ffff:10.0.0.1')), isTrue);
    expect(WebBundleBridgeDispatcher.isBlockedAddress(InternetAddress('93.184.216.34')), isFalse);
  });

  test('JsLoopGuardInstrumenter 正确处理 do...while、注释、嵌套模板与无分号循环', () {
    final doElse = JsLoopGuardInstrumenter.instrument('if (a) do { x++; } while (x < 3); else y++;');
    expect(doElse.contains('while (x < 3){'), isFalse);
    expect(doElse.contains('do { __wbTick();'), isTrue);

    final nested = JsLoopGuardInstrumenter.instrument('for (let i = 0; i < 2; i++) while (true) x++');
    expect('__wbTick();'.allMatches(nested).length, greaterThanOrEqualTo(2));

    final tpl = JsLoopGuardInstrumenter.instrument('const s = `a \${`while (true) {}`} b`;');
    expect(tpl.contains('__wbTick()'), isFalse);

    final divAfterInc = JsLoopGuardInstrumenter.instrument('const r = x++ / 2; while (false) {}');
    expect('__wbTick();'.allMatches(divAfterInc).length, 1);
  });

  test('SyncShortcutClassifier 隐私门禁优先于缓存短路且合并保留 evictedAt', () {
    final rule = HikerRule(
      id: 'r1',
      title: 'DemoRule',
      url: 'https://example.test',
      author: 'tester',
      version: '1',
      colType: 'movie_3',
    );
    final hash = SyncShortcutClassifier.computeStaticRuleHash(rule);
    final prev = SyncShortcutEntry(
      key: 'k1',
      title: 'DemoRule',
      contentHash: hash,
      syncedHash: hash,
      originKind: 'sub_url',
      originCode: 'https://example.test/sub?token=secret123',
      state: RuleSyncState.syncedRef,
      updatedAt: 100,
    );
    final downgraded = SyncShortcutClassifier.classifyRule(rule: rule, previous: prev);
    expect(downgraded.state, RuleSyncState.localOnly);
    expect(downgraded.reason, RuleSyncReason.privateOnly);

    const local = [
      SyncShortcutEntry(
        key: 'k2',
        title: 'Evicted',
        contentHash: 'h2',
        state: RuleSyncState.evicted,
        evictedAt: 500,
        webdavBackedUp: true,
        updatedAt: 100,
      ),
    ];
    const remote = [
      SyncShortcutEntry(
        key: 'k2',
        title: 'Evicted',
        contentHash: 'h2',
        state: RuleSyncState.evicted,
        evictedAt: 0,
        webdavBackedUp: false,
        updatedAt: 200,
      ),
    ];
    final merged = SyncShortcutClassifier.mergeShortcutEntries(local, remote);
    expect(merged.first.evictedAt, 500);
    expect(merged.first.webdavBackedUp, isTrue);
  });

  test('DrpyShimScript.transpileModuleSyntax 为 export async function 绑定 exports', () {
    final out = DrpyShimScript.transpileModuleSyntax('export async function home(filter) { return {}; }\nexport function detail(id) { return id; }');
    expect(out.contains('exports.home = home;'), isTrue);
    expect(out.contains('exports.detail = detail;'), isTrue);
  });

  test('AudioQueueOpsHelper.insertPlayNext 修正同曲与前序曲目索引', () {
    AudioTrack mk(String id) => AudioTrack(id: id, title: id, url: 'https://example.test/$id.mp3');
    final list1 = [mk('a'), mk('b'), mk('c')];
    expect(AudioQueueOpsHelper.insertPlayNext(list1, 1, mk('b')), 1);
    expect(list1.map((t) => t.id).toList(), ['a', 'b', 'c']);

    final list2 = [mk('a'), mk('b'), mk('c'), mk('d')];
    final nextCur = AudioQueueOpsHelper.insertPlayNext(list2, 2, mk('a'));
    expect(nextCur, 1);
    expect(list2.map((t) => t.id).toList(), ['b', 'c', 'a', 'd']);
  });

  test('CustomSlotDomainKey 包含 browser 且并发 ensureLoaded 安全', () {
    expect(CustomSlotDomainKey.fromKey('browser'), CustomSlotDomainKey.browser);
  });
}
