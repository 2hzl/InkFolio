import 'package:flutter/material.dart';
import '../../../core/workbench/code_environment_config.dart';
import '../../../core/workbench/code_language.dart';
import '../../../core/workbench/workbench_workspace_store.dart';
import '../../components/tv_focusable_card.dart';
import 'code_ide_panels.dart';

/// IDEA 左侧 Project 工程文件树面板（支持多目录分组、新建、打开本地文件与自定义文件管理）
class IdeaProjectSidebar extends StatelessWidget {
  final List<WorkbenchFile> files;
  final String activeFileId;
  final Map<CodeLanguage, ToolchainProbeResult> probes;
  final ValueChanged<String> onSelectFile;
  final VoidCallback? onCreateFile;
  final VoidCallback? onOpenLocalFile;
  final ValueChanged<WorkbenchFile>? onRenameFile;
  final ValueChanged<WorkbenchFile>? onDeleteFile;

  const IdeaProjectSidebar({
    super.key,
    required this.files,
    required this.activeFileId,
    required this.probes,
    required this.onSelectFile,
    this.onCreateFile,
    this.onOpenLocalFile,
    this.onRenameFile,
    this.onDeleteFile,
  });

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<WorkbenchFile>>{};
    for (final f in files) {
      grouped.putIfAbsent(f.folder, () => []).add(f);
    }
    final folders = grouped.keys.toList()..sort();

    return Container(
      width: 220,
      decoration: const BoxDecoration(
        color: IdeaPalette.panelBg,
        border: Border(right: BorderSide(color: IdeaPalette.border, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: IdeaPalette.divider, width: 1)),
            ),
            child: Row(
              children: [
                const Text('Project', style: TextStyle(color: IdeaPalette.textPrimary, fontSize: 12, fontWeight: FontWeight.w700)),
                const Spacer(),
                if (onCreateFile != null)
                  Tooltip(
                    message: '新建文件',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: onCreateFile,
                      child: const Padding(
                        padding: EdgeInsets.all(3),
                        child: Icon(Icons.note_add_outlined, size: 15, color: IdeaPalette.textMuted),
                      ),
                    ),
                  ),
                if (onOpenLocalFile != null) ...[
                  const SizedBox(width: 2),
                  Tooltip(
                    message: '打开本地文件',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: onOpenLocalFile,
                      child: const Padding(
                        padding: EdgeInsets.all(3),
                        child: Icon(Icons.folder_open_rounded, size: 15, color: IdeaPalette.textMuted),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    children: [
                      Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: IdeaPalette.textMuted),
                      SizedBox(width: 2),
                      Icon(Icons.folder_rounded, size: 14, color: Color(0xFF8C8F96)),
                      SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'deepcloud-sandbox',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: IdeaPalette.textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
                for (final folder in folders) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 16, right: 6, top: 2, bottom: 4),
                    child: Row(
                      children: [
                        const Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: IdeaPalette.textMuted),
                        const SizedBox(width: 2),
                        const Icon(Icons.folder_rounded, size: 14, color: Color(0xFF59A869)),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            folder,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: IdeaPalette.textPrimary, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final file in grouped[folder]!) _buildFileNode(file),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFileNode(WorkbenchFile file) {
    final active = file.id == activeFileId;
    final (badge, color) = IdeaPalette.langBadge(file.language);
    final probe = probes[file.language];
    final ready = probe?.availableLocally ?? file.language.hasEmbeddedMobileRuntime;

    return Padding(
      padding: const EdgeInsets.only(left: 24, bottom: 2),
      child: TvFocusable(
        borderRadius: BorderRadius.circular(6),
        showFocusBorder: false,
        scaleMultiplier: 1.0,
        onTap: () => onSelectFile(file.id),
        builder: (_, isFocused) => Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: active
                ? IdeaPalette.selectedRow
                : (isFocused ? Colors.white.withOpacity(0.08) : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
            border: isFocused ? Border.all(color: IdeaPalette.accentBlue, width: 1.2) : null,
          ),
          child: Row(
            children: [
              Container(
                width: 18,
                height: 15,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(badge, style: TextStyle(color: color, fontSize: 8.5, fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? Colors.white : IdeaPalette.textPrimary,
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              if (!file.isBuiltIn && (onRenameFile != null || onDeleteFile != null))
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  iconSize: 14,
                  color: IdeaPalette.panelBg,
                  icon: const Icon(Icons.more_horiz_rounded, color: IdeaPalette.textMuted, size: 14),
                  onSelected: (v) {
                    if (v == 'rename') onRenameFile?.call(file);
                    if (v == 'delete') onDeleteFile?.call(file);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: Text('重命名', style: TextStyle(color: IdeaPalette.textPrimary, fontSize: 12))),
                    PopupMenuItem(value: 'delete', child: Text('删除', style: TextStyle(color: IdeaPalette.errRed, fontSize: 12))),
                  ],
                )
              else
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: file.dirty
                        ? IdeaPalette.accentBlue
                        : (ready ? IdeaPalette.runGreen : IdeaPalette.warnAmber.withOpacity(0.65)),
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
