import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import '../network/http_client.dart';
import 'code_environment_config.dart';
import 'code_language.dart';
import 'js_sandbox_executor.dart';

/// 代码沙箱单次运行真实结果（绝不伪造输出）
class CodeExecutionResult {
  final bool success;
  final String stdout;
  final String stderr;
  final String? returnValue;
  final int exitCode;
  final int durationMs;
  final String engineLabel;
  final bool missingEnvironment;

  const CodeExecutionResult({
    required this.success,
    this.stdout = '',
    this.stderr = '',
    this.returnValue,
    this.exitCode = 0,
    this.durationMs = 0,
    required this.engineLabel,
    this.missingEnvironment = false,
  });
}

/// 真实多语言代码编译与沙箱执行器（JS 内嵌引擎 + 桌面本机真实 CLI 编译运行 + 远端容器兜底）
class CodeSandboxRunner {
  CodeSandboxRunner._();

  static Future<CodeExecutionResult> execute({
    required CodeLanguage language,
    required String code,
    required CodeEnvironmentConfig config,
    Dio? customDio,
  }) async {
    if (code.trim().isEmpty) {
      return const CodeExecutionResult(
        success: false,
        stderr: '代码内容为空，请输入可运行代码后再试。',
        exitCode: 1,
        engineLabel: '校验器',
      );
    }

    switch (language) {
      case CodeLanguage.javascript:
        return runJavaScript(code);
      case CodeLanguage.html:
        return const CodeExecutionResult(
          success: true,
          stdout: 'HTML 已载入内嵌 WebView 实时渲染，JS 控制台日志将直接流式输出至此区域。',
          exitCode: 0,
          engineLabel: 'WebView 实时引擎',
        );
      case CodeLanguage.json:
        return _validateJson(code);
      case CodeLanguage.markdown:
        return _inspectMarkdown(code);
      case CodeLanguage.python:
      case CodeLanguage.go:
      case CodeLanguage.java:
        if (config.preferRemoteForCli && config.hasRemoteRunner) {
          return runRemote(language: language, code: code, config: config, customDio: customDio);
        }
        if (CodeEnvironmentProbe.isDesktopPlatform) {
          final local = await _runLocalProcess(language: language, code: code, config: config);
          if (!local.missingEnvironment || !config.hasRemoteRunner) {
            return local;
          }
          return runRemote(language: language, code: code, config: config, customDio: customDio);
        }
        if (config.hasRemoteRunner) {
          return runRemote(language: language, code: code, config: config, customDio: customDio);
        }
        return CodeExecutionResult(
          success: false,
          stderr: '当前平台（${Platform.operatingSystem}）无法在本地沙箱直接启动 ${language.label} 编译器。\n请在「环境配置」中填入可用的远端 Runner API 地址与鉴权密钥。',
          exitCode: 127,
          engineLabel: '${language.label} 运行检查',
          missingEnvironment: true,
        );
    }
  }

  /// 校验 JSON 语法并输出结构摘要与美化文本
  static CodeExecutionResult _validateJson(String code) {
    final sw = Stopwatch()..start();
    try {
      final decoded = jsonDecode(code);
      final pretty = const JsonEncoder.withIndent('  ').convert(decoded);
      final byteLen = utf8.encode(code).length;
      final summary = decoded is Map
          ? '顶层类型: Object · 键数: ${decoded.length} · 大小: $byteLen B'
          : (decoded is List
              ? '顶层类型: Array · 项数: ${decoded.length} · 大小: $byteLen B'
              : '顶层类型: ${decoded.runtimeType} · 大小: $byteLen B');
      sw.stop();
      return CodeExecutionResult(
        success: true,
        stdout: 'JSON 语法校验通过\n$summary',
        returnValue: pretty,
        exitCode: 0,
        durationMs: sw.elapsedMilliseconds,
        engineLabel: '内置 JSON 校验器',
      );
    } on FormatException catch (e) {
      sw.stop();
      final offset = e.offset;
      var loc = '';
      if (offset != null && offset >= 0 && offset <= code.length) {
        final prefix = code.substring(0, offset);
        final line = '\n'.allMatches(prefix).length + 1;
        final lastNl = prefix.lastIndexOf('\n');
        final col = lastNl < 0 ? offset + 1 : offset - lastNl;
        loc = ' (Ln $line, Col $col)';
      }
      return CodeExecutionResult(
        success: false,
        stderr: 'JSON 语法错误$loc: ${e.message}',
        exitCode: 1,
        durationMs: sw.elapsedMilliseconds,
        engineLabel: '内置 JSON 校验器',
      );
    }
  }

  /// 统计 Markdown 结构并提示实时预览
  static CodeExecutionResult _inspectMarkdown(String code) {
    final sw = Stopwatch()..start();
    final lines = code.replaceAll('\r\n', '\n').split('\n');
    var headings = 0;
    var codeFences = 0;
    for (final line in lines) {
      final t = line.trimLeft();
      if (RegExp(r'^#{1,6}\s+').hasMatch(t)) headings++;
      if (t.startsWith('```')) codeFences++;
    }
    final codeBlocks = codeFences ~/ 2;
    sw.stop();
    return CodeExecutionResult(
      success: true,
      stdout: 'Markdown 文档统计 · 行数: ${lines.length} · 字符: ${code.length} · 标题: $headings · 代码块: $codeBlocks\n请切至「预览视图」实时查看渲染效果。',
      exitCode: 0,
      durationMs: sw.elapsedMilliseconds,
      engineLabel: '内置 Markdown 引擎',
    );
  }

  /// 在隔离 QuickJS / JavaScriptCore 引擎中真实执行 JS 并采集 console、Promise 与返回值
  static Future<CodeExecutionResult> runJavaScript(
    String code, {
    Duration timeout = JsSandboxExecutor.defaultTimeout,
  }) =>
      JsSandboxExecutor.run(code, timeout: timeout);

  static Future<CodeExecutionResult> _runLocalProcess({
    required CodeLanguage language,
    required String code,
    required CodeEnvironmentConfig config,
  }) async {
    final sw = Stopwatch()..start();
    final tempDir = await Directory.systemTemp.createTemp('deepcloud_ide_');
    try {
      if (language == CodeLanguage.python) {
        final script = File('${tempDir.path}${Platform.pathSeparator}main.py');
        await script.writeAsString(code, encoding: utf8);
        final bins = [config.effectivePythonBin, if (config.pythonPath.trim().isEmpty) 'python3'];
        return await _execFirstAvailableBin(
          bins,
          [script.path],
          tempDir.path,
          sw,
          '本机 Python CLI',
          language,
          environment: const {'PYTHONUTF8': '1', 'PYTHONIOENCODING': 'utf-8'},
        );
      }
      if (language == CodeLanguage.go) {
        final src = File('${tempDir.path}${Platform.pathSeparator}main.go');
        await src.writeAsString(code, encoding: utf8);
        return await _execFirstAvailableBin(
          [config.effectiveGoBin],
          ['run', src.path],
          tempDir.path,
          sw,
          '本机 Go 编译器',
          language,
        );
      }
      final clsMatch = RegExp(r'public\s+class\s+([A-Za-z_][A-Za-z0-9_]*)').firstMatch(code);
      final clsName = clsMatch?.group(1) ?? 'Main';
      final javaFile = File('${tempDir.path}${Platform.pathSeparator}$clsName.java');
      await javaFile.writeAsString(code, encoding: utf8);
      final compileRes = await _execFirstAvailableBin(
        [config.effectiveJavacBin],
        ['-encoding', 'UTF-8', javaFile.path],
        tempDir.path,
        sw,
        '本机 javac 编译',
        language,
      );
      if (!compileRes.success) return compileRes;
      final runRes = await _execFirstAvailableBin(
        [config.effectiveJavaBin],
        ['-Dfile.encoding=UTF-8', '-Dsun.stdout.encoding=UTF-8', '-Dsun.stderr.encoding=UTF-8', '-cp', tempDir.path, clsName],
        tempDir.path,
        sw,
        '本机 JDK (${config.effectiveJavacBin} + ${config.effectiveJavaBin})',
        language,
      );
      return CodeExecutionResult(
        success: runRes.success,
        stdout: [compileRes.stdout, runRes.stdout].where((s) => s.trim().isNotEmpty).join('\n'),
        stderr: [compileRes.stderr, runRes.stderr].where((s) => s.trim().isNotEmpty).join('\n'),
        exitCode: runRes.exitCode,
        durationMs: sw.elapsedMilliseconds,
        engineLabel: runRes.engineLabel,
      );
    } finally {
      try {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  static Future<CodeExecutionResult> _execFirstAvailableBin(
    List<String> bins,
    List<String> args,
    String workDir,
    Stopwatch sw,
    String label,
    CodeLanguage language, {
    Map<String, String>? environment,
  }) async {
    const maxOutputBytes = 512 * 1024;
    ProcessException? lastNotFound;
    for (final bin in bins) {
      if (bin.trim().isEmpty) continue;
      Process? proc;
      try {
        proc = await Process.start(
          bin,
          args,
          workingDirectory: workDir,
          environment: environment,
        );
        final outBytes = <int>[];
        final errBytes = <int>[];
        var outTrunc = false;
        var errTrunc = false;
        final outDone = proc.stdout.listen((chunk) {
          if (outBytes.length < maxOutputBytes) {
            final take = (maxOutputBytes - outBytes.length).clamp(0, chunk.length);
            outBytes.addAll(chunk.take(take));
            if (take < chunk.length) outTrunc = true;
          } else {
            outTrunc = true;
          }
        }).asFuture<void>();
        final errDone = proc.stderr.listen((chunk) {
          if (errBytes.length < maxOutputBytes) {
            final take = (maxOutputBytes - errBytes.length).clamp(0, chunk.length);
            errBytes.addAll(chunk.take(take));
            if (take < chunk.length) errTrunc = true;
          } else {
            errTrunc = true;
          }
        }).asFuture<void>();
        final exitCode = await proc.exitCode.timeout(const Duration(seconds: 25));
        await Future.wait([outDone, errDone]).timeout(const Duration(seconds: 2), onTimeout: () => const []);
        sw.stop();
        const decoder = Utf8Codec(allowMalformed: true);
        final stdoutStr = decoder.decode(outBytes) + (outTrunc ? '\n…(输出超过 512KB 已截断)' : '');
        final stderrStr = decoder.decode(errBytes) + (errTrunc ? '\n…(错误输出超过 512KB 已截断)' : '');
        return CodeExecutionResult(
          success: exitCode == 0,
          stdout: stdoutStr,
          stderr: stderrStr,
          exitCode: exitCode,
          durationMs: sw.elapsedMilliseconds,
          engineLabel: label,
        );
      } on TimeoutException {
        try {
          proc?.kill(ProcessSignal.sigkill);
          await proc?.exitCode.timeout(const Duration(seconds: 2));
        } catch (_) {}
        sw.stop();
        return CodeExecutionResult(
          success: false,
          stderr: '执行超时（超过 25 秒上限），已中止进程。',
          exitCode: 124,
          durationMs: sw.elapsedMilliseconds,
          engineLabel: label,
        );
      } on ProcessException catch (e) {
        lastNotFound = e;
      }
    }
    sw.stop();
    return CodeExecutionResult(
      success: false,
      stderr: '未找到本机 ${language.label} 运行环境（${lastNotFound?.message ?? "未在 PATH 中"}）。\n请安装对应 SDK/解释器或在「环境配置」中指定可执行路径 / 远端 Runner。',
      exitCode: 127,
      durationMs: sw.elapsedMilliseconds,
      engineLabel: label,
      missingEnvironment: true,
    );
  }

  /// 调用用户配置的真实远端执行器 HTTP API（适配 iOS/Android 跑 Java/Go/Python）
  static Future<CodeExecutionResult> runRemote({
    required CodeLanguage language,
    required String code,
    required CodeEnvironmentConfig config,
    Dio? customDio,
  }) async {
    final sw = Stopwatch()..start();
    final url = config.remoteRunnerUrl.trim();
    if (url.isEmpty) {
      return const CodeExecutionResult(
        success: false,
        stderr: '尚未配置远端 Runner URL。',
        exitCode: 127,
        engineLabel: '远端执行器',
        missingEnvironment: true,
      );
    }
    try {
      final dio = customDio ?? AppHttpClient.instance.directDio;
      final token = config.remoteRunnerToken.trim();
      final res = await dio.post<dynamic>(
        url,
        data: {'language': language.id, 'code': code},
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            if (token.isNotEmpty) 'Authorization': 'Bearer $token',
          },
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
      sw.stop();
      final body = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
      final dataMap = body['data'] is Map ? Map<String, dynamic>.from(body['data'] as Map) : body;
      final exitCode = int.tryParse('${dataMap['exitCode'] ?? dataMap['code'] ?? 0}') ?? 0;
      return CodeExecutionResult(
        success: exitCode == 0 && (dataMap['success'] != false),
        stdout: '${dataMap['stdout'] ?? dataMap['output'] ?? ''}',
        stderr: '${dataMap['stderr'] ?? dataMap['error'] ?? ''}',
        returnValue: dataMap['returnValue']?.toString(),
        exitCode: exitCode,
        durationMs: int.tryParse('${dataMap['durationMs'] ?? sw.elapsedMilliseconds}') ?? sw.elapsedMilliseconds,
        engineLabel: '远端执行器 ($url)',
      );
    } catch (e) {
      sw.stop();
      return CodeExecutionResult(
        success: false,
        stderr: '远端执行请求失败: $e',
        exitCode: 1,
        durationMs: sw.elapsedMilliseconds,
        engineLabel: '远端执行器',
      );
    }
  }
}
