import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../core/network/http_client.dart';
import 'code_ide_panels.dart';

/// 代码工作台内置轻量 HTTP 接口调试面板（支持 JSON 美化与保存为工作区文件）
class WorkbenchHttpDebuggerPane extends StatefulWidget {
  final Dio? customDio;
  final void Function(String suggestedName, String content)? onSaveResponseAsFile;

  const WorkbenchHttpDebuggerPane({
    super.key,
    this.customDio,
    this.onSaveResponseAsFile,
  });

  @override
  State<WorkbenchHttpDebuggerPane> createState() => _WorkbenchHttpDebuggerPaneState();
}

class _WorkbenchHttpDebuggerPaneState extends State<WorkbenchHttpDebuggerPane> {
  static const List<String> _methods = ['GET', 'POST', 'PUT', 'DELETE', 'HEAD'];

  String _method = 'GET';
  final _urlCtrl = TextEditingController();
  final _headersCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  bool _sending = false;
  bool _showHeaders = false;
  int? _statusCode;
  int _durationMs = 0;
  String _respBody = '';
  String _respHeaders = '';
  String? _error;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _headersCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Map<String, String> _parseHeaders() {
    final map = <String, String>{};
    for (final line in _headersCtrl.text.split('\n')) {
      final idx = line.indexOf(':');
      if (idx <= 0) continue;
      final k = line.substring(0, idx).trim();
      final v = line.substring(idx + 1).trim();
      if (k.isNotEmpty) map[k] = v;
    }
    return map;
  }

  Future<void> _sendRequest() async {
    final url = _urlCtrl.text.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      setState(() => _error = '请输入以 http:// 或 https:// 开头的完整 URL');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final sw = Stopwatch()..start();
    try {
      final dio = widget.customDio ?? AppHttpClient.instance.directDio;
      final headers = _parseHeaders();
      final hasBody = _method == 'POST' || _method == 'PUT';
      final resp = await dio
          .request<String>(
            url,
            data: hasBody && _bodyCtrl.text.trim().isNotEmpty ? _bodyCtrl.text : null,
            options: Options(
              method: _method,
              headers: headers.isEmpty ? null : headers,
              responseType: ResponseType.plain,
              sendTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 15),
              validateStatus: (_) => true,
            ),
          )
          .timeout(const Duration(seconds: 15));
      sw.stop();
      final raw = resp.data ?? '';
      var formatted = raw;
      try {
        if (raw.trimLeft().startsWith('{') || raw.trimLeft().startsWith('[')) {
          formatted = const JsonEncoder.withIndent('  ').convert(jsonDecode(raw));
        }
      } catch (_) {}
      final hLines = <String>[];
      resp.headers.forEach((k, v) => hLines.add('$k: ${v.join(', ')}'));
      if (!mounted) return;
      setState(() {
        _sending = false;
        _statusCode = resp.statusCode;
        _durationMs = sw.elapsedMilliseconds;
        _respBody = formatted;
        _respHeaders = hLines.join('\n');
      });
    } catch (e) {
      sw.stop();
      if (!mounted) return;
      setState(() {
        _sending = false;
        _statusCode = null;
        _durationMs = sw.elapsedMilliseconds;
        _error = '请求失败: $e';
      });
    }
  }

  String _suggestFileName() {
    final trimmed = _respBody.trimLeft();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) return 'response.json';
    if (trimmed.startsWith('<')) return 'response.html';
    return 'response.txt';
  }

  Color _statusColor(int code) {
    if (code >= 200 && code < 300) return IdeaPalette.runGreen;
    if (code >= 400 && code < 500) return IdeaPalette.warnAmber;
    if (code >= 500) return IdeaPalette.errRed;
    return IdeaPalette.accentBlue;
  }

  @override
  Widget build(BuildContext context) {
    final showBodyField = _method == 'POST' || _method == 'PUT';
    return Container(
      color: IdeaPalette.frameBg,
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: IdeaPalette.panelBg,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: IdeaPalette.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _method,
                    dropdownColor: IdeaPalette.panelBg,
                    style: const TextStyle(color: IdeaPalette.accentBlue, fontSize: 11.5, fontWeight: FontWeight.w700),
                    items: [for (final m in _methods) DropdownMenuItem(value: m, child: Text(m))],
                    onChanged: (v) {
                      if (v != null) setState(() => _method = v);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: 30,
                  child: TextField(
                    key: const ValueKey('workbench_http_url_input'),
                    controller: _urlCtrl,
                    style: const TextStyle(color: IdeaPalette.textPrimary, fontSize: 12, fontFamily: 'monospace'),
                    decoration: InputDecoration(
                      hintText: 'https://httpbin.org/get',
                      hintStyle: TextStyle(color: IdeaPalette.textMuted.withOpacity(0.65), fontSize: 11.5),
                      filled: true,
                      fillColor: IdeaPalette.panelBg,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(5), borderSide: const BorderSide(color: IdeaPalette.border)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(5), borderSide: const BorderSide(color: IdeaPalette.border)),
                    ),
                    onSubmitted: (_) => _sendRequest(),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                height: 30,
                child: FilledButton(
                  key: const ValueKey('workbench_http_send_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: IdeaPalette.accentBlue,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: _sending ? null : _sendRequest,
                  child: Text(_sending ? '发送中' : '发送', style: const TextStyle(fontSize: 11.5, color: Colors.white)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 28,
                  child: TextField(
                    controller: _headersCtrl,
                    style: const TextStyle(color: IdeaPalette.textPrimary, fontSize: 11, fontFamily: 'monospace'),
                    decoration: InputDecoration(
                      hintText: 'Headers（每行 Key: Value）',
                      hintStyle: TextStyle(color: IdeaPalette.textMuted.withOpacity(0.6), fontSize: 11),
                      filled: true,
                      fillColor: IdeaPalette.panelBg,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: const BorderSide(color: IdeaPalette.border)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: const BorderSide(color: IdeaPalette.border)),
                    ),
                  ),
                ),
              ),
              if (showBodyField) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: SizedBox(
                    height: 28,
                    child: TextField(
                      controller: _bodyCtrl,
                      style: const TextStyle(color: IdeaPalette.textPrimary, fontSize: 11, fontFamily: 'monospace'),
                      decoration: InputDecoration(
                        hintText: 'Request Body（JSON/文本）',
                        hintStyle: TextStyle(color: IdeaPalette.textMuted.withOpacity(0.6), fontSize: 11),
                        filled: true,
                        fillColor: IdeaPalette.panelBg,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: const BorderSide(color: IdeaPalette.border)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: const BorderSide(color: IdeaPalette.border)),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: IdeaPalette.panelBg.withOpacity(0.45),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: IdeaPalette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_statusCode != null)
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: _statusColor(_statusCode!).withOpacity(0.18),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'HTTP $_statusCode',
                            style: TextStyle(color: _statusColor(_statusCode!), fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text('${_durationMs}ms · ${utf8.encode(_respBody).length} B', style: const TextStyle(color: IdeaPalette.textMuted, fontSize: 11)),
                        InkWell(
                          onTap: () => setState(() => _showHeaders = !_showHeaders),
                          child: Text(_showHeaders ? '查看响应体' : '查看响应头', style: const TextStyle(color: IdeaPalette.accentBlue, fontSize: 11)),
                        ),
                        if (widget.onSaveResponseAsFile != null && _respBody.isNotEmpty)
                          InkWell(
                            onTap: () => widget.onSaveResponseAsFile!(_suggestFileName(), _respBody),
                            child: const Text('保存为工作区文件', style: TextStyle(color: IdeaPalette.runGreen, fontSize: 11, fontWeight: FontWeight.w600)),
                          ),
                      ],
                    ),
                  if (_statusCode != null) const SizedBox(height: 6),
                  Expanded(
                    child: SingleChildScrollView(
                      child: SelectableText(
                        _error ?? (_statusCode == null ? '输入 URL 并点击「发送」调试 HTTP 接口（自动美化 JSON 响应）。' : (_showHeaders ? _respHeaders : _respBody)),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          height: 1.45,
                          color: _error != null ? IdeaPalette.errRed : (_statusCode == null ? IdeaPalette.textMuted : IdeaPalette.textPrimary),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
