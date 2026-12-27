import 'dart:convert';
import 'dart:io';
import 'workspace_kit_security.dart';

/// 方案包规则条目（可引用已绑定外部仓库 ID、公开 HTTP(S) URL 或纯脱敏内联 JSON）
class WorkspaceKitRuleRef {
  final String id;
  final String title;
  final String source; // 'repo' | 'url' | 'inline'
  final String url;
  final String sha256;
  final bool optional;
  final Map<String, dynamic>? inlineJson;

  const WorkspaceKitRuleRef({
    required this.id,
    required this.title,
    this.source = 'repo',
    this.url = '',
    this.sha256 = '',
    this.optional = false,
    this.inlineJson,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'source': source,
        if (url.isNotEmpty) 'url': url,
        if (sha256.isNotEmpty) 'sha256': sha256,
        if (optional) 'optional': true,
        if (inlineJson != null) 'inlineJson': inlineJson,
      };

  factory WorkspaceKitRuleRef.fromJson(Map<String, dynamic> json) {
    final id = '${json['id'] ?? ''}'.trim();
    final title = '${json['title'] ?? ''}'.trim();
    final rawSrc = '${json['source'] ?? 'repo'}'.trim().toLowerCase();
    final source = const {'repo', 'url', 'inline'}.contains(rawSrc) ? rawSrc : 'repo';
    return WorkspaceKitRuleRef(
      id: id,
      title: title.isNotEmpty ? title : id,
      source: source,
      url: '${json['url'] ?? ''}'.trim(),
      sha256: '${json['sha256'] ?? ''}'.trim(),
      optional: json['optional'] == true,
      inlineJson: json['inlineJson'] is Map
          ? Map<String, dynamic>.from(json['inlineJson'] as Map)
          : null,
    );
  }
}

/// 方案包 WebBundle 扩展条目（仅记录来源 URL 与元数据，严禁携带已授予敏感权限）
class WorkspaceKitBundleRef {
  final String id;
  final String title;
  final String url;
  final String sha256;
  final bool optional;

  const WorkspaceKitBundleRef({
    required this.id,
    required this.title,
    this.url = '',
    this.sha256 = '',
    this.optional = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (url.isNotEmpty) 'url': url,
        if (sha256.isNotEmpty) 'sha256': sha256,
        if (optional) 'optional': true,
      };

  factory WorkspaceKitBundleRef.fromJson(Map<String, dynamic> json) {
    final id = '${json['id'] ?? ''}'.trim();
    final title = '${json['title'] ?? ''}'.trim();
    return WorkspaceKitBundleRef(
      id: id,
      title: title.isNotEmpty ? title : id,
      url: '${json['url'] ?? ''}'.trim(),
      sha256: '${json['sha256'] ?? ''}'.trim(),
      optional: json['optional'] != false,
    );
  }
}

/// 开箱方案包统一声明模型 (`deepcloud.workspace-kit/v1`)
class WorkspaceKitManifest {
  static const String schemaVersion = 'deepcloud.workspace-kit/v1';
  static const String shareCodePrefix = 'dckit1:';
  static const int maxDecodedBytes = 512 * 1024;

  final String schema;
  final String id;
  final String name;
  final String version;
  final String author;
  final String description;
  final List<String> tags;
  final String coverHint;
  final String minClientVersion;
  final bool requiresRepo;
  final List<WorkspaceKitRuleRef> rules;
  final List<WorkspaceKitBundleRef> webBundles;
  final bool autoResolveDependencies;
  final Map<String, dynamic> assembly;
  final List<Map<String, dynamic>> mounts;
  final List<Map<String, dynamic>> customSlots;
  final Map<String, dynamic> appearance;

  const WorkspaceKitManifest({
    this.schema = schemaVersion,
    required this.id,
    required this.name,
    this.version = '1.0.0',
    this.author = 'DeepCloud Community',
    this.description = '',
    this.tags = const [],
    this.coverHint = '',
    this.minClientVersion = '',
    this.requiresRepo = false,
    this.rules = const [],
    this.webBundles = const [],
    this.autoResolveDependencies = true,
    this.assembly = const {},
    this.mounts = const [],
    this.customSlots = const [],
    this.appearance = const {},
  });

  String? get activeHomeSurface {
    final v = assembly['activeHomeSurface'];
    return (v is String && v.trim().isNotEmpty) ? v.trim() : null;
  }

  String? get activeAudioBackground {
    final v = assembly['activeAudioBackground'];
    return (v is String && v.trim().isNotEmpty) ? v.trim() : null;
  }

  Map<String, dynamic> toJson() => {
        'schema': schema,
        'id': id,
        'name': name,
        'version': version,
        'author': author,
        'description': description,
        if (tags.isNotEmpty) 'tags': tags,
        if (coverHint.isNotEmpty) 'coverHint': coverHint,
        if (minClientVersion.isNotEmpty) 'minClientVersion': minClientVersion,
        if (requiresRepo) 'requiresRepo': true,
        'rules': rules.map((r) => r.toJson()).toList(),
        if (webBundles.isNotEmpty)
          'webBundles': webBundles.map((b) => b.toJson()).toList(),
        'autoResolveDependencies': autoResolveDependencies,
        'assembly': {
          ...assembly,
          if (mounts.isNotEmpty) 'mounts': mounts,
          if (customSlots.isNotEmpty) 'customSlots': customSlots,
        },
        if (appearance.isNotEmpty) 'appearance': appearance,
      };

  static bool isValidJsonMap(Map<String, dynamic> map) {
    final schema = '${map['schema'] ?? ''}'.trim();
    if (schema != schemaVersion) return false;
    final id = '${map['id'] ?? ''}'.trim();
    final name = '${map['name'] ?? ''}'.trim();
    return id.isNotEmpty && name.isNotEmpty;
  }

  factory WorkspaceKitManifest.fromJson(Map<String, dynamic> json) {
    if (!isValidJsonMap(json)) {
      throw const FormatException('不是有效的 deepcloud.workspace-kit/v1 方案包');
    }
    final rawAssembly = json['assembly'] is Map
        ? Map<String, dynamic>.from(json['assembly'] as Map)
        : <String, dynamic>{};
    final rawMounts = rawAssembly.remove('mounts') ?? json['mounts'];
    final rawCustom = rawAssembly.remove('customSlots') ?? json['customSlots'];
    return WorkspaceKitManifest(
      schema: '${json['schema']}'.trim(),
      id: '${json['id']}'.trim(),
      name: '${json['name']}'.trim(),
      version: '${json['version'] ?? '1.0.0'}'.trim(),
      author: '${json['author'] ?? 'DeepCloud Community'}'.trim(),
      description: '${json['description'] ?? ''}'.trim(),
      tags: json['tags'] is List
          ? (json['tags'] as List).map((e) => '$e'.trim()).where((s) => s.isNotEmpty).toList()
          : const [],
      coverHint: '${json['coverHint'] ?? ''}'.trim(),
      minClientVersion: '${json['minClientVersion'] ?? ''}'.trim(),
      requiresRepo: json['requiresRepo'] == true,
      rules: json['rules'] is List
          ? (json['rules'] as List)
              .whereType<Map>()
              .map((m) => WorkspaceKitRuleRef.fromJson(Map<String, dynamic>.from(m)))
              .where((r) => r.id.isNotEmpty || r.url.isNotEmpty)
              .toList()
          : const [],
      webBundles: json['webBundles'] is List
          ? (json['webBundles'] as List)
              .whereType<Map>()
              .map((m) => WorkspaceKitBundleRef.fromJson(Map<String, dynamic>.from(m)))
              .where((b) => b.id.isNotEmpty || b.url.isNotEmpty)
              .toList()
          : const [],
      autoResolveDependencies: json['autoResolveDependencies'] != false,
      assembly: rawAssembly,
      mounts: rawMounts is List
          ? rawMounts.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
          : const [],
      customSlots: rawCustom is List
          ? rawCustom.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
          : const [],
      appearance: json['appearance'] is Map
          ? Map<String, dynamic>.from(json['appearance'] as Map)
          : const {},
    );
  }
}

/// 方案应用模式：增量叠加（保留已有其他布局）或完整切换（可随时一键回滚）
enum WorkspaceKitApplyMode {
  mergeOverlay,
  fullSwitch,
}

/// 预检差分结果（供人话预览确认卡渲染）
class WorkspaceKitDiff {
  final WorkspaceKitManifest kit;
  final List<WorkspaceKitRuleRef> missingRules;
  final List<WorkspaceKitRuleRef> reusedRules;
  final int webBundleCount;
  final int mountCount;
  final bool willChangeHomeSurface;
  final bool willChangeAudioBackground;

  const WorkspaceKitDiff({
    required this.kit,
    required this.missingRules,
    required this.reusedRules,
    required this.webBundleCount,
    required this.mountCount,
    required this.willChangeHomeSurface,
    required this.willChangeAudioBackground,
  });

  int get totalNewItems => missingRules.length + webBundleCount;
}

/// `dckit1:` 短口令与 `.dckit.json` 统一编解码器
class WorkspaceKitCodec {
  WorkspaceKitCodec._();

  static bool looksLikeKitInput(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return false;
    if (t.startsWith(WorkspaceKitManifest.shareCodePrefix)) return true;
    if (t.startsWith('{') && t.contains(WorkspaceKitManifest.schemaVersion)) {
      return true;
    }
    return false;
  }

  static String encodeShareCode(WorkspaceKitManifest kit) {
    final bytes = utf8.encode(jsonEncode(kit.toJson()));
    if (bytes.length > WorkspaceKitManifest.maxDecodedBytes) {
      throw const FormatException('方案包体积超过 512 KiB 上限，请改为引用外部仓库规则');
    }
    final compressed = zlib.encode(bytes);
    final b64 = base64Url.encode(compressed).replaceAll('=', '');
    return '${WorkspaceKitManifest.shareCodePrefix}$b64';
  }

  static WorkspaceKitManifest? tryDecode(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    try {
      if (t.startsWith(WorkspaceKitManifest.shareCodePrefix)) {
        final payload = t.substring(WorkspaceKitManifest.shareCodePrefix.length).trim();
        if (payload.isEmpty) return null;
        final padded = base64Url.normalize(payload);
        final decodedBytes = WorkspaceKitSecurity.inflateBounded(
          base64Url.decode(padded),
          maxBytes: WorkspaceKitManifest.maxDecodedBytes,
        );
        final parsed = jsonDecode(utf8.decode(decodedBytes));
        if (parsed is Map) {
          return WorkspaceKitManifest.fromJson(Map<String, dynamic>.from(parsed));
        }
        return null;
      }
      if (t.startsWith('{')) {
        if (utf8.encode(t).length > WorkspaceKitManifest.maxDecodedBytes) {
          return null;
        }
        final parsed = jsonDecode(t);
        if (parsed is Map && WorkspaceKitManifest.isValidJsonMap(Map<String, dynamic>.from(parsed))) {
          return WorkspaceKitManifest.fromJson(Map<String, dynamic>.from(parsed));
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }
}
