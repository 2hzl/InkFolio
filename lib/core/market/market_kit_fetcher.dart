import 'package:dio/dio.dart';
import '../kit/workspace_kit_models.dart';
import '../kit/workspace_kit_security.dart';
import 'market_mirror_fetcher.dart';
import 'market_service.dart';

/// 外部规则仓库 `index.json` 中可选声明的「开箱方案」索引条目
class MarketKitItem {
  final String id;
  final String name;
  final String description;
  final String author;
  final String version;
  final String icon;
  final List<String> tags;
  final int itemCount;
  final String kitUrl;

  const MarketKitItem({
    required this.id,
    required this.name,
    this.description = '',
    this.author = '社区贡献',
    this.version = '1.0.0',
    this.icon = '',
    this.tags = const [],
    this.itemCount = 0,
    required this.kitUrl,
  });

  factory MarketKitItem.fromJson(Map<String, dynamic> json) => MarketKitItem(
        id: '${json['id'] ?? ''}'.trim(),
        name: '${json['name'] ?? json['title'] ?? ''}'.trim(),
        description: '${json['description'] ?? ''}'.trim(),
        author: '${json['author'] ?? '社区贡献'}'.trim(),
        version: '${json['version'] ?? '1.0.0'}'.trim(),
        icon: '${json['icon'] ?? ''}'.trim(),
        tags: json['tags'] is List
            ? (json['tags'] as List)
                .map((e) => '$e'.trim())
                .where((s) => s.isNotEmpty)
                .toList()
            : const [],
        itemCount: int.tryParse('${json['itemCount'] ?? 0}') ?? 0,
        kitUrl: '${json['kitUrl'] ?? json['url'] ?? ''}'.trim(),
      );
}

/// 外部规则仓库开箱方案拉取器（独立于 499 行的 MarketService，遵循零内置 URL 铁律）
class MarketKitFetcher {
  MarketKitFetcher._();

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 12),
      responseType: ResponseType.plain,
    ),
  );

  /// 从仓库索引 JSON 解析可选 `kits[]` 数组；老仓库无 `kits` 字段时安全返回空列表
  static List<MarketKitItem> parseKitsPayload(dynamic data) {
    if (data is! Map || data['kits'] is! List) return const [];
    final out = <MarketKitItem>[];
    for (final raw in data['kits'] as List) {
      if (raw is! Map) continue;
      final item = MarketKitItem.fromJson(Map<String, dynamic>.from(raw));
      if (item.id.isNotEmpty && item.name.isNotEmpty && item.kitUrl.isNotEmpty) {
        out.add(item);
      }
    }
    return out;
  }

  /// 从当前用户已激活的外部规则仓库拉取可选开箱方案列表
  static Future<List<MarketKitItem>> fetchActiveRepoKits({
    String? subscriptionUrl,
    Dio? dioOverride,
  }) async {
    final target =
        (subscriptionUrl ?? await MarketService.instance.getSubscriptionUrl())
            ?.trim();
    if (target == null || target.isEmpty) return const [];
    if (!WorkspaceKitSecurity.isSafePublicUrl(target, rejectSensitiveQuery: false)) {
      return const [];
    }
    try {
      final urls = MarketService.buildMirrorUrls(target);
      final data = await MarketMirrorFetcher.fetchJsonWithHedge(
        dioOverride ?? _dio,
        urls,
      );
      return parseKitsPayload(data);
    } catch (_) {
      return const [];
    }
  }

  /// 下载并校验单个 `.dckit.json` 方案包清单
  static Future<WorkspaceKitManifest> fetchKitManifest(
    String kitUrl, {
    Dio? dioOverride,
  }) async {
    final cleanUrl = kitUrl.trim();
    if (!WorkspaceKitSecurity.isSafePublicUrl(cleanUrl, rejectSensitiveQuery: false)) {
      throw const FormatException('拒绝访问非公开或私网方案地址');
    }
    final urls = MarketService.buildMirrorUrls(cleanUrl);
    final data = await MarketMirrorFetcher.fetchJsonWithHedge(
      dioOverride ?? _dio,
      urls,
    );
    if (data is Map) {
      return WorkspaceKitManifest.fromJson(Map<String, dynamic>.from(data));
    }
    throw const FormatException('方案包内容格式无效');
  }
}
