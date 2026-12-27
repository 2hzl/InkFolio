import 'package:flutter/material.dart';
import '../../../core/workbench/code_environment_config.dart';
import '../../../core/workbench/code_language.dart';
import '../../../core/workbench/code_sandbox_runner.dart';
import '../../../core/workbench/workbench_workspace_store.dart';
import '../../components/tv_focusable_card.dart';

export 'code_project_sidebar.dart';

/// IDEA New UI 颜色常量表（保证外部无论深浅色主题，工作台始终呈现高对比度 Darcula 视觉层级）
class IdeaPalette {
  IdeaPalette._();
  static const Color frameBg = Color(0xFF1E1F22);
  static const Color panelBg = Color(0xFF2B2D30);
  static const Color headerBg = Color(0xFF2B2D30);
  static const Color border = Color(0xFF393B40);
  static const Color divider = Color(0xFF323438);
  static const Color selectedRow = Color(0xFF2E436E);
  static const Color textPrimary = Color(0xFFDFE1E5);
  static const Color textMuted = Color(0xFF8C8F96);
  static const Color accentBlue = Color(0xFF3574F0);
  static const Color runGreen = Color(0xFF59A869);
  static const Color warnAmber = Color(0xFFF2C55C);
  static const Color errRed = Color(0xFFF75464);

  static (String badge, Color color) langBadge(CodeLanguage lang) => switch (lang) {
        CodeLanguage.javascript => ('JS', const Color(0xFFF7DF1E)),
        CodeLanguage.html => ('H5', const Color(0xFFE34F26)),
        CodeLanguage.python => ('PY', const Color(0xFF3776AB)),
        CodeLanguage.go => ('GO', const Color(0xFF00ADD8)),
        CodeLanguage.java => ('J', const Color(0xFFED8B00)),
        CodeLanguage.json => ('JN', const Color(0xFF4EC9B0)),
        CodeLanguage.markdown => ('MD', const Color(0xFF79C0FF)),
      };
}

/// IDEA 编辑器顶部多文件 Tab 标签栏与面包屑路径导航条
class IdeaEditorTabAndBreadcrumb extends StatelessWidget {
  final List<WorkbenchFile> openFiles;
  final WorkbenchFile activeFile;
  final ValueChanged<String> onSelectFile;
  final ValueChanged<String>? onCloseFile;
  final VoidCallback? onCreateFile;
  final VoidCallback? onSaveLocalFile;
  final VoidCallback? onExportLocalFile;
  final VoidCallback onResetTemplate;
  final UndoHistoryController? undoController;
  final bool findBarVisible;
  final VoidCallback? onToggleFindBar;
  final VoidCallback? onFormatCode;
  final VoidCallback? onCopyCode;

  const IdeaEditorTabAndBreadcrumb({
    super.key,
    required this.openFiles,
    required this.activeFile,
    required this.onSelectFile,
    this.onCloseFile,
    this.onCreateFile,
    this.onSaveLocalFile,
    this.onExportLocalFile,
    required this.onResetTemplate,
    this.undoController,
    this.findBarVisible = false,
    this.onToggleFindBar,
    this.onFormatCode,
    this.onCopyCode,
  });

  @override
  Widget build(BuildContext context) {
    final canClose = openFiles.length > 1 && onCloseFile != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 36,
          decoration: const BoxDecoration(
            color: IdeaPalette.panelBg,
            border: Border(bottom: BorderSide(color: IdeaPalette.divider, width: 1)),
          ),
          child: Row(
            children: [
              Expanded(
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final file in openFiles) _buildTab(file, canClose: canClose),
                  ],
                ),
              ),
              if (onCreateFile != null)
                Tooltip(
                  message: '新建标签文件',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(5),
                    onTap: onCreateFile,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      child: Icon(Icons.add_rounded, size: 16, color: IdeaPalette.textMuted),
                    ),
                  ),
                ),
              if (activeFile.isBuiltIn)
                TvFocusable(
                  borderRadius: BorderRadius.circular(6),
                  onTap: onResetTemplate,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.restart_alt_rounded, size: 14, color: IdeaPalette.textMuted),
                        SizedBox(width: 4),
                        Text('重置模板', style: TextStyle(color: IdeaPalette.textMuted, fontSize: 11.5)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: const BoxDecoration(
            color: IdeaPalette.frameBg,
            border: Border(bottom: BorderSide(color: IdeaPalette.divider, width: 0.7)),
          ),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      const Text('deepcloud-sandbox', style: TextStyle(color: IdeaPalette.textMuted, fontSize: 11)),
                      const Icon(Icons.chevron_right_rounded, size: 14, color: IdeaPalette.textMuted),
                      Text(activeFile.folder, style: const TextStyle(color: IdeaPalette.textMuted, fontSize: 11)),
                      const Icon(Icons.chevron_right_rounded, size: 14, color: IdeaPalette.textMuted),
                      Text(activeFile.name, style: const TextStyle(color: IdeaPalette.textPrimary, fontSize: 11)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              if (undoController != null)
                ValueListenableBuilder<UndoHistoryValue>(
                  valueListenable: undoController!,
                  builder: (_, val, __) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _BreadcrumbAction(
                        icon: Icons.undo_rounded,
                        tooltip: '撤销',
                        enabled: val.canUndo,
                        onTap: undoController!.undo,
                      ),
                      _BreadcrumbAction(
                        icon: Icons.redo_rounded,
                        tooltip: '重做',
                        enabled: val.canRedo,
                        onTap: undoController!.redo,
                      ),
                    ],
                  ),
                ),
              if (onSaveLocalFile != null)
                _BreadcrumbAction(
                  icon: Icons.save_outlined,
                  tooltip: '保存当前文件',
                  onTap: onSaveLocalFile!,
                ),
              if (onExportLocalFile != null)
                _BreadcrumbAction(
                  icon: Icons.download_rounded,
                  tooltip: '导出到本地磁盘',
                  onTap: onExportLocalFile!,
                ),
              if (onToggleFindBar != null)
                _BreadcrumbAction(
                  icon: findBarVisible ? Icons.search_off_rounded : Icons.search_rounded,
                  tooltip: '查找与替换',
                  active: findBarVisible,
                  onTap: onToggleFindBar!,
                ),
              if (onFormatCode != null)
                _BreadcrumbAction(
                  icon: Icons.auto_fix_high_rounded,
                  tooltip: '格式化代码',
                  onTap: onFormatCode!,
                ),
              if (onCopyCode != null)
                _BreadcrumbAction(
                  icon: Icons.copy_rounded,
                  tooltip: '复制全部代码',
                  onTap: onCopyCode!,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTab(WorkbenchFile file, {required bool canClose}) {
    final active = file.id == activeFile.id;
    final (badge, color) = IdeaPalette.langBadge(file.language);
    return TvFocusable(
      showFocusBorder: false,
      scaleMultiplier: 1.0,
      onTap: () => onSelectFile(file.id),
      builder: (_, isFocused) => Container(
        padding: const EdgeInsets.only(left: 10, right: 6),
        decoration: BoxDecoration(
          color: active ? IdeaPalette.frameBg : (isFocused ? Colors.white.withOpacity(0.06) : Colors.transparent),
          border: Border(
            right: const BorderSide(color: IdeaPalette.divider, width: 0.8),
            bottom: BorderSide(
              color: active ? IdeaPalette.accentBlue : Colors.transparent,
              width: 2.2,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(badge, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w900)),
            const SizedBox(width: 5),
            Text(
              file.name,
              style: TextStyle(
                color: active ? IdeaPalette.textPrimary : IdeaPalette.textMuted,
                fontSize: 12,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
            if (file.dirty) ...[
              const SizedBox(width: 4),
              const Text('•', style: TextStyle(color: IdeaPalette.accentBlue, fontSize: 14, height: 0.9)),
            ],
            if (canClose) ...[
              const SizedBox(width: 3),
              InkWell(
                borderRadius: BorderRadius.circular(3),
                onTap: () => onCloseFile?.call(file.id),
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.close_rounded, size: 12.5, color: IdeaPalette.textMuted),
                ),
              ),
            ] else
              const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}

/// IDEA 底部状态栏（运行状态、光标行列号、编码、语言标识）
class IdeaStatusBar extends StatelessWidget {
  final CodeLanguage selectedLang;
  final ToolchainProbeResult? probe;
  final CodeExecutionResult? lastResult;
  final int line;
  final int column;

  const IdeaStatusBar({
    super.key,
    required this.selectedLang,
    this.probe,
    this.lastResult,
    required this.line,
    required this.column,
  });

  @override
  Widget build(BuildContext context) {
    final res = lastResult;
    final leftStatus = res != null
        ? (res.success
            ? '✓ ${res.engineLabel} · ${res.durationMs}ms (exit ${res.exitCode})'
            : '✖ ${res.engineLabel} · exit ${res.exitCode}')
        : (probe?.diagnosticNote ?? 'Ready');

    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: IdeaPalette.panelBg,
        border: Border(top: BorderSide(color: IdeaPalette.border, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              leftStatus,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: res == null
                    ? IdeaPalette.textMuted
                    : (res.success ? IdeaPalette.runGreen : IdeaPalette.errRed),
              ),
            ),
          ),
          Text('Ln $line, Col $column', style: const TextStyle(color: IdeaPalette.textMuted, fontSize: 11)),
          const SizedBox(width: 14),
          const Text('UTF-8', style: TextStyle(color: IdeaPalette.textMuted, fontSize: 11)),
          const SizedBox(width: 14),
          Text(selectedLang.label, style: const TextStyle(color: IdeaPalette.textPrimary, fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _BreadcrumbAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool enabled;
  final bool active;

  const _BreadcrumbAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.enabled = true,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = !enabled
        ? IdeaPalette.textMuted.withOpacity(0.35)
        : (active ? IdeaPalette.accentBlue : IdeaPalette.textMuted);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
          child: Icon(icon, size: 15, color: color),
        ),
      ),
    );
  }
}
