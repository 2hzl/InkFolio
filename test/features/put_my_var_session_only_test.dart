import 'package:flutter_test/flutter_test.dart';
import 'package:deepcloud_mobile/core/engine/js_engine.dart';
import 'package:deepcloud_mobile/core/engine/sandbox/hiker_storage_bridge.dart';
import 'package:deepcloud_mobile/domain/models/rule.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('putMyVar/clearMyVar 仅写入会话内存不落盘，setItem/clearItem 正常持久化', () async {
    final persistedWrites = <String, String?>{};
    final memoryWrites = <String, String?>{};
    final rule = HikerRule(
      id: 'session_var_test',
      title: '测试会话变量规则',
      url: 'hiker://empty',
      findRule: 'js:setResult([]);',
    );

    final writer = HikerJsEngine(
      rule: rule,
      persistVariable: (k, v) async {
        persistedWrites[k] = v;
      },
      memoryVariableHandler: (k, v) {
        memoryWrites[k] = v;
      },
    );
    try {
      await writer.initSandbox(currentUrl: 'hiker://empty', page: 1);
      final items = await writer.executeCode(r'''js:
        putMyVar('sqSeen_male_6_40', '{"1001":1}');
        storage0.putMyVar('tmp_flag', { ok: true });
        setItem('sqLast_1001', '7');
        storage0.setItem('saved_cfg', { v: 2 });
        setResult([{
          title: getMyVar('sqSeen_male_6_40') + '|' + getItem('sqLast_1001'),
          url: 'hiker://empty'
        }]);
      ''');

      expect(items.single.title, '{"1001":1}|7');
      // putMyVar / storage0.putMyVar 不应进入持久化队列
      expect(persistedWrites.keys.where((k) => k.contains('sqSeen_male_6_40')), isEmpty);
      expect(persistedWrites.keys.where((k) => k.contains('tmp_flag')), isEmpty);
      expect(memoryWrites.keys.where((k) => k.contains('sqSeen_male_6_40')), isNotEmpty);
      expect(memoryWrites.keys.where((k) => k.contains('tmp_flag')), isNotEmpty);
      // setItem / storage0.setItem 必须进入持久化队列
      expect(persistedWrites.keys.where((k) => k.contains('sqLast_1001')), isNotEmpty);
      expect(persistedWrites.keys.where((k) => k.contains('saved_cfg')), isNotEmpty);
    } finally {
      writer.dispose();
    }

    // 同一会话内的全新引擎实例仍可读取 putMyVar 会话缓存
    final reader = HikerJsEngine(
      rule: rule,
      persistVariable: (k, v) async {
        persistedWrites[k] = v;
      },
      memoryVariableHandler: (k, v) {
        memoryWrites[k] = v;
      },
    );
    try {
      await reader.initSandbox(currentUrl: 'hiker://empty', page: 1);
      final items = await reader.executeCode(r'''js:
        var seen = getMyVar('sqSeen_male_6_40', '');
        clearMyVar('sqSeen_male_6_40');
        var afterClear = getMyVar('sqSeen_male_6_40', 'cleared');
        setResult([{ title: seen + '|' + afterClear, url: 'hiker://empty' }]);
      ''');
      expect(items.single.title, '{"1001":1}|cleared');
      expect(persistedWrites.keys.where((k) => k.contains('sqSeen_male_6_40')), isEmpty);
    } finally {
      reader.dispose();
      HikerStorageBridge.clearVarMemoryCache('sqSeen_male_6_40', rule.title);
      HikerStorageBridge.clearVarMemoryCache('tmp_flag', rule.title);
      HikerStorageBridge.clearVarMemoryCache('sqLast_1001', rule.title);
      HikerStorageBridge.clearVarMemoryCache('saved_cfg', rule.title);
    }
  });
}
