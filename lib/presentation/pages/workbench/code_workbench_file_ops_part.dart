part of 'code_workbench_page.dart';

/// 代码工作台文件 CRUD、多标签切换、查找替换与格式化辅助切片
extension _CodeWorkbenchFileOpsPart on _CodeWorkbenchPageState {
  void _mutate(VoidCallback fn) {
    if (mounted) {
      // ignore: invalid_use_of_protected_member
      setState(fn);
    }
  }

  void _selectFile(String fileId, {bool closeMobileDrawer = false}) {
    if (!_files.any((f) => f.id == fileId)) return;
    _mutate(() {
      _activeFileId = fileId;
      if (!_openFileIds.contains(fileId)) _openFileIds.add(fileId);
      if (closeMobileDrawer) _mobileDrawerOpen = false;
      _recomputeStatsFor(fileId);
    });
    if (_showFindReplace) _refreshFindMatches(moveCursor: false);
    _persistWorkspace();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_editorScroll.hasClients) _editorScroll.jumpTo(0);
      if (_gutterScroll.hasClients) _gutterScroll.jumpTo(0);
    });
  }

  void _closeTab(String fileId) {
    if (_openFileIds.length <= 1) return;
    _mutate(() {
      final idx = _openFileIds.indexOf(fileId);
      _openFileIds.remove(fileId);
      if (_activeFileId == fileId) {
        _activeFileId = _openFileIds[math.max(0, idx - 1)];
        _recomputeStatsFor(_activeFileId);
      }
    });
    _persistWorkspace();
  }

  void _addCustomFile(WorkbenchFile file, {bool closeMobileDrawer = false}) {
    _ensureControllers(file);
    _mutate(() {
      _files.add(file);
      _openFileIds.add(file.id);
      _activeFileId = file.id;
      if (closeMobileDrawer) _mobileDrawerOpen = false;
      _recomputeStatsFor(file.id);
    });
    _persistWorkspace();
  }

  Future<void> _createFile() async {
    final res = await WorkbenchFileDialogs.showCreateFileDialog(
      context,
      existingFiles: _files,
      initialFolder: _activeFile.folder,
    );
    if (res == null) return;
    _addCustomFile(WorkbenchWorkspaceStore.createCustomFile(res.name, folder: res.folder));
  }

  Future<void> _openLocalFile() async {
    final picked = await WorkbenchFileDialogs.pickLocalFile();
    if (picked == null || !mounted) return;
    _addCustomFile(
      WorkbenchWorkspaceStore.createCustomFile(
        picked.name,
        initialContent: picked.content,
        diskPath: picked.diskPath,
      ),
    );
  }

  Future<void> _saveCurrentFile() async {
    final file = _activeFile;
    final content = _controllers[file.id]!.text;
    final idx = _files.indexWhere((f) => f.id == file.id);
    if (idx >= 0) {
      _mutate(() => _files[idx] = _files[idx].copyWith(content: content, dirty: false));
    }
    await _persistWorkspace();
    if (file.diskPath != null && file.diskPath!.isNotEmpty) {
      try {
        await WorkbenchFileDialogs.saveToLocalDisk(file, content);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('已保存至 ${file.diskPath}'), duration: const Duration(seconds: 1)),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('写盘失败: $e')));
        }
      }
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已保存 ${file.name} 到工作区'), duration: const Duration(seconds: 1)),
      );
    }
  }

  Future<void> _exportCurrentFileToDisk() async {
    final file = _activeFile;
    final content = _controllers[file.id]!.text;
    try {
      final savedPath = await WorkbenchFileDialogs.saveToLocalDisk(file, content);
      if (savedPath == null || !mounted) return;
      final idx = _files.indexWhere((f) => f.id == file.id);
      if (idx >= 0) {
        _mutate(() => _files[idx] = _files[idx].copyWith(content: content, diskPath: savedPath, dirty: false));
      }
      await _persistWorkspace();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已导出至 $savedPath'), duration: const Duration(seconds: 1)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('导出失败: $e')));
      }
    }
  }

  Future<void> _renameFile(WorkbenchFile file) async {
    final nextName = await WorkbenchFileDialogs.showRenameFileDialog(
      context,
      file: file,
      existingFiles: _files,
    );
    if (nextName == null) return;
    final nextLang = CodeLanguage.fromFileName(nextName);
    final idx = _files.indexWhere((f) => f.id == file.id);
    if (idx < 0) return;
    _mutate(() {
      _files[idx] = _files[idx].copyWith(name: nextName, language: nextLang);
      _controllers[file.id]?.language = nextLang;
    });
    await _persistWorkspace();
  }

  Future<void> _deleteFile(WorkbenchFile file) async {
    if (file.isBuiltIn || _files.length <= 1) return;
    _mutate(() {
      _files.removeWhere((f) => f.id == file.id);
      _openFileIds.remove(file.id);
      if (_openFileIds.isEmpty) _openFileIds.add(_files.first.id);
      if (_activeFileId == file.id) {
        _activeFileId = _openFileIds.first;
        _recomputeStatsFor(_activeFileId);
      }
      _controllers.remove(file.id)?.dispose();
      _undoControllers.remove(file.id)?.dispose();
    });
    await _persistWorkspace();
  }
}
