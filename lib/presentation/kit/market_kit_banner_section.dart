import 'package:flutter/material.dart';
import '../../core/market/market_kit_fetcher.dart';
import 'workspace_kit_preview_sheet.dart';

/// 规则仓库页顶部的「外部仓库推荐开箱方案」横幅（仅当用户绑定的外部仓库声明了 `kits[]` 时渲染）
class MarketKitBannerSection extends StatefulWidget {
  final List<MarketKitItem> kits;
  final VoidCallback? onKitApplied;

  const MarketKitBannerSection({
    super.key,
    required this.kits,
    this.onKitApplied,
  });

  @override
  State<MarketKitBannerSection> createState() => _MarketKitBannerSectionState();
}

class _MarketKitBannerSectionState extends State<MarketKitBannerSection> {
  String? _loadingKitId;

  Future<void> _openKitPreview(MarketKitItem item) async {
    if (_loadingKitId != null) return;
    setState(() => _loadingKitId = item.id);
    try {
      final manifest = await MarketKitFetcher.fetchKitManifest(item.kitUrl);
      if (!mounted) return;
      setState(() => _loadingKitId = null);
      final res = await showWorkspaceKitPreviewDialog(context, manifest);
      if (res != null && res.ok) {
        widget.onKitApplied?.call();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingKitId = null);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('加载开箱方案「${item.name}」失败：$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.kits.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final hint = Theme.of(context).hintColor;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 15, color: cs.primary),
              const SizedBox(width: 6),
              const Text(
                '开箱推荐方案（一键配齐）',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 88,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: widget.kits.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, idx) {
                final item = widget.kits[idx];
                final busy = _loadingKitId == item.id;
                return InkWell(
                  key: ValueKey('market_kit_card_${item.id}'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _openKitPreview(item),
                  child: Container(
                    width: 248,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withOpacity(0.35),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: cs.primary.withOpacity(0.28)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (busy)
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            else
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: cs.primary,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  '一键应用',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onPrimary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Text(
                          item.description.isNotEmpty
                              ? item.description
                              : '包含 ${item.itemCount} 项精选组件与默认布局',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: hint),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
