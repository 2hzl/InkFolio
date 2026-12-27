import '../../domain/dsl/deep_page_models.dart';
import 'slot_registry.dart';

/// 从已安装 DeepApp 包中扫描出的应用专属命名插槽声明（`app:<appId>.<slot>`）
class DeclaredAppSlotMeta {
  final String slotId;
  final String appId;
  final String appName;
  final String pageId;
  final String layout;
  final String emptyFallback;
  final String description;

  const DeclaredAppSlotMeta({
    required this.slotId,
    required this.appId,
    required this.appName,
    required this.pageId,
    this.layout = 'column',
    this.emptyFallback = 'hide',
    this.description = '',
  });
}

/// 扫描 DeepApp 所有页面与复合组件树中的 `<ExtensionSlot>` 声明（排除 `scope: "host"` 与 `custom.*`）
List<DeclaredAppSlotMeta> scanDeclaredAppSlots(DeepAppPackage pkg) {
  final out = <DeclaredAppSlotMeta>[];
  final seen = <String>{};

  void visitNode(DeepNodeDefinition node, String pageLabel) {
    if (node.type == 'ExtensionSlot') {
      final rawSlot = '${node.props['slot'] ?? ''}'.trim();
      final scope = '${node.props['scope'] ?? 'app'}'.trim().toLowerCase();
      if (rawSlot.isNotEmpty &&
          scope != 'host' &&
          !rawSlot.startsWith('custom.')) {
        final fullId = rawSlot.startsWith('app:')
            ? rawSlot
            : SlotAndExtensionRegistry.scopedSlotName(pkg.id, rawSlot);
        if (SlotAndExtensionRegistry.isValidSlotName(fullId) && seen.add(fullId)) {
          final layout = '${node.props['layout'] ?? 'column'}'.trim();
          final fallback = '${node.props['emptyFallback'] ?? 'hide'}'.trim();
          final appDisplay = pkg.name.trim().isNotEmpty ? pkg.name.trim() : pkg.id;
          out.add(DeclaredAppSlotMeta(
            slotId: fullId,
            appId: pkg.id,
            appName: appDisplay,
            pageId: pageLabel,
            layout: layout.isEmpty ? 'column' : layout,
            emptyFallback: fallback.isEmpty ? 'hide' : fallback,
            description: '来源：$pageLabel · 布局 ${layout.isEmpty ? 'column' : layout}',
          ));
        }
      }
    }

    for (final child in node.children) {
      visitNode(child, pageLabel);
    }
    if (node.thenChild != null) visitNode(node.thenChild!, pageLabel);
    if (node.elseChild != null) visitNode(node.elseChild!, pageLabel);
    if (node.defaultCase != null) visitNode(node.defaultCase!, pageLabel);
    if (node.itemTemplate != null) visitNode(node.itemTemplate!, pageLabel);
    if (node.mobileFallback != null) visitNode(node.mobileFallback!, pageLabel);
    for (final c in node.cases.values) {
      visitNode(c, pageLabel);
    }
  }

  pkg.pages.forEach((pageId, page) {
    visitNode(page.root, '页面「$pageId」');
  });
  pkg.components.forEach((compId, comp) {
    visitNode(comp.root, '组件「$compId」');
  });
  return out;
}
