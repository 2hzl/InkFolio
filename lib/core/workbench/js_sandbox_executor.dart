import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import '../engine/js_engine/js_engine_runtime_factory.dart';
import 'code_sandbox_runner.dart';
import 'js_loop_guard_instrumenter.dart';

/// 全端隔离 JS 沙箱执行器（后台 Isolate + 循环护卫熔断 + 对象格式化 + Promise 微任务排空）
class JsSandboxExecutor {
  JsSandboxExecutor._();

  static const Duration defaultTimeout = Duration(seconds: 5);

  /// 词法级注入循环超时护卫（委托 `JsLoopGuardInstrumenter`）
  static String instrumentLoopGuards(String code) => JsLoopGuardInstrumenter.instrument(code);

  /// 在独立后台 Isolate 中执行 JS 代码（支持对象 JSON 日志、async/await 微任务与超时熔断）
  static Future<CodeExecutionResult> run(
    String code, {
    Duration timeout = defaultTimeout,
  }) async {
    final guarded = instrumentLoopGuards(code);
    if (kIsWeb) {
      return _executeInCurrentIsolate(guarded, timeout.inMilliseconds);
    }

    final sw = Stopwatch()..start();
    final port = ReceivePort();
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn<List<dynamic>>(
        _isolateEntry,
        [port.sendPort, guarded, timeout.inMilliseconds],
        errorsAreFatal: true,
      );
      final raw = await port.first.timeout(timeout + const Duration(milliseconds: 500));
      sw.stop();
      if (raw is Map) {
        return CodeExecutionResult(
          success: raw['success'] == true,
          stdout: '${raw['stdout'] ?? ''}',
          stderr: '${raw['stderr'] ?? ''}',
          returnValue: raw['returnValue'] as String?,
          exitCode: (raw['exitCode'] as int?) ?? 0,
          durationMs: (raw['durationMs'] as int?) ?? sw.elapsedMilliseconds,
          engineLabel: '内置脚本引擎',
        );
      }
      return CodeExecutionResult(
        success: false,
        stderr: '沙箱返回格式异常',
        exitCode: 1,
        durationMs: sw.elapsedMilliseconds,
        engineLabel: '内置脚本引擎',
      );
    } on TimeoutException {
      sw.stop();
      isolate?.kill(priority: Isolate.immediate);
      return CodeExecutionResult(
        success: false,
        stderr: '执行超时（超过 ${timeout.inMilliseconds}ms，已强制熔断终止）',
        exitCode: 124,
        durationMs: sw.elapsedMilliseconds,
        engineLabel: '内置脚本引擎',
      );
    } catch (e) {
      sw.stop();
      return CodeExecutionResult(
        success: false,
        stderr: '沙箱执行异常: $e',
        exitCode: 1,
        durationMs: sw.elapsedMilliseconds,
        engineLabel: '内置脚本引擎',
      );
    } finally {
      port.close();
      isolate?.kill(priority: Isolate.immediate);
    }
  }

  static void _isolateEntry(List<dynamic> args) {
    final sendPort = args[0] as SendPort;
    final guardedCode = args[1] as String;
    final timeoutMs = args[2] as int;
    final res = _executeInCurrentIsolate(guardedCode, timeoutMs);
    sendPort.send({
      'success': res.success,
      'stdout': res.stdout,
      'stderr': res.stderr,
      'returnValue': res.returnValue,
      'exitCode': res.exitCode,
      'durationMs': res.durationMs,
    });
  }

  static CodeExecutionResult _executeInCurrentIsolate(String guardedCode, int timeoutMs) {
    final sw = Stopwatch()..start();
    final runtime = JsEngineRuntimeFactory.createSafeJsRuntime();
    try {
      final setup = '''
(function (g) {
  g.__wb_logs = [];
  g.__wbDeadline = Date.now() + $timeoutMs;
  g.__wbSteps = 0;
  g.__wbTick = function () {
    if ((++g.__wbSteps & 4095) === 0 && Date.now() > g.__wbDeadline) {
      throw new Error('执行超时（检测到死循环或耗时过长，已熔断）');
    }
  };
  g.__wbFmt = function (v) {
    if (v === undefined) return 'undefined';
    if (v === null) return 'null';
    if (typeof v === 'string') return v;
    if (typeof v === 'number' || typeof v === 'boolean' || typeof v === 'bigint') return String(v);
    if (v instanceof Error) {
      var head = (v.name || 'Error') + ': ' + (v.message || '');
      return v.stack ? (head + '\\n' + v.stack) : head;
    }
    try {
      var seen = [];
      return JSON.stringify(v, function (k, val) {
        if (val && typeof val === 'object') {
          if (seen.indexOf(val) >= 0) return '[Circular]';
          seen.push(val);
        }
        return val;
      }, 2);
    } catch (_) {
      return String(v);
    }
  };
  function _push(prefix, args) {
    var parts = [];
    for (var i = 0; i < args.length; i++) parts.push(g.__wbFmt(args[i]));
    g.__wb_logs.push(prefix + parts.join(' '));
  }
  g.console = {
    log: function () { _push('', arguments); },
    info: function () { _push('[INFO] ', arguments); },
    warn: function () { _push('[WARN] ', arguments); },
    error: function () { _push('[ERROR] ', arguments); }
  };
  g.__wbState = { done: false, ok: true, value: null, error: '' };
  g.__wbRun = function (src) {
    try {
      var res = (0, eval)(src);
      if (res && (typeof res === 'object' || typeof res === 'function') && typeof res.then === 'function') {
        res.then(
          function (v) { g.__wbState = { done: true, ok: true, value: v, error: '' }; },
          function (e) { g.__wbState = { done: true, ok: false, value: null, error: g.__wbFmt(e) }; }
        );
      } else {
        g.__wbState = { done: true, ok: true, value: res, error: '' };
      }
    } catch (e) {
      g.__wbState = { done: true, ok: false, value: null, error: g.__wbFmt(e) };
    }
  };
})(typeof globalThis !== 'undefined' ? globalThis : this);
''';
      runtime.evaluate(setup);
      final encoded = jsonEncode(guardedCode);
      final evalRes = runtime.evaluate('globalThis.__wbRun($encoded);');
      if (evalRes.isError) {
        sw.stop();
        return CodeExecutionResult(
          success: false,
          stdout: _readLogs(runtime),
          stderr: evalRes.stringResult,
          exitCode: 1,
          durationMs: sw.elapsedMilliseconds,
          engineLabel: '内置脚本引擎',
        );
      }

      final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
      for (var i = 0; i < 64; i++) {
        runtime.executePendingJob();
        final doneRaw = runtime.evaluate('String(globalThis.__wbState.done)').stringResult;
        if (doneRaw == 'true') break;
        if (DateTime.now().isAfter(deadline)) {
          sw.stop();
          return CodeExecutionResult(
            success: false,
            stdout: _readLogs(runtime),
            stderr: '异步执行超时（超过 ${timeoutMs}ms，Promise 未完成）',
            exitCode: 124,
            durationMs: sw.elapsedMilliseconds,
            engineLabel: '内置脚本引擎',
          );
        }
      }
      for (var i = 0; i < 8; i++) {
        runtime.executePendingJob();
      }
      sw.stop();

      final logs = _readLogs(runtime);
      final stateRaw = runtime.evaluate(
        'JSON.stringify({ ok: globalThis.__wbState.ok, done: globalThis.__wbState.done, error: globalThis.__wbState.error, value: (globalThis.__wbState.value === undefined || globalThis.__wbState.value === null) ? null : globalThis.__wbFmt(globalThis.__wbState.value) })',
      ).stringResult;
      final state = jsonDecode(stateRaw) as Map<String, dynamic>;
      if (state['done'] != true) {
        return CodeExecutionResult(
          success: false,
          stdout: logs,
          stderr: '异步执行未在限定周期内完成',
          exitCode: 124,
          durationMs: sw.elapsedMilliseconds,
          engineLabel: '内置脚本引擎',
        );
      }
      if (state['ok'] != true) {
        return CodeExecutionResult(
          success: false,
          stdout: logs,
          stderr: '${state['error'] ?? '执行失败'}',
          exitCode: 1,
          durationMs: sw.elapsedMilliseconds,
          engineLabel: '内置脚本引擎',
        );
      }
      final rawVal = state['value']?.toString();
      final retVal = (rawVal == null || rawVal.isEmpty || rawVal == 'null' || rawVal == 'undefined') ? null : rawVal;
      return CodeExecutionResult(
        success: true,
        stdout: logs,
        returnValue: retVal,
        exitCode: 0,
        durationMs: sw.elapsedMilliseconds,
        engineLabel: '内置脚本引擎',
      );
    } catch (e) {
      sw.stop();
      return CodeExecutionResult(
        success: false,
        stderr: '$e',
        exitCode: 1,
        durationMs: sw.elapsedMilliseconds,
        engineLabel: '内置脚本引擎',
      );
    } finally {
      try {
        runtime.dispose();
      } catch (_) {}
    }
  }

  static String _readLogs(dynamic runtime) {
    try {
      final raw = runtime.evaluate('JSON.stringify(globalThis.__wb_logs || [])').stringResult as String;
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded.map((e) => '$e').join('\n');
    } catch (_) {}
    return '';
  }
}
