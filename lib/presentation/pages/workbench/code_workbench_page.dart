import 'dart:async';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/device/deep_breakpoints.dart';
import '../../../core/workbench/code_environment_config.dart';
import '../../../core/workbench/code_language.dart';
import '../../../core/workbench/code_sandbox_runner.dart';
import '../../../core/workbench/workbench_workspace_store.dart';
import 'code_editor_actions.dart';
import 'code_editor_pane.dart';
import 'code_env_config_dialog.dart';
import 'code_ide_console_panel.dart';
import 'code_ide_panels.dart';
import 'code_ide_toolbar.dart';
import 'code_syntax_controller.dart';
import 'workbench_file_dialogs.dart';

part 'code_workbench_file_ops_part.dart';

/// 多文件跨端代码与调试工作台（IntelliJ IDEA New UI + 零规则默认纯净主入口）
class CodeWorkbenchPage extends StatefulWidget {
  final VoidCallback? onOpenImport;
  final VoidCallback? onOpenMarket;
  final CodeEnvironmentConfig? initialConfig;
  final Map<CodeLanguage, ToolchainProbeResult>? initialProbes;
  final bool embeddedInHome;
  final Dio? customDio;

  const CodeWorkbenchPage({
    super.key,
    this.onOpenImport,
    this.onOpenMarket,
    this.initialConfig,
    this.initialProbes,
    this.embeddedInHome = false,
    this.customDio,
  });

  @override
  State<CodeWorkbenchPage> createState() => _CodeWorkbenchPageState();
}

class _CodeWorkbenchPageState extends State<CodeWorkbenchPage> {
  late List<WorkbenchFile> _files;
  late List<String> _openFileIds;
  late String _activeFileId;
  final Map<String, CodeSyntaxController> _controllers = {};
  final Map<String, UndoHistoryController> _undoControllers = {};
  final Map<String, CodeExecutionResult> _results = {};
  final List<String> _htmlConsoleLines = [];
  final ScrollController _editorScroll = ScrollController();
  final ScrollController _gutterScroll = ScrollController();
  final TextEditingController _findCtrl = TextEditingController();
  final TextEditingController _replaceCtrl = TextEditingController();
  Timer? _draftTimer;

  CodeEnvironmentConfig _config = const CodeEnvironmentConfig();
  Map<CodeLanguage, ToolchainProbeResult> _probes = {};
  bool _running = false;
  int _htmlRunRevision = 0;

  bool _desktopSidebarVisible = true;
  bool _mobileDrawerOpen = false;
  bool _dockRight = false;
  bool _consoleCollapsed = false;
  bool _forceConsoleInTightHeight = false;
  bool _showFindReplace = false;
  int _matchCount = 0;
  int _activeMatchIdx = -1;

  int _cursorLine = 1;
  int _cursorCol = 1;
  int _lineCount = 1;

  WorkbenchFile get _activeFile =>
      _files.where((f) => f.id == _activeFileId).firstOrNull ?? _files.first;

  List<WorkbenchFile> get _openFiles {
    final byId = {for (final f in _files) f.id: f};
    final out = [for (final id in _openFileIds) if (byId[id] != null) byId[id]!];
    return out.isNotEmpty ? out : [_activeFile];
  }

  @override
  void initState() {
    super.initState();
    final initial = WorkbenchWorkspaceStore.defaultState();
    _files = List.of(initial.files);
    _openFileIds = List.of(initial.openFileIds);
    _activeFileId = initial.activeFileId;
    for (final f in _files) {
      _ensureControllers(f);
    }
    _editorScroll.addListener(_syncGutterScroll);
    _recomputeStatsFor(_activeFileId);

    if (widget.initialConfig != null) _config = widget.initialConfig!;
    if (widget.initialProbes != null) _probes = widget.initialProbes!;
    _bootstrapEnvironment();
  }

  void _ensureControllers(WorkbenchFile file) {
    _controllers.putIfAbsent(
      file.id,
      () => CodeSyntaxController(language: file.language, text: file.content)
        ..addListener(() => _onEditorChanged(file.id)),
    );
    _undoControllers.putIfAbsent(file.id, UndoHistoryController.new);
  }

  Future<void> _bootstrapEnvironment() async {
    final loadedState = await WorkbenchWorkspaceStore.load();
    if (!mounted) return;
    final hasAnyDirty = _files.any((f) => f.dirty);
    if (!hasAnyDirty) {
      setState(() {
        _files = List.of(loadedState.files);
        _openFileIds = List.of(loadedState.openFileIds);
        _activeFileId = loadedState.activeFileId;
        for (final f in _files) {
          final existing = _controllers[f.id];
          if (existing == null) {
            _ensureControllers(f);
          } else if (existing.text != f.content) {
            existing.language = f.language;
            existing.text = f.content;
          }
        }
        _recomputeStatsFor(_activeFileId);
      });
    }
    if (widget.initialConfig == null) {
      final loaded = await CodeEnvironmentConfig.load();
      if (!mounted) return;
      setState(() => _config = loaded);
    }
    if (widget.initialProbes == null) {
      final probes = await CodeEnvironmentProbe.probeAll(_config);
      if (!mounted) return;
      setState(() => _probes = probes);
    }
  }

  void _onEditorChanged(String fileId) {
    final idx = _files.indexWhere((f) => f.id == fileId);
    final ctrl = _controllers[fileId];
    if (idx < 0 || ctrl == null) return;
    if (_files[idx].content != ctrl.text) {
      _files[idx] = _files[idx].copyWith(content: ctrl.text, dirty: true, updatedAtMs: DateTime.now().millisecondsSinceEpoch);
      if (fileId == _activeFileId && mounted) setState(() {});
    }
    if (fileId == _activeFileId) {
      _syncEditorStats();
      if (_showFindReplace) _refreshFindMatches(moveCursor: false);
    }
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 500), _persistWorkspace);
  }

  Future<void> _persistWorkspace() {
    return WorkbenchWorkspaceStore.save(
      WorkbenchWorkspaceState(files: _files, openFileIds: _openFileIds, activeFileId: _activeFileId),
    );
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _editorScroll.removeListener(_syncGutterScroll);
    _editorScroll.dispose();
    _gutterScroll.dispose();
    _findCtrl.dispose();
    _replaceCtrl.dispose();
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final u in _undoControllers.values) {
      u.dispose();
    }
    super.dispose();
  }

  void _refreshFindMatches({int? forceIndex, bool moveCursor = true}) {
    final ctrl = _controllers[_activeFileId]!;
    final query = _findCtrl.text;
    final matches = ctrl.findMatches(query);
    var nextIdx = forceIndex ?? (matches.isEmpty ? -1 : 0);
    if (matches.isNotEmpty) {
      nextIdx = ((nextIdx % matches.length) + matches.length) % matches.length;
      if (moveCursor) {
        final hit = matches[nextIdx];
        ctrl.selection = TextSelection(baseOffset: hit.start, extentOffset: hit.end);
      }
    } else {
      nextIdx = -1;
    }
    ctrl.searchHighlightQuery = _showFindReplace ? query : '';
    ctrl.activeSearchMatchIndex = nextIdx;
    setState(() {
      _matchCount = matches.length;
      _activeMatchIdx = nextIdx;
    });
  }

  void _formatCurrentCode() {
    final ctrl = _controllers[_activeFileId]!;
    final formatted = CodeEditorActions.formatCode(ctrl.text, _activeFile.language);
    if (formatted != ctrl.text) {
      ctrl.value = TextEditingValue(text: formatted, selection: TextSelection.collapsed(offset: formatted.length));
    }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已格式化当前代码'), duration: Duration(seconds: 1)));
  }

  void _copyCurrentCode() {
    final text = _controllers[_activeFileId]!.text;
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已复制 ${_activeFile.name} (${text.length} 字符)'), duration: const Duration(seconds: 1)));
  }

  void _syncGutterScroll() {
    if (!_gutterScroll.hasClients || !_editorScroll.hasClients) return;
    final target = _editorScroll.offset.clamp(0.0, _gutterScroll.position.maxScrollExtent);
    if ((_gutterScroll.offset - target).abs() > 0.5) _gutterScroll.jumpTo(target);
  }

  void _syncEditorStats() {
    if (!mounted) return;
    final ctrl = _controllers[_activeFileId];
    if (ctrl == null) return;
    final (line, col, total) = CodeEditorActions.calcCursorStats(ctrl);
    if (line != _cursorLine || col != _cursorCol || total != _lineCount) {
      setState(() {
        _cursorLine = line;
        _cursorCol = col;
        _lineCount = total;
      });
    }
  }

  void _recomputeStatsFor(String fileId) {
    final ctrl = _controllers[fileId];
    if (ctrl == null) return;
    final (line, col, total) = CodeEditorActions.calcCursorStats(ctrl);
    _cursorLine = line;
    _cursorCol = col;
    _lineCount = total;
  }

  Future<void> _openEnvConfig() async {
    final updated = await CodeEnvConfigDialog.show(context, current: _config, probes: _probes);
    if (updated == null) return;
    await CodeEnvironmentConfig.save(updated);
    if (!mounted) return;
    setState(() => _config = updated);
    final probes = await CodeEnvironmentProbe.probeAll(_config);
    if (mounted) setState(() => _probes = probes);
  }

  Future<void> _runCurrentCode() async {
    final file = _activeFile;
    final code = _controllers[file.id]!.text;
    setState(() {
      _running = true;
      _consoleCollapsed = false;
      _forceConsoleInTightHeight = true;
      if (file.language == CodeLanguage.html) {
        _htmlConsoleLines.clear();
        _htmlRunRevision += 1;
      }
    });
    final result = await CodeSandboxRunner.execute(language: file.language, code: code, config: _config, customDio: widget.customDio);
    if (!mounted) return;
    setState(() {
      _running = false;
      _results[file.id] = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final active = _activeFile;
    final activeCtrl = _controllers[active.id]!;
    final htmlFile = _files.where((f) => f.language == CodeLanguage.html).firstOrNull;
    final htmlContent = active.language == CodeLanguage.html
        ? activeCtrl.text
        : (htmlFile != null ? (_controllers[htmlFile.id]?.text ?? htmlFile.content) : '');

    final body = SafeArea(
      top: !widget.embeddedInHome,
      child: LayoutBuilder(
        builder: (context, rootConstraints) {
          final isWide = rootConstraints.maxWidth >= DeepBreakpoints.mediumMax;
          return Column(
            children: [
              IdeaTopMainToolbar(
                selectedLang: active.language,
                probe: _probes[active.language],
                running: _running,
                sidebarOpen: isWide ? _desktopSidebarVisible : _mobileDrawerOpen,
                isCompact: !isWide,
                onToggleSidebar: () => setState(() => isWide ? _desktopSidebarVisible = !_desktopSidebarVisible : _mobileDrawerOpen = !_mobileDrawerOpen),
                onSelectLanguage: (lang) => _selectFile(WorkbenchWorkspaceStore.builtInId(lang)),
                onRun: _runCurrentCode,
                onOpenEnvConfig: _openEnvConfig,
                onOpenImport: widget.onOpenImport,
                onOpenMarket: widget.onOpenMarket,
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bodyConstraints) {
                    final isPhone = bodyConstraints.maxWidth < 600;
                    final isTightHeight = bodyConstraints.maxHeight < 340;
                    final effectiveCollapsed = _consoleCollapsed || (isTightHeight && !_forceConsoleInTightHeight);
                    final consoleHeight = effectiveCollapsed ? 34.0 : (bodyConstraints.maxHeight * (isPhone ? 0.36 : 0.34)).clamp(120.0, 260.0);

                    final editorArea = CodeEditorPane(
                      openFiles: _openFiles,
                      activeFile: active,
                      controller: activeCtrl,
                      undoController: _undoControllers[active.id]!,
                      editorScroll: _editorScroll,
                      gutterScroll: _gutterScroll,
                      findController: _findCtrl,
                      replaceController: _replaceCtrl,
                      lineCount: _lineCount,
                      isPhone: isPhone,
                      showQuickBar: !isTightHeight,
                      showFindReplace: _showFindReplace,
                      matchCount: _matchCount,
                      activeMatchIdx: _activeMatchIdx,
                      onSelectFile: _selectFile,
                      onCloseFile: _closeTab,
                      onCreateFile: _createFile,
                      onSaveLocalFile: _saveCurrentFile,
                      onExportLocalFile: _exportCurrentFileToDisk,
                      onToggleFindBar: () {
                        setState(() => _showFindReplace = !_showFindReplace);
                        _refreshFindMatches(moveCursor: _showFindReplace);
                      },
                      onFormatCode: _formatCurrentCode,
                      onCopyCode: _copyCurrentCode,
                      onResetTemplate: () async {
                        activeCtrl.text = active.language.defaultTemplate;
                        setState(() => _recomputeStatsFor(active.id));
                        await _persistWorkspace();
                      },
                      onQueryChanged: (_) => _refreshFindMatches(),
                      onPrevMatch: () => _refreshFindMatches(forceIndex: _activeMatchIdx - 1),
                      onNextMatch: () => _refreshFindMatches(forceIndex: _activeMatchIdx + 1),
                      onReplace: () {
                        CodeEditorActions.replaceCurrent(activeCtrl, _findCtrl.text, _replaceCtrl.text, _activeMatchIdx);
                        _refreshFindMatches(forceIndex: _activeMatchIdx);
                      },
                      onReplaceAll: () {
                        final count = CodeEditorActions.replaceAll(activeCtrl, _findCtrl.text, _replaceCtrl.text);
                        _refreshFindMatches(moveCursor: false);
                        if (count > 0) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已替换 $count 处匹配'), duration: const Duration(seconds: 1)));
                      },
                      onCloseFind: () {
                        setState(() => _showFindReplace = false);
                        _refreshFindMatches(moveCursor: false);
                      },
                    );
                    final consolePane = IdeaRunConsolePanel(
                      activeFileName: active.name,
                      selectedLang: active.language,
                      currentCode: activeCtrl.text,
                      running: _running,
                      result: _results[active.id],
                      htmlConsoleLines: _htmlConsoleLines,
                      htmlRunRevision: _htmlRunRevision,
                      htmlCode: htmlContent,
                      dockRight: isWide && _dockRight,
                      collapsed: isWide && _dockRight ? false : effectiveCollapsed,
                      isCompact: !isWide,
                      customDio: widget.customDio,
                      onClearConsole: () => setState(() {
                        _results.remove(active.id);
                        _htmlConsoleLines.clear();
                      }),
                      onToggleDockRight: isWide ? () => setState(() { _dockRight = !_dockRight; _consoleCollapsed = false; }) : null,
                      onToggleCollapsed: () => setState(() { final n = !effectiveCollapsed; _consoleCollapsed = n; _forceConsoleInTightHeight = !n; }),
                      onOpenEnvConfig: _openEnvConfig,
                      onHtmlConsoleLog: (level, message) {
                        if (!mounted) return;
                        setState(() {
                          _htmlConsoleLines.add('[$level] $message');
                          if (_htmlConsoleLines.length > 200) _htmlConsoleLines.removeAt(0);
                        });
                      },
                      onSaveHttpResponseAsFile: (suggestedName, content) {
                        _addCustomFile(WorkbenchWorkspaceStore.createCustomFile(suggestedName, initialContent: content));
                      },
                    );

                    final centerAndConsole = (isWide && _dockRight)
                        ? Row(children: [Expanded(flex: 6, child: editorArea), Expanded(flex: 4, child: consolePane)])
                        : Column(children: [Expanded(child: editorArea), SizedBox(height: consoleHeight, child: consolePane)]);

                    final sidebar = IdeaProjectSidebar(
                      files: _files,
                      activeFileId: active.id,
                      probes: _probes,
                      onSelectFile: (id) => _selectFile(id, closeMobileDrawer: !isWide),
                      onCreateFile: _createFile,
                      onOpenLocalFile: _openLocalFile,
                      onRenameFile: _renameFile,
                      onDeleteFile: _deleteFile,
                    );
                    if (isWide) return Row(children: [if (_desktopSidebarVisible) sidebar, Expanded(child: centerAndConsole)]);
                    return Stack(children: [
                      Positioned.fill(child: centerAndConsole),
                      if (_mobileDrawerOpen) ...[
                        Positioned.fill(child: GestureDetector(onTap: () => setState(() => _mobileDrawerOpen = false), child: Container(color: Colors.black54))),
                        Positioned(top: 0, bottom: 0, left: 0, width: math.min(260.0, bodyConstraints.maxWidth * 0.78), child: Material(color: IdeaPalette.panelBg, elevation: 12, child: sidebar)),
                      ],
                    ]);
                  },
                ),
              ),
              IdeaStatusBar(selectedLang: active.language, probe: _probes[active.language], lastResult: _results[active.id], line: _cursorLine, column: _cursorCol),
            ],
          );
        },
      ),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _saveCurrentFile,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          setState(() => _showFindReplace = true);
          _refreshFindMatches(moveCursor: true);
        },
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _runCurrentCode,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _createFile,
      },
      child: Scaffold(backgroundColor: IdeaPalette.frameBg, body: body),
    );
  }
}
