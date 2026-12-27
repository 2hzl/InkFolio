import 'package:flutter/foundation.dart';

/// 单条脱敏的 `callRole` 跨规则调用追踪记录（不含请求参数、Cookie 或凭据）
class RoleCallTraceEntry {
  final DateTime timestamp;
  final String callerAppId;
  final String role;
  final String pipeline;
  final String providerId;
  final bool ok;
  final int durationMs;
  final bool usedFallback;
  final String error;

  const RoleCallTraceEntry({
    required this.timestamp,
    required this.callerAppId,
    required this.role,
    required this.pipeline,
    required this.providerId,
    required this.ok,
    required this.durationMs,
    this.usedFallback = false,
    this.error = '',
  });
}

/// 跨应用 `callRole` 有界内存追踪缓冲（最多保留 50 条，供作者与用户诊断）
class RoleCallTraceHub extends ChangeNotifier {
  RoleCallTraceHub._();
  static final RoleCallTraceHub instance = RoleCallTraceHub._();

  static const int maxEntries = 50;
  static const int maxErrorLength = 200;
  final List<RoleCallTraceEntry> _entries = <RoleCallTraceEntry>[];

  /// 最新记录排在最前
  List<RoleCallTraceEntry> get entries => List.unmodifiable(_entries.reversed);

  List<RoleCallTraceEntry> entriesForHost(String hostAppId) {
    final clean = hostAppId.trim();
    if (clean.isEmpty) return entries;
    return List.unmodifiable(
      _entries.reversed.where((e) => e.callerAppId == clean),
    );
  }

  void record({
    required String callerAppId,
    required String role,
    required String pipeline,
    required String providerId,
    required bool ok,
    required int durationMs,
    bool usedFallback = false,
    Object? error,
  }) {
    final cleanError = _sanitizeError(error);
    _entries.add(
      RoleCallTraceEntry(
        timestamp: DateTime.now(),
        callerAppId: callerAppId.trim(),
        role: role.trim(),
        pipeline: pipeline.trim(),
        providerId: providerId.trim(),
        ok: ok,
        durationMs: durationMs < 0 ? 0 : durationMs,
        usedFallback: usedFallback,
        error: cleanError,
      ),
    );
    while (_entries.length > maxEntries) {
      _entries.removeAt(0);
    }
    notifyListeners();
  }

  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
  }

  static final RegExp _sensitiveKvRe = RegExp(
    r'(cookie|token|authorization|secret|password|apikey|api_key|stoken|session|bearer)\s*[:=]\s*[^\s;,&]+',
    caseSensitive: false,
  );

  static String _sanitizeError(Object? err) {
    if (err == null) return '';
    var text = '$err'.replaceAll(RegExp(r'\s+'), ' ').trim();
    text = text.replaceAllMapped(_sensitiveKvRe, (m) => '${m.group(1)}=***');
    if (text.length > maxErrorLength) {
      text = '${text.substring(0, maxErrorLength)}...';
    }
    return text;
  }
}
