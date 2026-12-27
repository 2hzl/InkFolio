import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:deepcloud_mobile/core/database/app_database.dart';
import 'package:deepcloud_mobile/core/database/database_schema_migrator.dart';
import 'package:deepcloud_mobile/core/workbench/code_environment_config.dart';
import 'package:deepcloud_mobile/core/workbench/code_language.dart';
import 'package:deepcloud_mobile/core/workbench/code_sandbox_runner.dart';
import 'package:deepcloud_mobile/core/workbench/js_sandbox_executor.dart';
import 'package:deepcloud_mobile/core/workbench/workbench_workspace_store.dart';
import 'package:deepcloud_mobile/presentation/pages/workbench/code_workbench_page.dart';
import 'package:deepcloud_mobile/presentation/pages/workbench/workbench_http_debugger_pane.dart';
import 'package:deepcloud_mobile/presentation/pages/workbench/workbench_markdown_preview.dart';
import 'package:deepcloud_mobile/presentation/pages/workbench/workbench_regex_dom_tester_pane.dart';

class _MockHttpAdapter implements HttpClientAdapter {
  final String body;
  _MockHttpAdapter(this.body);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(version: 1, onCreate: DatabaseSchemaMigrator.createDB),
    );
    await DatabaseSchemaMigrator.ensureTableColumns(db);
    AppDatabase.instance.setDatabaseForTesting(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('多文件工作区持久化 CRUD 与旧版草稿向前迁移', () async {
    await AppDatabase.instance.putVar('code_workbench_draft_javascript', '// migrated draft');
    final migrated = await WorkbenchWorkspaceStore.load();
    expect(migrated.files.length, CodeLanguage.values.length);
    final jsFile = migrated.files.firstWhere((f) => f.language == CodeLanguage.javascript);
    expect(jsFile.content, '// migrated draft');

    final custom = WorkbenchWorkspaceStore.createCustomFile('notes.md', folder: 'docs', initialContent: '# Note');
    final nextState = WorkbenchWorkspaceState(
      files: [...migrated.files, custom],
      openFileIds: [...migrated.openFileIds, custom.id],
      activeFileId: custom.id,
    );
    await WorkbenchWorkspaceStore.save(nextState);

    final reloaded = await WorkbenchWorkspaceStore.load();
    expect(reloaded.activeFileId, custom.id);
    expect(reloaded.files.any((f) => f.name == 'notes.md' && f.folder == 'docs' && f.language == CodeLanguage.markdown), isTrue);
  });

  test('JSON 校验/格式化与 Markdown 统计引擎准确无误', () async {
    final okJson = await CodeSandboxRunner.execute(
      language: CodeLanguage.json,
      code: '{"a":1,"b":[2,3]}',
      config: const CodeEnvironmentConfig(),
    );
    expect(okJson.success, isTrue);
    expect(okJson.stdout, contains('键数: 2'));
    expect(okJson.returnValue, contains('\n  "a": 1'));

    final badJson = await CodeSandboxRunner.execute(
      language: CodeLanguage.json,
      code: '{"a": }',
      config: const CodeEnvironmentConfig(),
    );
    expect(badJson.success, isFalse);
    expect(badJson.exitCode, 1);
    expect(badJson.stderr, contains('JSON 语法错误'));

    final mdRes = await CodeSandboxRunner.execute(
      language: CodeLanguage.markdown,
      code: '# Title\n\n## Sub\n\n```js\nconst x = 1;\n```\n',
      config: const CodeEnvironmentConfig(),
    );
    expect(mdRes.success, isTrue);
    expect(mdRes.stdout, contains('标题: 2'));
    expect(mdRes.stdout, contains('代码块: 1'));
  });

  testWidgets('CodeWorkbenchPage 展示 data.json / README.md 并支持 Markdown 实时预览', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: CodeWorkbenchPage(
          initialConfig: CodeEnvironmentConfig(),
          initialProbes: {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('data.json'), findsWidgets);
    expect(find.text('README.md'), findsWidgets);

    await tester.tap(find.text('data.json').first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('导出到本地磁盘'), findsOneWidget);
    await tester.tap(find.byTooltip('查找与替换'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('workbench_find_input')), 'deepcloud-sandbox');
    await tester.pumpAndSettle();
    expect(find.textContaining('1/1'), findsOneWidget);
    await tester.tap(find.text('编译运行'));
    await tester.pumpAndSettle();
    expect(find.textContaining('JSON 语法校验通过'), findsOneWidget);

    await tester.tap(find.text('README.md').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('0/0'), findsOneWidget);
    expect(find.byType(WorkbenchMarkdownPreview), findsOneWidget);
    expect(find.textContaining('DeepCloud 代码工作台'), findsWidgets);
  });

  testWidgets('HTTP 调试器发送请求美化 JSON 并一键保存为工作区文件', (tester) async {
    final dio = Dio()..httpClientAdapter = _MockHttpAdapter(jsonEncode({'ok': true, 'count': 3}));
    addTearDown(() => dio.close(force: true));

    String? savedName;
    String? savedContent;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 400,
            child: WorkbenchHttpDebuggerPane(
              customDio: dio,
              onSaveResponseAsFile: (name, content) {
                savedName = name;
                savedContent = content;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('workbench_http_url_input')), 'https://api.example.invalid/info');
    await tester.tap(find.byKey(const ValueKey('workbench_http_send_btn')));
    await tester.pumpAndSettle();

    expect(find.text('HTTP 200'), findsOneWidget);
    await tester.tap(find.text('保存为工作区文件'));
    await tester.pumpAndSettle();
    expect(savedName, 'response.json');
    expect(savedContent, contains('"count": 3'));
  });

  testWidgets('正则 / CSS DOM / XPath 提取测试器正常工作且非法正则安全报错', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 400,
            child: WorkbenchRegexDomTesterPane(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('workbench_tester_sample_input')), '<ul><li><a href="/1">Alpha</a></li><li><a href="/2">Beta</a></li></ul>');
    await tester.enterText(find.byKey(const ValueKey('workbench_tester_pattern_input')), r'href="(/[^"]+)">([^<]+)');
    await tester.pumpAndSettle();
    expect(find.textContaining('共匹配 2 项'), findsOneWidget);
    expect(find.textContaining('Group 2: Alpha'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('workbench_tester_pattern_input')), '[unclosed');
    await tester.pumpAndSettle();
    expect(find.textContaining('表达式错误'), findsOneWidget);

    await tester.tap(find.text('CSS / DOM'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('workbench_tester_pattern_input')), 'li&&a&&Text');
    await tester.pumpAndSettle();
    expect(find.textContaining('共匹配 2 项：\nAlpha'), findsOneWidget);

    await tester.tap(find.text('XPath'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('workbench_tester_pattern_input')), '//a/text()');
    await tester.pumpAndSettle();
    expect(find.textContaining('共匹配 2 项：\nAlpha\nBeta'), findsOneWidget);
  });

  test('零规则主入口接线契约：空规则渲染 CodeWorkbenchPage 并隐藏全局搜索栏', () {
    final portal = File('lib/presentation/pages/home/home_portal_part.dart').readAsStringSync();
    final home = File('lib/presentation/pages/home_page.dart').readAsStringSync();
    expect(portal, contains("home_default_code_workbench"));
    expect(portal, contains('CodeWorkbenchPage('));
    expect(home, contains('isWorkbenchHome'));
    expect(home, contains('!isWorkbenchHome'));
    expect(home, isNot(contains('搜索小程序、影片、全网资源')));
  });

  test('JS 执行器支持对象 JSON 格式化日志与 async/await Promise 微任务排空', () async {
    final res = await CodeSandboxRunner.runJavaScript(
      '''
      console.log({ a: 1, arr: [2, 3] });
      (async () => {
        const v = await Promise.resolve(21);
        console.log('async_ok', { v });
        return v * 2;
      })();
      ''',
    );
    expect(res.success, isTrue, reason: 'stderr=${res.stderr}');
    expect(res.stdout, contains('"a": 1'));
    expect(res.stdout, contains('async_ok'));
    expect(res.stdout, contains('"v": 21'));
    expect(res.returnValue, '42');
  });

  test('JS 执行器死循环超时熔断且不误改字符串字面量', () async {
    const literal = 'const s = "while (true) {}"; console.log(s);';
    final guardedLiteral = JsSandboxExecutor.instrumentLoopGuards(literal);
    expect(guardedLiteral, contains('"while (true) {}"'));

    const regexSample = r'const re = /"while (true) {"/g; console.log(10 / 2);';
    final guardedRegex = JsSandboxExecutor.instrumentLoopGuards(regexSample);
    expect(guardedRegex, contains(r'/"while (true) {"/g'));
    expect(guardedRegex, isNot(contains('__wbTick')));

    final sw = Stopwatch()..start();
    final res = await CodeSandboxRunner.runJavaScript(
      'while (true) {}',
      timeout: const Duration(milliseconds: 400),
    );
    sw.stop();
    expect(res.success, isFalse);
    expect(res.stderr, anyOf(contains('超时'), contains('熔断')));
    expect(sw.elapsedMilliseconds, lessThan(2500));

    final braceless = await CodeSandboxRunner.runJavaScript(
      'let i = 0; while (true) i++;',
      timeout: const Duration(milliseconds: 400),
    );
    expect(braceless.success, isFalse);
    expect(braceless.stderr, anyOf(contains('超时'), contains('熔断')));
  });

  test('桌面本机 Python / Go / Java 执行器支持 UTF-8 中文输出无乱码', () async {
    if (!Platform.isWindows) return;
    final probes = await CodeEnvironmentProbe.probeAll(const CodeEnvironmentConfig());

    if (probes[CodeLanguage.python]?.availableLocally == true) {
      final py = await CodeSandboxRunner.execute(
        language: CodeLanguage.python,
        code: 'print("你好Python")',
        config: const CodeEnvironmentConfig(),
      );
      expect(py.success, isTrue, reason: py.stderr);
      expect(py.stdout, contains('你好Python'));
    }

    if (probes[CodeLanguage.go]?.availableLocally == true) {
      final go = await CodeSandboxRunner.execute(
        language: CodeLanguage.go,
        code: 'package main\nimport "fmt"\nfunc main(){ fmt.Println("你好Go") }',
        config: const CodeEnvironmentConfig(),
      );
      expect(go.success, isTrue, reason: go.stderr);
      expect(go.stdout, contains('你好Go'));
    }

    if (probes[CodeLanguage.java]?.availableLocally == true) {
      final java = await CodeSandboxRunner.execute(
        language: CodeLanguage.java,
        code: 'public class Main { public static void main(String[] args) { System.out.println("你好Java"); } }',
        config: const CodeEnvironmentConfig(),
      );
      expect(java.success, isTrue, reason: java.stderr);
      expect(java.stdout, contains('你好Java'));
    }
  });
}
