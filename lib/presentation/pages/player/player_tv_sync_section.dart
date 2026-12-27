import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import '../../../core/config/app_settings.dart';
import '../../../core/device/device_profile.dart';
import '../../../core/player/player_config.dart';
import '../../../core/player/player_tv_sync_helper.dart';
import '../../components/player/player_live_stats_banner.dart';

/// 播放器设置底板内嵌的「音画同步微调与 TV 解码模式」面板（适配遥控器分步按键调节）
class PlayerTvSyncSection extends StatefulWidget {
  final Player player;
  final ValueChanged<String>? onAppliedHint;
  final Future<void> Function(String mode)? onHwdecChanged;

  const PlayerTvSyncSection({
    super.key,
    required this.player,
    this.onAppliedHint,
    this.onHwdecChanged,
  });

  @override
  State<PlayerTvSyncSection> createState() => _PlayerTvSyncSectionState();
}

class _PlayerTvSyncSectionState extends State<PlayerTvSyncSection> {
  late int _delayMs = AppSettings.instance.playerAudioDelayMs;
  late String _hwdecMode = AppSettings.instance.tvHwdecMode;

  void _stepDelay(int deltaMs) {
    final next = (_delayMs + deltaMs).clamp(-2000, 2000);
    setState(() => _delayMs = next);
    unawaited(AppSettings.instance.setPlayerAudioDelayMs(next));
    unawaited(applyAudioDelayAndHwdec(widget.player, audioDelaySeconds: next / 1000.0));
    widget.onAppliedHint?.call('音频延迟微调: ${next >= 0 ? '+$next' : '$next'}ms');
  }

  void _resetDelay() {
    setState(() => _delayMs = 0);
    unawaited(AppSettings.instance.setPlayerAudioDelayMs(0));
    unawaited(applyAudioDelayAndHwdec(widget.player, audioDelaySeconds: 0.0));
    widget.onAppliedHint?.call('已重置音画延迟为 0ms');
  }

  void _selectHwdec(String mode, String label) {
    final isTv = DeviceProfile.isTv(context);
    setState(() => _hwdecMode = mode);
    unawaited(AppSettings.instance.setTvHwdecMode(mode));
    unawaited(applyAudioDelayAndHwdec(widget.player, hwdecMode: mode, isTv: isTv).then((_) {
      return widget.onHwdecChanged?.call(mode);
    }));
    widget.onAppliedHint?.call('解码模式已切换: $label');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final delayText = _delayMs == 0 ? '0ms (默认)' : '${_delayMs > 0 ? '+$_delayMs' : '$_delayMs'}ms';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('音画同步校准 (音频延迟)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const Spacer(),
            Text(delayText, style: TextStyle(fontSize: 12, color: theme.colorScheme.primary)),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ActionChip(label: const Text('-200ms', style: TextStyle(fontSize: 12)), onPressed: () => _stepDelay(-200)),
            ActionChip(label: const Text('-50ms', style: TextStyle(fontSize: 12)), onPressed: () => _stepDelay(-50)),
            ActionChip(label: const Text('重置 0ms', style: TextStyle(fontSize: 12)), onPressed: _resetDelay),
            ActionChip(label: const Text('+50ms', style: TextStyle(fontSize: 12)), onPressed: () => _stepDelay(50)),
            ActionChip(label: const Text('+200ms', style: TextStyle(fontSize: 12)), onPressed: () => _stepDelay(200)),
          ],
        ),
        const SizedBox(height: 12),
        PlayerLiveStatsBanner(player: widget.player),
        const SizedBox(height: 12),
        const Text('解码模式 (卡顿/掉帧/无画面可切换)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final opt in PlayerTvSyncHelper.buildHwdecOptions(isTv: DeviceProfile.isTv(context)))
              ChoiceChip(
                label: Text(opt.label, style: const TextStyle(fontSize: 12)),
                selected: _hwdecMode == opt.mode,
                onSelected: (_) => _selectHwdec(opt.mode, opt.label),
              ),
          ],
        ),
      ],
    );
  }
}
