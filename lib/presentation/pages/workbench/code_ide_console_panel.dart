import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../core/workbench/code_language.dart';
import '../../../core/workbench/code_sandbox_runner.dart';
import '../../components/tv_focusable_card.dart';
import 'code_html_preview_pane.dart';
import 'code_ide_panels.dart';
import 'code_ide_toolbar.dart';
import 'workbench_http_debugger_pane.dart';
import 'workbench_markdown_preview.dart';
import 'workbench_regex_dom_tester_pane.dart';

enum _DockTab { output, http, tester }

/// IDEA 底部 / 右侧可折叠三合一工具坞（输出/实时预览 | HTTP 调试 | 正则/DOM/XPath）
class IdeaRunConsolePanel extends StatefulWidget {
  final String activeFileName;
  final CodeLanguage selectedLang;
  final String currentCode;
  final bool running;
  final CodeExecutionResult? result;
  final List<String> htmlConsoleLines;
  final int htmlRunRevision;
  final String htmlCode;
  final bool dockRight;
  final bool collapsed;
  final bool isCompact;
  final Dio? customDio;
  final VoidCallback onClearConsole;
  final VoidCallback? onToggleDockRight;
  final VoidCallback? onToggleCollapsed;
  final VoidCallback onOpenEnvConfig;
  final void Function(String level, String message) onHtmlConsoleLog;
  final void Function(String suggestedName, String content)? onSaveHttpResponseAsFile;

  const IdeaRunConsolePanel({
    super.key,
    required this.activeFileName,
    required this.selectedLang,
    required this.currentCode,
    required this.running,
    required this.result,
    required this.htmlConsoleLines,
    required this.htmlRunRevision,
    required this.htmlCode,
    required this.dockRight,
    required this.collapsed,
    required this.isCompact,
    this.customDio,
    required this.onClearConsole,
    this.onToggleDockRight,
    this.onToggleCollapsed,
    required this.onOpenEnvConfig,
    required this.onHtmlConsoleLog,
    this.onSaveHttpResponseAsFile,
  });

  @override
  State<IdeaRunConsolePanel> createState() => _IdeaRunConsolePanelState();
}

class _IdeaRunConsolePanelState extends State<IdeaRunConsolePanel> {
  _DockTab _dockTab = _DockTab.output;
  bool _showPreview = true;

  @override
  Widget build(BuildContext context) {
    final res = widget.result;
    final hasHtml = widget.selectedLang == CodeLanguage.html;
    final hasMd = widget.selectedLang == CodeLanguage.markdown;
    final hasPreview = hasHtml || hasMd;

    return Container(
      decoration: BoxDecoration(
        color: IdeaPalette.frameBg,
        border: Border(
          top: widget.dockRight ? BorderSide.none : const BorderSide(color: IdeaPalette.border, width: 1),
          left: widget.dockRight ? const BorderSide(color: IdeaPalette.border, width: 1) : BorderSide.none,
        ),
      ),
      child: Column(
        children: [
          Container(
            height: 34,
            color: IdeaPalette.panelBg,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        const Icon(Icons.terminal_rounded, size: 14, color: IdeaPalette.accentBlue),
                        const SizedBox(width: 5),
                        Text(
                          'Run: ${widget.activeFileName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: IdeaPalette.textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        if (res != null && _dockTab == _DockTab.output) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: (res.success ? IdeaPalette.runGreen : IdeaPalette.errRed).withOpacity(0.16),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'exit=${res.exitCode} · ${res.durationMs}ms',
                              style: TextStyle(color: res.success ? IdeaPalette.runGreen : IdeaPalette.errRed, fontSize: 10.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        _DockTabPill(label: '输出', active: _dockTab == _DockTab.output, onTap: () => setState(() => _dockTab = _DockTab.output)),
                        const SizedBox(width: 4),
                        _DockTabPill(label: 'HTTP 调试', active: _dockTab == _DockTab.http, onTap: () => setState(() => _dockTab = _DockTab.http)),
                        const SizedBox(width: 4),
                        _DockTabPill(label: '正则 / DOM', active: _dockTab == _DockTab.tester, onTap: () => setState(() => _dockTab = _DockTab.tester)),
                      ],
                    ),
                  ),
                ),
                if (hasPreview && !widget.collapsed && _dockTab == _DockTab.output) ...[
                  const SizedBox(width: 4),
                  _MiniTabSwitch(
                    label: _showPreview ? '预览视图' : 'Console',
                    icon: _showPreview ? Icons.web_rounded : Icons.article_outlined,
                    onTap: () => setState(() => _showPreview = !_showPreview),
                  ),
                ],
                if (!widget.isCompact && widget.onToggleDockRight != null) ...[
                  const SizedBox(width: 4),
                  IdeaIconAction(
                    icon: widget.dockRight ? Icons.horizontal_split_outlined : Icons.vertical_split_outlined,
                    size: 15,
                    tooltip: widget.dockRight ? '停靠底部' : '停靠右侧',
                    onTap: widget.onToggleDockRight!,
                  ),
                ],
                if (_dockTab == _DockTab.output) ...[
                  const SizedBox(width: 2),
                  IdeaIconAction(icon: Icons.delete_sweep_outlined, size: 15, tooltip: '清空输出', onTap: widget.onClearConsole),
                ],
                if (!widget.dockRight && widget.onToggleCollapsed != null) ...[
                  const SizedBox(width: 2),
                  IdeaIconAction(
                    icon: widget.collapsed ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    tooltip: widget.collapsed ? '展开控制台' : '收起控制台',
                    onTap: widget.onToggleCollapsed!,
                  ),
                ],
              ],
            ),
          ),
          if (!widget.collapsed)
            Expanded(
              child: switch (_dockTab) {
                _DockTab.http => WorkbenchHttpDebuggerPane(
                    customDio: widget.customDio,
                    onSaveResponseAsFile: widget.onSaveHttpResponseAsFile,
                  ),
                _DockTab.tester => WorkbenchRegexDomTesterPane(
                    readCurrentCode: () => widget.currentCode,
                  ),
                _DockTab.output => (hasHtml && _showPreview)
                    ? CodeHtmlPreviewPane(
                        htmlContent: widget.htmlCode,
                        runRevision: widget.htmlRunRevision,
                        onConsoleLog: widget.onHtmlConsoleLog,
                      )
                    : (hasMd && _showPreview)
                        ? WorkbenchMarkdownPreview(markdown: widget.currentCode)
                        : _ConsoleTextView(
                            activeFileName: widget.activeFileName,
                            selectedLang: widget.selectedLang,
                            running: widget.running,
                            result: res,
                            htmlConsoleLines: widget.htmlConsoleLines,
                            onOpenEnvConfig: widget.onOpenEnvConfig,
                          ),
              },
            ),
        ],
      ),
    );
  }
}

class _DockTabPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _DockTabPill({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: active ? IdeaPalette.accentBlue.withOpacity(0.22) : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: active ? IdeaPalette.accentBlue : IdeaPalette.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? IdeaPalette.accentBlue : IdeaPalette.textMuted,
            fontSize: 10.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ConsoleTextView extends StatelessWidget {
  final String activeFileName;
  final CodeLanguage selectedLang;
  final bool running;
  final CodeExecutionResult? result;
  final List<String> htmlConsoleLines;
  final VoidCallback onOpenEnvConfig;

  const _ConsoleTextView({
    required this.activeFileName,
    required this.selectedLang,
    required this.running,
    required this.result,
    required this.htmlConsoleLines,
    required this.onOpenEnvConfig,
  });

  @override
  Widget build(BuildContext context) {
    final res = result;
    return Container(
      width: double.infinity,
      color: IdeaPalette.frameBg,
      padding: const EdgeInsets.all(10),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (running)
              Text(
                '正在运行 $activeFileName ...',
                style: const TextStyle(color: IdeaPalette.accentBlue, fontFamily: 'monospace', fontSize: 12.5),
              )
            else if (res == null && htmlConsoleLines.isEmpty)
              Text(
                '点击右上角「编译运行」执行真实 ${selectedLang.label} 文件。'
                '\nJavaScript / JSON / Markdown 全平台内置直跑；Python / Go / Java 在桌面端调用本机工具链，移动端可配置远端 Runner。',
                style: const TextStyle(color: IdeaPalette.textMuted, fontFamily: 'monospace', fontSize: 12, height: 1.5),
              )
            else ...[
              if (res != null) ...[
                Text(
                  '[${res.engineLabel}] Process finished with exit code ${res.exitCode} (${res.durationMs}ms)',
                  style: TextStyle(
                    color: res.success ? IdeaPalette.runGreen : IdeaPalette.errRed,
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                if (res.stdout.isNotEmpty)
                  SelectableText(res.stdout, style: const TextStyle(color: IdeaPalette.textPrimary, fontFamily: 'monospace', fontSize: 12.5, height: 1.45)),
                if (res.returnValue != null && res.returnValue!.isNotEmpty)
                  SelectableText('=> ${res.returnValue}', style: const TextStyle(color: Color(0xFF6AAB73), fontFamily: 'monospace', fontSize: 12.5, height: 1.45)),
                if (res.stderr.isNotEmpty)
                  SelectableText(res.stderr, style: const TextStyle(color: IdeaPalette.errRed, fontFamily: 'monospace', fontSize: 12.5, height: 1.45)),
                if (res.missingEnvironment) ...[
                  const SizedBox(height: 10),
                  TvFocusable(
                    borderRadius: BorderRadius.circular(6),
                    onTap: onOpenEnvConfig,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: IdeaPalette.warnAmber.withOpacity(0.14),
                        border: Border.all(color: IdeaPalette.warnAmber.withOpacity(0.45)),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        '未检测到可用运行时/编译器 · 点击打开环境配置',
                        style: TextStyle(color: IdeaPalette.warnAmber, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ],
              if (htmlConsoleLines.isNotEmpty)
                SelectableText(htmlConsoleLines.join('\n'), style: const TextStyle(color: IdeaPalette.textPrimary, fontFamily: 'monospace', fontSize: 12, height: 1.45)),
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniTabSwitch extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _MiniTabSwitch({required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      borderRadius: BorderRadius.circular(4),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: IdeaPalette.frameBg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: IdeaPalette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: IdeaPalette.accentBlue),
            const SizedBox(width: 4),
            Text(label, style: const TextStyle(color: IdeaPalette.textPrimary, fontSize: 10.5)),
          ],
        ),
      ),
    );
  }
}
