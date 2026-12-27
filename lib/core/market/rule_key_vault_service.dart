import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../database/app_database.dart';
import '../network/http_client.dart';
import '../network/smart_http_executor.dart';
import 'market_service.dart';

/// 密钥库服务实例实体
class ServiceSecret {
  final String name;
  final String? author;
  final String? category;
  final String? description;
  final String? algorithm;
  final Map<String, dynamic> credentials;
  final List<String> apiPool;
  final Map<String, dynamic> extra;

  ServiceSecret({
    required this.name,
    this.author,
    this.category,
    this.description,
    this.algorithm,
    this.credentials = const {},
    this.apiPool = const [],
    this.extra = const {},
  });

  factory ServiceSecret.fromJson(Map<String, dynamic> json) {
    final creds = json['credentials'] is Map ? Map<String, dynamic>.from(json['credentials']) : <String, dynamic>{};
    final apis = json['apiPool'] is List
        ? (json['apiPool'] as List).map((e) => e.toString()).toList()
        : (json['gateways'] is Map && json['gateways']['apiHost'] != null ? [json['gateways']['apiHost'].toString()] : <String>[]);
    
    return ServiceSecret(
      name: json['name']?.toString() ?? '未知服务',
      author: json['author']?.toString(),
      category: json['category']?.toString(),
      description: json['description']?.toString(),
      algorithm: json['algorithm']?.toString(),
      credentials: creds,
      apiPool: apis,
      extra: Map<String, dynamic>.from(json),
    );
  }

  String? getCredential(String key) => credentials[key]?.toString();
}

/// 集中密钥库与凭据管理中枢 (RuleKeyVaultService)
///
/// 遵循零硬编码仓库地址原则：仅从云端下发或当前已激活的规则仓库 URL
/// 动态推导同级 `keys-index.json` 多路镜像；未绑定仓库时静默跳过。
typedef RuleVaultSnapshot = (List<String>, Map<String, ServiceSecret>);

class RuleKeyVaultService {
  static final RuleKeyVaultService instance = RuleKeyVaultService._internal();
  factory RuleKeyVaultService() => instance;
  RuleKeyVaultService._internal();

  static const String _boundRepoKey = 'bound_rule_repo_url';

  @visibleForTesting
  List<String>? debugSourcesOverride;

  @visibleForTesting
  Future<String?> Function()? debugActiveRepoUrlProvider;

  @visibleForTesting
  Future<String?> Function(String url, CancelToken cancelToken)? debugFetchOverride;

  /// 根据已绑定的规则仓库地址动态推导同级 `keys-index.json` 多路镜像候选
  static List<String> deriveVaultMirrorUrls(String rawRepoUrl) {
    final clean = rawRepoUrl.trim();
    if (clean.isEmpty) return const [];
    final uri = Uri.tryParse(clean);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const [];
    }
    final ghRoot = RegExp(r'^https?://github\.com/([^/]+)/([^/]+?)(?:\.git)?/?$').firstMatch(clean);
    String keysUrl;
    if (ghRoot != null) {
      keysUrl = 'https://raw.githubusercontent.com/${ghRoot.group(1)}/${ghRoot.group(2)}/main/keys-index.json';
    } else if (RegExp(r'/(?:rules[-_]?index|repo[-_]?index)\.json$', caseSensitive: false).hasMatch(uri.path)) {
      final replacedPath = uri.path.replaceFirst(
        RegExp(r'(?:rules[-_]?index|repo[-_]?index)\.json$', caseSensitive: false),
        'keys-index.json',
      );
      keysUrl = Uri(
        scheme: uri.scheme,
        userInfo: uri.userInfo,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
        path: replacedPath,
      ).toString();
    } else {
      final normalized = clean.endsWith('/') ? clean.substring(0, clean.length - 1) : clean;
      keysUrl = '$normalized/keys-index.json';
    }
    return MarketService.buildMirrorUrls(keysUrl);
  }

  /// 解析当前有效的密钥库远端镜像列表（未绑仓返回空列表）
  Future<List<String>> resolveVaultSources() async {
    final override = debugSourcesOverride;
    if (override != null) return List.unmodifiable(override);
    String? repoUrl;
    if (debugActiveRepoUrlProvider != null) {
      repoUrl = await debugActiveRepoUrlProvider!();
    } else if (AppDatabase.instance.isDatabaseOpen) {
      try {
        repoUrl = await MarketService.instance.getSubscriptionUrl();
      } catch (_) {}
      if (repoUrl == null || repoUrl.trim().isEmpty) {
        try {
          repoUrl = await AppDatabase.instance.getVar(_boundRepoKey);
        } catch (_) {}
      }
    }
    if (repoUrl == null || repoUrl.trim().isEmpty) return const [];
    return deriveVaultMirrorUrls(repoUrl);
  }

  /// 内存缓存密钥
  final List<String> _evalPrivateKeys = [
    'hk6666666109',
    '1234567890kkkk',
    'Juyue',
    'SrcJu',
    'Juying2',
    'Jujiexi',
    'Jujiexi2',
    'findItems',
    'expandSearch',
    '1234567890123456',
    'fysys',
    'hikerview',
    'HikerView',
    'daozhang',
    'DaoZhang',
    'haijiao',
    'yfree',
    'dy2020',
    'hdy',
    'hiker',
    'hiker666',
    'hiker888',
    'csdown',
    '1234567890',
    '123456',
    '88888888',
    '66666666',
    '0000000000000000',
  ];

  final Map<String, ServiceSecret> _services = {};
  bool _isSynced = false;
  int _lastSyncAttempt = 0;

  RuleVaultSnapshot get snapshot =>
      (List.of(_evalPrivateKeys), Map.of(_services));

  void loadSnapshot(RuleVaultSnapshot snapshot) {
    final (keys, services) = snapshot;
    _evalPrivateKeys
      ..clear()
      ..addAll(keys);
    _services
      ..clear()
      ..addAll(services);
  }

  void updateEvalPrivateKeys(List<String> keys) {
    for (final k in keys) {
      final clean = k.trim();
      if (clean.isNotEmpty && !_evalPrivateKeys.contains(clean)) {
        _evalPrivateKeys.add(clean);
      }
    }
  }

  List<String> get evalPrivateKeys => List.unmodifiable(_evalPrivateKeys);

  ServiceSecret? getService(String serviceKey) => _services[serviceKey];

  Map<String, dynamic>? getServiceCredentials(String serviceKey) {
    final s = _services[serviceKey];
    if (s == null) return null;
    return Map<String, dynamic>.from(s.credentials);
  }

  /// 异步从当前已绑定仓库的密钥库并发竞速拉取并注入本地引擎（未绑仓时静默跳过）
  Future<bool> syncVault({bool force = false}) async {
    if (_isSynced && !force) return true;
    final sources = await resolveVaultSources();
    if (sources.isEmpty) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    // 5 分钟冷却期，避免多 Isolate 连续触发全量镜像超时报警
    if (!force && (now - _lastSyncAttempt) < 300000) return false;
    _lastSyncAttempt = now;

    final completer = Completer<bool>();
    final cancelToken = CancelToken();
    var remaining = sources.length;

    Future<void> probeSource(String base) async {
      final sep = base.contains('?') ? '&' : '?';
      final url = '$base${sep}_t=$now';
      try {
        final String? rawBody;
        if (debugFetchOverride != null) {
          rawBody = await debugFetchOverride!(url, cancelToken);
        } else {
          final resp = await SmartHttpExecutor.sendRequest(
            url: url,
            directDio: AppHttpClient.instance.directDio,
            proxyDio: AppHttpClient.instance.dio,
            nativeDio: AppHttpClient.instance.nativeDio,
            cancelToken: cancelToken,
            options: Options(
              sendTimeout: const Duration(milliseconds: 2500),
              receiveTimeout: const Duration(milliseconds: 3500),
              responseType: ResponseType.plain,
            ),
          );
          final code = resp.statusCode ?? 0;
          rawBody = (code >= 200 && code < 300) ? resp.data?.toString() : null;
        }
        if (rawBody != null && rawBody.isNotEmpty) {
          final data = jsonDecode(rawBody);
          if (data is Map && !completer.isCompleted) {
            _applyRemoteVaultPayload(data);
            _isSynced = true;
            if (!cancelToken.isCancelled) cancelToken.cancel('vault_synced');
            debugPrint('[RuleKeyVaultService] 成功从远端密钥库同步最新凭据 (${_services.keys.join(", ")})');
            completer.complete(true);
            return;
          }
        }
      } catch (_) {
        // 并发竞速期间忽略单源失败，由下方计数收口
      } finally {
        remaining--;
        if (remaining <= 0 && !completer.isCompleted) {
          debugPrint('[RuleKeyVaultService] 远端密钥库所有镜像源均不可达，保留本地默认密钥池');
          completer.complete(false);
        }
      }
    }

    for (final base in sources) {
      unawaited(probeSource(base));
    }
    return completer.future;
  }

  void _applyRemoteVaultPayload(Map data) {
    if (data['evalPrivateJS'] is Map && data['evalPrivateJS']['keys'] is List) {
      final newKeys = (data['evalPrivateJS']['keys'] as List).map((e) => e.toString()).toList();
      for (final k in newKeys) {
        if (k.trim().isNotEmpty && !_evalPrivateKeys.contains(k.trim())) {
          _evalPrivateKeys.add(k.trim());
        }
      }
    }
    if (data['services'] is Map) {
      final sMap = data['services'] as Map;
      sMap.forEach((k, v) {
        if (v is Map) {
          _services[k.toString()] = ServiceSecret.fromJson(Map<String, dynamic>.from(v));
        }
      });
    }
  }
}
