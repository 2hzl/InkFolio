import 'dart:convert';
import '../database/app_database.dart';
import 'code_language.dart';

/// 代码工作台单文件节点元数据与内容（支持内置演示文件与用户自定义/本地磁盘文件）
class WorkbenchFile {
  final String id;
  final String name;
  final String folder;
  final CodeLanguage language;
  final String content;
  final bool isBuiltIn;
  final String? diskPath;
  final bool dirty;
  final int updatedAtMs;

  const WorkbenchFile({
    required this.id,
    required this.name,
    this.folder = 'src',
    required this.language,
    required this.content,
    this.isBuiltIn = false,
    this.diskPath,
    this.dirty = false,
    this.updatedAtMs = 0,
  });

  WorkbenchFile copyWith({
    String? id,
    String? name,
    String? folder,
    CodeLanguage? language,
    String? content,
    bool? isBuiltIn,
    String? diskPath,
    bool clearDiskPath = false,
    bool? dirty,
    int? updatedAtMs,
  }) {
    return WorkbenchFile(
      id: id ?? this.id,
      name: name ?? this.name,
      folder: folder ?? this.folder,
      language: language ?? this.language,
      content: content ?? this.content,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      diskPath: clearDiskPath ? null : (diskPath ?? this.diskPath),
      dirty: dirty ?? this.dirty,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'folder': folder,
        'language': language.id,
        'content': content,
        'isBuiltIn': isBuiltIn,
        if (diskPath != null && diskPath!.isNotEmpty) 'diskPath': diskPath,
        'updatedAtMs': updatedAtMs,
      };

  factory WorkbenchFile.fromJson(Map<String, dynamic> json) {
    final name = '${json['name'] ?? 'untitled.js'}'.trim();
    final langId = '${json['language'] ?? ''}'.trim();
    final lang = CodeLanguage.values.where((e) => e.id == langId || e.name == langId).firstOrNull ??
        CodeLanguage.fromFileName(name);
    final rawFolder = '${json['folder'] ?? 'src'}'.trim();
    return WorkbenchFile(
      id: '${json['id'] ?? 'file_${DateTime.now().microsecondsSinceEpoch}'}'.trim(),
      name: name.isEmpty ? 'untitled.js' : name,
      folder: rawFolder.isEmpty ? 'src' : rawFolder,
      language: lang,
      content: '${json['content'] ?? ''}',
      isBuiltIn: json['isBuiltIn'] == true,
      diskPath: json['diskPath'] is String && (json['diskPath'] as String).trim().isNotEmpty
          ? (json['diskPath'] as String).trim()
          : null,
      updatedAtMs: int.tryParse('${json['updatedAtMs'] ?? 0}') ?? 0,
    );
  }
}

/// 代码工作台完整持久化快照（文件清单 + 打开标签顺序 + 当前激活文件）
class WorkbenchWorkspaceState {
  final List<WorkbenchFile> files;
  final List<String> openFileIds;
  final String activeFileId;

  const WorkbenchWorkspaceState({
    required this.files,
    required this.openFileIds,
    required this.activeFileId,
  });

  WorkbenchFile get activeFile {
    for (final f in files) {
      if (f.id == activeFileId) return f;
    }
    return files.first;
  }

  List<WorkbenchFile> get openFiles {
    final byId = {for (final f in files) f.id: f};
    final out = <WorkbenchFile>[];
    for (final id in openFileIds) {
      final hit = byId[id];
      if (hit != null) out.add(hit);
    }
    if (out.isEmpty && files.isNotEmpty) out.add(files.first);
    return out;
  }
}

/// 多文件代码工作区持久化仓库（向前兼容旧键 `code_workbench_draft_<lang>`）
class WorkbenchWorkspaceStore {
  WorkbenchWorkspaceStore._();

  static const String storageKey = 'code_workbench_workspace_v2';

  static String builtInId(CodeLanguage lang) => 'builtin_${lang.name}';

  static List<WorkbenchFile> defaultBuiltInFiles() => [
        for (final lang in CodeLanguage.values)
          WorkbenchFile(
            id: builtInId(lang),
            name: lang.fileName,
            folder: 'src',
            language: lang,
            content: lang.defaultTemplate,
            isBuiltIn: true,
          ),
      ];

  static WorkbenchWorkspaceState defaultState() {
    final files = defaultBuiltInFiles();
    return WorkbenchWorkspaceState(
      files: files,
      openFileIds: files.map((e) => e.id).toList(),
      activeFileId: builtInId(CodeLanguage.javascript),
    );
  }

  static String sanitizeFileName(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return cleaned.isEmpty ? 'untitled.js' : cleaned;
  }

  static String sanitizeFolder(String raw) {
    final cleaned = raw.trim().replaceAll('\\', '/').replaceAll(RegExp(r'\.{2,}'), '').replaceAll(RegExp(r'^/+|/+$'), '');
    return cleaned.isEmpty ? 'src' : cleaned;
  }

  static bool isDuplicateName(
    List<WorkbenchFile> files,
    String folder,
    String name, {
    String? excludeId,
  }) {
    final normFolder = sanitizeFolder(folder).toLowerCase();
    final normName = sanitizeFileName(name).toLowerCase();
    return files.any((f) =>
        f.id != excludeId &&
        f.folder.toLowerCase() == normFolder &&
        f.name.toLowerCase() == normName);
  }

  static WorkbenchFile createCustomFile(
    String rawName, {
    String folder = 'src',
    String? initialContent,
    String? diskPath,
  }) {
    final name = sanitizeFileName(rawName);
    final lang = CodeLanguage.fromFileName(name);
    final ts = DateTime.now().microsecondsSinceEpoch;
    final cleanFolder = sanitizeFolder(folder);
    return WorkbenchFile(
      id: 'custom_$ts',
      name: name,
      folder: cleanFolder,
      language: lang,
      content: initialContent ?? '',
      isBuiltIn: false,
      diskPath: diskPath,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 读取工作区状态；若新键未写入则自动迁移旧版单文件草稿
  static Future<WorkbenchWorkspaceState> load() async {
    try {
      final raw = await AppDatabase.instance.getVar(storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final parsedFiles = decoded['files'] is List
              ? (decoded['files'] as List)
                  .whereType<Map>()
                  .map((e) => WorkbenchFile.fromJson(Map<String, dynamic>.from(e)))
                  .toList()
              : <WorkbenchFile>[];
          final merged = _mergeMissingBuiltIns(parsedFiles);
          final validIds = merged.map((e) => e.id).toSet();
          final openIds = decoded['openFileIds'] is List
              ? (decoded['openFileIds'] as List)
                  .map((e) => '$e'.trim())
                  .where((id) => validIds.contains(id))
                  .toList()
              : <String>[];
          final effectiveOpen = openIds.isNotEmpty ? openIds : merged.map((e) => e.id).toList();
          final rawActive = '${decoded['activeFileId'] ?? ''}'.trim();
          final activeId = validIds.contains(rawActive) ? rawActive : effectiveOpen.first;
          return WorkbenchWorkspaceState(
            files: merged,
            openFileIds: effectiveOpen,
            activeFileId: activeId,
          );
        }
      }
    } catch (_) {}

    // 向前兼容：首次升级时迁移旧版 code_workbench_draft_<lang>
    final builtIns = defaultBuiltInFiles();
    final migrated = <WorkbenchFile>[];
    var hasLegacy = false;
    for (final file in builtIns) {
      try {
        final old = await AppDatabase.instance.getVar('code_workbench_draft_${file.language.name}');
        if (old != null && old.isNotEmpty) {
          migrated.add(file.copyWith(content: old, updatedAtMs: DateTime.now().millisecondsSinceEpoch));
          hasLegacy = true;
          continue;
        }
      } catch (_) {}
      migrated.add(file);
    }
    final state = WorkbenchWorkspaceState(
      files: migrated,
      openFileIds: migrated.map((e) => e.id).toList(),
      activeFileId: builtInId(CodeLanguage.javascript),
    );
    if (hasLegacy) {
      await save(state);
    }
    return state;
  }

  static Future<void> save(WorkbenchWorkspaceState state) async {
    try {
      final payload = jsonEncode({
        'version': 2,
        'files': state.files.map((e) => e.toJson()).toList(),
        'openFileIds': state.openFileIds,
        'activeFileId': state.activeFileId,
      });
      await AppDatabase.instance.putVar(storageKey, payload);
    } catch (_) {}
  }

  static List<WorkbenchFile> _mergeMissingBuiltIns(List<WorkbenchFile> existing) {
    final result = List<WorkbenchFile>.from(existing);
    final existingIds = existing.map((e) => e.id).toSet();
    for (final builtIn in defaultBuiltInFiles()) {
      if (!existingIds.contains(builtIn.id)) {
        result.add(builtIn);
      }
    }
    return result;
  }
}
