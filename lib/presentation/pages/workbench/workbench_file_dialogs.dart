import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../core/workbench/code_language.dart';
import '../../../core/workbench/workbench_workspace_store.dart';

/// 代码工作台新建/重命名文件弹窗与本地磁盘文件读写助手
class WorkbenchFileDialogs {
  WorkbenchFileDialogs._();

  static const List<String> allowedExtensions = [
    'js',
    'mjs',
    'html',
    'htm',
    'css',
    'json',
    'md',
    'markdown',
    'py',
    'go',
    'java',
    'txt',
  ];

  static Future<({String name, String folder})?> showCreateFileDialog(
    BuildContext context, {
    required List<WorkbenchFile> existingFiles,
    String initialFolder = 'src',
  }) {
    return showDialog<({String name, String folder})>(
      context: context,
      builder: (_) => _CreateFileDialog(
        existingFiles: existingFiles,
        initialFolder: initialFolder,
      ),
    );
  }

  static Future<String?> showRenameFileDialog(
    BuildContext context, {
    required WorkbenchFile file,
    required List<WorkbenchFile> existingFiles,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => _RenameFileDialog(file: file, existingFiles: existingFiles),
    );
  }

  /// 从本地磁盘选择并读取 UTF-8 代码/文档文件
  static Future<({String name, String content, String? diskPath})?> pickLocalFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final picked = result.files.first;
    final path = picked.path?.trim();
    String content = '';
    if (picked.bytes != null) {
      content = utf8.decode(picked.bytes!, allowMalformed: true);
    } else if (path != null && path.isNotEmpty) {
      final f = File(path);
      if (await f.exists()) {
        content = await f.readAsString();
      }
    }
    return (
      name: WorkbenchWorkspaceStore.sanitizeFileName(picked.name),
      content: content,
      diskPath: (path != null && path.isNotEmpty) ? path : null,
    );
  }

  /// 将文件写回原始磁盘路径，或弹出另存为选择器导出；返回最终写入路径（取消返回 null）
  static Future<String?> saveToLocalDisk(WorkbenchFile file, String content) async {
    if (file.diskPath != null && file.diskPath!.isNotEmpty) {
      final target = File(file.diskPath!);
      await target.writeAsString(content);
      return target.path;
    }
    final bytes = utf8.encode(content);
    final savePath = await FilePicker.saveFile(
      dialogTitle: '保存文件',
      fileName: file.name,
      bytes: bytes,
    );
    if (savePath != null && savePath.trim().isNotEmpty) {
      final f = File(savePath.trim());
      if (!await f.exists()) {
        await f.writeAsBytes(bytes);
      } else {
        await f.writeAsString(content);
      }
      return f.path;
    }
    return null;
  }
}

class _CreateFileDialog extends StatefulWidget {
  final List<WorkbenchFile> existingFiles;
  final String initialFolder;

  const _CreateFileDialog({required this.existingFiles, required this.initialFolder});

  @override
  State<_CreateFileDialog> createState() => _CreateFileDialogState();
}

class _CreateFileDialogState extends State<_CreateFileDialog> {
  final _nameCtrl = TextEditingController();
  late final _folderCtrl = TextEditingController(text: widget.initialFolder);
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _folderCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = WorkbenchWorkspaceStore.sanitizeFileName(_nameCtrl.text);
    final folder = WorkbenchWorkspaceStore.sanitizeFolder(_folderCtrl.text);
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _error = '请输入文件名');
      return;
    }
    if (WorkbenchWorkspaceStore.isDuplicateName(widget.existingFiles, folder, name)) {
      setState(() => _error = '$folder/$name 已存在');
      return;
    }
    Navigator.of(context).pop((name: name, folder: folder));
  }

  @override
  Widget build(BuildContext context) {
    final previewLang = CodeLanguage.fromFileName(_nameCtrl.text.trim().isEmpty ? 'a.js' : _nameCtrl.text);
    return AlertDialog(
      title: const Text('新建工作区文件', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('workbench_new_file_name'),
              controller: _nameCtrl,
              autofocus: true,
              decoration: InputDecoration(
                labelText: '文件名',
                hintText: '例如：utils.js / notes.md / api.json',
                errorText: _error,
              ),
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _folderCtrl,
              decoration: const InputDecoration(
                labelText: '目录',
                hintText: 'src',
              ),
            ),
            const SizedBox(height: 10),
            Text('自动识别语言：${previewLang.label}', style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(onPressed: _submit, child: const Text('创建')),
      ],
    );
  }
}

class _RenameFileDialog extends StatefulWidget {
  final WorkbenchFile file;
  final List<WorkbenchFile> existingFiles;

  const _RenameFileDialog({required this.file, required this.existingFiles});

  @override
  State<_RenameFileDialog> createState() => _RenameFileDialogState();
}

class _RenameFileDialogState extends State<_RenameFileDialog> {
  late final _nameCtrl = TextEditingController(text: widget.file.name);
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = WorkbenchWorkspaceStore.sanitizeFileName(_nameCtrl.text);
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _error = '文件名不能为空');
      return;
    }
    if (WorkbenchWorkspaceStore.isDuplicateName(
      widget.existingFiles,
      widget.file.folder,
      name,
      excludeId: widget.file.id,
    )) {
      setState(() => _error = '${widget.file.folder}/$name 已存在');
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('重命名文件', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      content: TextField(
        controller: _nameCtrl,
        autofocus: true,
        decoration: InputDecoration(labelText: '新文件名', errorText: _error),
        onChanged: (_) => setState(() => _error = null),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(onPressed: _submit, child: const Text('确定')),
      ],
    );
  }
}
