import '../kernel/contribution_models.dart';
import '../kernel/contribution_registry.dart';
import '../kernel/slot_mount_models.dart';

/// 互斥视觉槽（主页 / 音频背景）切换建议，用于向用户展示轻量一键切换提示
class ExclusiveSlotSwitchSuggestion {
  final String slotId;
  final String uniqueKey;
  final String label;
  final String providerId;

  const ExclusiveSlotSwitchSuggestion({
    required this.slotId,
    required this.uniqueKey,
    required this.label,
    required this.providerId,
  });

  String get slotDisplayName =>
      slotId == 'home.surface' ? '默认主页' : '音频播放背景';
}

/// 声明即自动挂载结果摘要
class SlotAutoMountReport {
  final List<ContributedSlotDescriptor> autoEnabledSlots;
  final List<ContributedSlotDescriptor> autoActivatedExclusiveSlots;
  final List<ExclusiveSlotSwitchSuggestion> switchSuggestions;

  const SlotAutoMountReport({
    this.autoEnabledSlots = const [],
    this.autoActivatedExclusiveSlots = const [],
    this.switchSuggestions = const [],
  });

  bool get hasAnyChange =>
      autoEnabledSlots.isNotEmpty ||
      autoActivatedExclusiveSlots.isNotEmpty ||
      switchSuggestions.isNotEmpty;

  String buildFriendlySummary() {
    if (autoActivatedExclusiveSlots.isNotEmpty) {
      final first = autoActivatedExclusiveSlots.first;
      final place = first.slot == 'home.surface' ? '默认主页' : '音频背景';
      return '已自动设为$place「${first.label.isNotEmpty ? first.label : first.providerId}」';
    }
    if (autoEnabledSlots.isNotEmpty) {
      final first = autoEnabledSlots.first;
      return '已自动就位到「${friendlySlotLocation(first.slot)}」';
    }
    return '';
  }

  static String friendlySlotLocation(String slotId) => switch (slotId) {
        'home.surface' => '默认主页',
        'player.background' => '音频播放背景',
        'sidebar.nav' || 'sidebar.panel' => '侧边栏',
        'browser.toolbar' => '墨海浏览器工具栏',
        'browser.newTab' => '浏览器新标签页',
        'player.sidebar' || 'player.drawer' => '播放器侧栏',
        'player.toolbar' || 'player.controlBar' => '播放器工具栏',
        'player.overlay' => '播放器画面浮层',
        _ when slotId.startsWith('app:') => '小程序扩展位',
        _ when slotId.startsWith('custom.') => '自定义位置',
        _ => '界面扩展区',
      };
}

/// 安装即就位自动挂载协调器：
/// - 普通槽位：确保默认启用（无需手动去插槽管理找位置）；
/// - 互斥视觉槽（`home.surface` / `player.background`）：当前为空时立即自动激活；
///   当前已有激活项时不粗暴覆盖，而是返回轻量 `ExclusiveSlotSwitchSuggestion` 供用户一键切换。
class SlotAutoMountHelper {
  SlotAutoMountHelper._();

  static const Set<String> exclusiveSlots = {
    'home.surface',
    'player.background',
  };

  static Future<SlotAutoMountReport> applyPostInstallDefaults({
    required Set<String> installedProviderIds,
    bool persist = true,
  }) async {
    if (installedProviderIds.isEmpty) {
      return const SlotAutoMountReport();
    }
    final ext = ContributionRegistry.instance.extensions;
    final candidates = ext.allRegisteredSlots
        .where((s) => installedProviderIds.contains(s.providerId))
        .toList();
    if (candidates.isEmpty) {
      return const SlotAutoMountReport();
    }

    final autoEnabled = <ContributedSlotDescriptor>[];
    final autoActivated = <ContributedSlotDescriptor>[];
    final suggestions = <ExclusiveSlotSwitchSuggestion>[];
    var assemblyDirty = false;

    for (final desc in candidates) {
      if (exclusiveSlots.contains(desc.slot)) {
        final currentKey = desc.slot == 'home.surface'
            ? ext.activeHomeSurfaceKey
            : ext.activeAudioBackgroundKey;
        if (currentKey == null || currentKey.trim().isEmpty) {
          if (desc.slot == 'home.surface') {
            ext.setActiveHomeSurface(desc.uniqueKey);
          } else {
            ext.setActiveAudioBackground(desc.uniqueKey);
          }
          autoActivated.add(desc);
          assemblyDirty = true;
        } else if (currentKey != desc.uniqueKey) {
          suggestions.add(
            ExclusiveSlotSwitchSuggestion(
              slotId: desc.slot,
              uniqueKey: desc.uniqueKey,
              label: desc.label.isNotEmpty ? desc.label : desc.providerId,
              providerId: desc.providerId,
            ),
          );
        }
      } else {
        if (!ext.isSlotEnabled(desc.uniqueKey)) {
          ext.setSlotEnabled(desc.uniqueKey, true);
          assemblyDirty = true;
        }
        autoEnabled.add(desc);
      }
    }

    if (assemblyDirty) {
      if (persist) {
        await UserSlotMountStore.instance.saveAssemblyState();
      } else {
        ContributionRegistry.instance.notifyContributionChanged();
      }
    }

    return SlotAutoMountReport(
      autoEnabledSlots: autoEnabled,
      autoActivatedExclusiveSlots: autoActivated,
      switchSuggestions: suggestions,
    );
  }
}
