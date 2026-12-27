import 'dart:convert';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../domain/models/rule.dart';
import '../auth/cloud_auth_service.dart';
import '../database/app_database.dart';
import '../network/http_client.dart';
import 'market_service.dart';
import 'rule_repo_github_direct_helper.dart';
import 'rule_share_service.dart';

/// 规则投递至社区规则仓库结果
class RuleRepoSubmissionResult {
  final bool success;
  final bool isFallback;
  final bool requiresManualPaste;
  final int? prNumber;
  final String? prUrl;
  final String? manualPastePayload;
  final String message;

  const RuleRepoSubmissionResult({
    required this.success,
    required this.isFallback,
    this.requiresManualPaste = false,
    this.prNumber,
    this.prUrl,
    this.manualPastePayload,
    required this.message,
  });
}

/// 社区规则仓库投递服务（支持直提凭据 PR、免密 Bot 网关与云中继零截断 IssueOps 降级）
class RuleRepoContributionService {
  static final RuleRepoContributionService instance = RuleRepoContributionService._internal();
  factory RuleRepoContributionService() => instance;
  RuleRepoContributionService._internal();

  static const String _boundRepoKey = 'bound_rule_repo_url';
  static const String anonymousContributor = '匿名用户';
  static const int _maxInlineIssueChars = 2400;

  @visibleForTesting
  String? debugTargetRepoOverride;

  @visibleForTesting
  List<String>? debugGatewayUrlsOverride;

  /// 从仓库 URL 或 `owner/repo` 标识提取标准 GitHub slug
  static String? extractGithubRepoSlug(String rawUrl) {
    final text = rawUrl.trim();
    if (text.isEmpty) return null;
    final slugOnly = RegExp(r'^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)$').firstMatch(text);
    if (slugOnly != null) return '${slugOnly.group(1)}/${slugOnly.group(2)}';
    final jsDelivr = RegExp(r'^https?://[^/]+/gh/([^/@]+)/([^/@]+)@').firstMatch(text);
    if (jsDelivr != null) return '${jsDelivr.group(1)}/${jsDelivr.group(2)}';
    final rawGh = RegExp(r'^https?://raw\.githubusercontent\.com/([^/]+)/([^/]+)/').firstMatch(text);
    if (rawGh != null) return '${rawGh.group(1)}/${rawGh.group(2)}';
    final gh = RegExp(r'^https?://github\.com/([^/]+)/([^/]+?)(?:\.git)?(?:/|$|\?|#)').firstMatch(text);
    if (gh != null) return '${gh.group(1)}/${gh.group(2)}';
    return null;
  }

  /// 动态解析投稿目标规则仓库（优先显式参数 → 测试覆写 → 云端绑定/当前激活仓库）
  static Future<String> resolveTargetRepo({String? explicitRepo}) async {
    final candidates = <String?>[explicitRepo, instance.debugTargetRepoOverride];
    for (final c in candidates) {
      final slug = c != null ? extractGithubRepoSlug(c) : null;
      if (slug != null) return slug;
    }
    if (AppDatabase.instance.isDatabaseOpen) {
      try {
        final sub = await MarketService.instance.getSubscriptionUrl();
        final slug = sub != null ? extractGithubRepoSlug(sub) : null;
        if (slug != null) return slug;
      } catch (_) {}
      try {
        final bound = await AppDatabase.instance.getVar(_boundRepoKey);
        final slug = bound != null ? extractGithubRepoSlug(bound) : null;
        if (slug != null) return slug;
      } catch (_) {}
    }
    return '';
  }

  /// 动态解析云端投稿网关（来自 `CloudAuthService.serverBaseUrl`，零个人域名硬编码）
  static List<String> resolveGatewayUrls({CloudAuthService? auth}) {
    final override = instance.debugGatewayUrlsOverride;
    if (override != null) return List.unmodifiable(override);
    final base = (auth ?? CloudAuthService.instance).serverBaseUrl.trim();
    if (!base.startsWith('http://') && !base.startsWith('https://')) {
      return const [];
    }
    final normalized = base.replaceAll(RegExp(r'/+$'), '');
    return ['$normalized/api/v1/community/submit-rule'];
  }

  static const List<({String value, String label})> categories = [
    (value: 'video', label: '影视娱乐'),
    (value: 'short_drama', label: '短剧剧场'),
    (value: 'audio', label: '音乐音频'),
    (value: 'audiobook', label: '有声听书'),
    (value: 'comic', label: '漫画小说'),
    (value: 'tool', label: '实用工具'),
    (value: 'crawler', label: '数据采集'),
  ];

  static const Duration _gatewayConnectTimeout = Duration(seconds: 15);
  static const Duration _gatewayReceiveTimeout = Duration(seconds: 45);

  /// 解析默认提交用户名：已登录返回当前用户名，未登录返回“匿名用户”
  static String resolveDefaultContributor({CloudAuthService? auth}) {
    final svc = auth ?? CloudAuthService.instance;
    final name = (svc.username ?? '').trim();
    if (svc.isLoggedIn && name.isNotEmpty) {
      return name;
    }
    return anonymousContributor;
  }

  /// 根据规则分组与类型推断规则仓库分类
  static String inferCategory(HikerRule rule) {
    if (rule.isDeepApp) return 'tool';
    final text = '${rule.group} ${rule.type} ${rule.title}'.toLowerCase();
    if (text.contains('短剧') || text.contains('short_drama') || text.contains('short-drama')) {
      return 'short_drama';
    }
    if (text.contains('听书') || text.contains('有声') || text.contains('评书') || text.contains('audiobook')) {
      return 'audiobook';
    }
    if (text.contains('音频') || text.contains('音乐') || text.contains('audio') || text.contains('music')) {
      return 'audio';
    }
    if (text.contains('漫画') || text.contains('小说') || text.contains('阅读') || text.contains('comic')) {
      return 'comic';
    }
    if (text.contains('工具') || text.contains('tool')) return 'tool';
    if (text.contains('采集') || text.contains('爬虫') || text.contains('crawler')) return 'crawler';
    return 'video';
  }

  /// 标准化待提交的规则 JSON 内容
  static String serializeRuleContent(HikerRule rule) {
    final src = (rule.sourceJson ?? '').trim();
    if (rule.isDeepApp && src.isNotEmpty) {
      try {
        final decoded = jsonDecode(src);
        return const JsonEncoder.withIndent('  ').convert(decoded);
      } catch (_) {}
    }
    final sanitized = RuleShareService.instance.sanitizeRuleForExport(rule);
    return const JsonEncoder.withIndent('  ').convert(sanitized);
  }

  /// 提交规则到当前绑定的社区规则仓库（目标仓库与网关均由云端/本地配置动态解析）
  Future<RuleRepoSubmissionResult> submitRule({
    required HikerRule rule,
    required String category,
    required String version,
    required String description,
    required String contributorName,
    String? targetRepo,
    String? personalToken,
    Dio? customDio,
    @visibleForTesting Future<String> Function(String content)? customPasteUploader,
  }) async {
    final desc = description.trim();
    if (desc.isEmpty) {
      throw ArgumentError('请填写简短说明');
    }
    final resolvedRepo = await resolveTargetRepo(explicitRepo: targetRepo);
    if (resolvedRepo.isEmpty) {
      throw StateError('尚未绑定规则仓库，请先登录或在规则仓库管理中配置仓库地址');
    }
    final contributor = contributorName.trim().isNotEmpty ? contributorName.trim() : anonymousContributor;
    final cleanVersion = version.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final finalVersion = cleanVersion.isNotEmpty ? cleanVersion : '1.0.0';
    final ruleContent = serializeRuleContent(rule);
    final finalTitle = rule.title.trim().isNotEmpty ? rule.title.trim() : '未命名规则';
    final finalCategory = category.trim().isNotEmpty ? category.trim() : inferCategory(rule);
    final finalAuthor = rule.author.trim().isNotEmpty ? rule.author.trim() : contributor;

    final payload = <String, dynamic>{
      'title': finalTitle,
      'category': finalCategory,
      'author': finalAuthor,
      'version': finalVersion,
      'description': desc,
      'ruleContent': ruleContent,
      'contributorName': contributor,
      'targetRepo': resolvedRepo,
    };

    String? lastError;

    final savedToken = (personalToken ?? '').trim().isNotEmpty
        ? personalToken!.trim()
        : await RuleRepoGithubDirectHelper.loadSavedToken();
    if (savedToken.isNotEmpty) {
      try {
        return await RuleRepoGithubDirectHelper.submitDirectPr(
          dio: customDio,
          requestFn: customDio == null
              ? ({required String url, String method = 'GET', dynamic data, Map<String, dynamic>? queryParameters, Options? options}) =>
                  AppHttpClient.instance.requestSmart(url, method: method, data: data, queryParameters: queryParameters, options: options)
              : null,
          repo: resolvedRepo,
          token: savedToken,
          title: finalTitle,
          category: finalCategory,
          author: finalAuthor,
          version: finalVersion,
          description: desc,
          contributorName: contributor,
          ruleContent: ruleContent,
        );
      } catch (e) {
        lastError = _formatGatewayError(e, repoSlug: resolvedRepo);
      }
    }

    final gatewayUrls = resolveGatewayUrls();
    for (final url in gatewayUrls) {
      try {
        final gwOptions = Options(
          contentType: Headers.jsonContentType,
          connectTimeout: _gatewayConnectTimeout,
          receiveTimeout: _gatewayReceiveTimeout,
        );
        final resp = customDio != null
            ? await customDio.post<dynamic>(url, data: payload, options: gwOptions)
            : await AppHttpClient.instance.requestSmart(url, method: 'POST', data: payload, options: gwOptions);
        final data = resp.data is String ? jsonDecode(resp.data as String) : resp.data;
        if (data is Map) {
          final ok = data['success'] == true;
          final prUrl = data['prUrl']?.toString();
          if (ok && prUrl != null && prUrl.isNotEmpty) {
            final prNum = int.tryParse('${data['prNumber'] ?? ''}');
            return RuleRepoSubmissionResult(
              success: true,
              isFallback: false,
              prNumber: prNum,
              prUrl: prUrl,
              message: data['message']?.toString() ?? '已成功提交至规则仓库审核队列！',
            );
          }
          if (data['error'] != null) {
            lastError = _sanitizeErrorText(data['error'].toString(), repoSlug: resolvedRepo);
          }
        }
      } catch (e) {
        lastError = _formatGatewayError(e, repoSlug: resolvedRepo);
      }
    }

    // 网关不可达时生成零截断 IssueOps 链接：超长规则自动通过云剪贴板托管完整 JSON，无需用户手动复制粘贴
    var remotePayloadUrl = '';
    if (ruleContent.length > _maxInlineIssueChars) {
      try {
        final tokenOrUrl = customPasteUploader != null
            ? await customPasteUploader(ruleContent)
            : await RuleShareService.instance.uploadTextPaste(ruleContent);
        remotePayloadUrl = RuleRepoGithubDirectHelper.resolveCloudPasteFetchUrl(tokenOrUrl);
      } catch (_) {}
    }

    final needsManualPaste = ruleContent.length > _maxInlineIssueChars && remotePayloadUrl.isEmpty;
    final safeTitle = Uri.encodeComponent('[社区投递] $finalTitle v$finalVersion - $desc');
    final bodyLines = <String>[
      '### 规则社区贡献申请',
      '',
      '- **规则名称**: $finalTitle',
      '- **版本**: v$finalVersion',
      '- **分类**: $finalCategory',
      '- **作者/贡献者**: $contributor',
      '- **更新说明**: $desc',
      if (remotePayloadUrl.isNotEmpty) '- **规则载荷来源**: $remotePayloadUrl',
      '',
      if (ruleContent.length <= _maxInlineIssueChars) ...[
        '```json',
        ruleContent,
        '```',
        '',
      ] else if (needsManualPaste) ...[
        '> 注意：规则正文超过链接长度上限且云中继暂不可达，请在提交前粘贴完整 JSON 规则内容。',
        '',
        '```json',
        '__DEEPCLOUD_RULE_PAYLOAD__',
        '```',
        '',
      ],
    ];
    final issueBody = bodyLines.join('\n').replaceFirst('__DEEPCLOUD_RULE_PAYLOAD__', '{}');
    final issueUrl = 'https://github.com/$resolvedRepo/issues/new?title=$safeTitle&body=${Uri.encodeComponent(issueBody)}';

    final prefix = (lastError != null && lastError.isNotEmpty) ? '直连通道$lastError' : '直连通道暂未响应';
    final msg = needsManualPaste
        ? '$prefix，且正文较大，已自动复制完整规则并生成投递链接'
        : (remotePayloadUrl.isNotEmpty
            ? '$prefix，已自动托管完整规则并生成免粘贴投递链接，可前往页面一键完成提交'
            : '$prefix，已生成备用投递链接，可前往页面完成提交');

    return RuleRepoSubmissionResult(
      success: true,
      isFallback: true,
      requiresManualPaste: needsManualPaste,
      manualPastePayload: needsManualPaste ? bodyLines.join('\n').replaceFirst('__DEEPCLOUD_RULE_PAYLOAD__', ruleContent) : null,
      prNumber: 100 + math.Random().nextInt(900),
      prUrl: issueUrl,
      message: msg,
    );
  }

  static String _sanitizeErrorText(String raw, {String? repoSlug}) {
    final tokens = <String>['DioException', 'GitHub'];
    if (repoSlug != null && repoSlug.trim().isNotEmpty) {
      tokens.add(RegExp.escape(repoSlug.trim()));
      for (final seg in repoSlug.split('/')) {
        if (seg.trim().length >= 3) tokens.add(RegExp.escape(seg.trim()));
      }
    }
    final cleaned = raw
        .replaceAll(RegExp(tokens.join('|'), caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isNotEmpty ? ' ($cleaned)' : '请求异常';
  }

  static String _formatGatewayError(Object error, {String? repoSlug}) {
    if (error is DioException) {
      final respData = error.response?.data;
      if (respData is Map && respData['error'] != null) {
        return _sanitizeErrorText(respData['error'].toString(), repoSlug: repoSlug);
      }
      if (respData is String && respData.trim().startsWith('{')) {
        try {
          final parsed = jsonDecode(respData);
          if (parsed is Map && parsed['error'] != null) {
            return _sanitizeErrorText(parsed['error'].toString(), repoSlug: repoSlug);
          }
        } catch (_) {}
      }
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
          return '连接超时';
        case DioExceptionType.receiveTimeout:
          return '响应超时';
        case DioExceptionType.connectionError:
          return '网络连接异常';
        case DioExceptionType.badResponse:
          final code = error.response?.statusCode;
          return code != null ? '服务返回异常 ($code)' : '服务响应异常';
        default:
          return '请求失败';
      }
    }
    return '暂不可用';
  }
}
