import 'dart:async';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../../core/kernel/browser_debug_bridge.dart';

/// 将 `DslWebEmbedWidget` 活跃 WebView 标签挂载到 `BrowserDebugBridge`（默认关闭零注入开销）
class DslWebDebugAttach {
  Object? _token;

  void attach(
    InAppWebViewController ctrl, {
    required String url,
    String title = '',
  }) {
    detach();
    ctrl.addJavaScriptHandler(
      handlerName: 'mohaiBrowserDebug',
      callback: (args) {
        if (!BrowserDebugBridge.instance.captureEnabled) return null;
        if (args.isEmpty || args.first is! Map) return null;
        final map = Map<String, dynamic>.from(args.first as Map);
        final kind = '${map['kind'] ?? ''}'.trim();
        if (kind == 'console') {
          BrowserDebugBridge.instance.recordConsole(
            level: '${map['level'] ?? 'log'}',
            message: '${map['message'] ?? ''}',
            source: '${map['source'] ?? 'page'}',
          );
        } else if (kind == 'network') {
          BrowserDebugBridge.instance.recordNetwork(
            url: '${map['url'] ?? ''}',
            method: '${map['method'] ?? 'GET'}',
            status: int.tryParse('${map['status'] ?? 0}') ?? 0,
            initiatorType: '${map['initiatorType'] ?? 'fetch'}',
            durationMs: int.tryParse('${map['durationMs'] ?? 0}') ?? 0,
            startTimeMs: int.tryParse('${map['startTimeMs'] ?? ''}'),
            requestHeaders: map['requestHeaders'] is Map
                ? Map<String, dynamic>.from(map['requestHeaders'] as Map)
                : null,
            responseHeaders: map['responseHeaders'] is Map
                ? Map<String, dynamic>.from(map['responseHeaders'] as Map)
                : null,
            responseBytes: int.tryParse('${map['responseBytes'] ?? 0}') ?? 0,
            requestBody: map['requestBody']?.toString(),
            responsePreview: map['responsePreview']?.toString(),
            error: map['error']?.toString(),
          );
        }
        return null;
      },
    );
    _token = BrowserDebugBridge.instance.attachTab(
      url: url,
      title: title,
      evalJs: (js) async {
        final out = await ctrl.evaluateJavascript(source: js);
        return out?.toString();
      },
      injectHook: (js) => ctrl.evaluateJavascript(source: js).then((_) {}),
    );
  }

  void onPageEvent(
    InAppWebViewController? ctrl, {
    String? url,
    String? title,
    bool injectIfEnabled = false,
  }) {
    if (_token != null) {
      if (injectIfEnabled && url != null && url.isNotEmpty) {
        BrowserDebugBridge.instance.onMainFrameNavigation(_token, url);
      }
      BrowserDebugBridge.instance.updateTabMeta(_token, url: url, title: title);
    }
    if (injectIfEnabled && ctrl != null && BrowserDebugBridge.instance.captureEnabled) {
      unawaited(ctrl.evaluateJavascript(source: BrowserDebugBridge.buildCaptureHookJs()).catchError((_) {}));
    }
  }

  void onConsoleMessage(ConsoleMessage msg) {
    if (!BrowserDebugBridge.instance.captureEnabled) return;
    final rawLv = msg.messageLevel.toString().split('.').last.toLowerCase();
    final level = switch (rawLv) {
      'warning' => 'warn',
      'error' => 'error',
      'debug' => 'debug',
      'tip' => 'info',
      _ => 'log',
    };
    BrowserDebugBridge.instance.recordConsole(
      level: level,
      message: msg.message,
      source: 'webview',
    );
  }

  void onLoadResource(LoadedResource resource) {
    if (!BrowserDebugBridge.instance.captureEnabled) return;
    final url = resource.url?.toString() ?? '';
    if (url.isEmpty) return;
    final type = resource.initiatorType?.toString().trim().toLowerCase() ?? 'resource';
    BrowserDebugBridge.instance.recordNetwork(
      url: url,
      method: 'GET',
      initiatorType: type.isEmpty ? 'resource' : type,
      durationMs: (resource.duration ?? 0).round(),
    );
  }

  void detach() {
    if (_token != null) {
      BrowserDebugBridge.instance.detachTab(_token);
      _token = null;
    }
  }
}
