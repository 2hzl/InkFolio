import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import '../../../core/player/player_adaptive_decode_governor.dart';

/// 实时播放解码与丢帧诊断快照（仅设置面板打开期间轮询，零日常播放开销）
class PlayerLiveStatsSnapshot {
  final String hwdecCurrent;
  final String codec;
  final int width;
  final int height;
  final double? fps;
  final int voDrops;
  final int decoderDrops;
  final double? cacheSec;
  final AdaptiveLoadTier adaptiveTier;

  const PlayerLiveStatsSnapshot({
    this.hwdecCurrent = '',
    this.codec = '',
    this.width = 0,
    this.height = 0,
    this.fps,
    this.voDrops = 0,
    this.decoderDrops = 0,
    this.cacheSec,
    this.adaptiveTier = AdaptiveLoadTier.tier0,
  });

  bool get isSoftwareDecode {
    final norm = hwdecCurrent.trim().toLowerCase();
    return norm.isEmpty || norm == 'no' || norm == 'false';
  }

  String get decodeBadgeLabel {
    if (isSoftwareDecode) return '软解 (CPU)';
    final mode = hwdecCurrent.trim();
    return mode.contains('copy') ? '硬解拷回 ($mode)' : '硬解直通 ($mode)';
  }

  String get resolutionLabel => (width > 0 && height > 0) ? '$width×$height' : '未知';

  String? get warningHint {
    final is4kLike = width >= 3840 || height >= 1600;
    if (isSoftwareDecode && (height >= 1080 || width >= 1920) && (fps ?? 0) >= 50) {
      return '高帧率高清正走 CPU 软解，建议切换硬解模式降低卡顿';
    }
    if (hwdecCurrent.toLowerCase().contains('copy') && is4kLike) {
      return '4K 当前为拷贝硬解 (VO 丢帧 $voDrops)，易卡顿/音画不同步，建议切换直通硬解';
    }
    if (decoderDrops > 0) {
      return '检测到解码层丢帧 ($decoderDrops)，建议切换硬解直通或降低清晰度';
    }
    if (voDrops > 60) {
      return '显示层丢帧较多 ($voDrops)，易造成卡顿与音画不同步';
    }
    return null;
  }

  static Future<PlayerLiveStatsSnapshot> readFromPlayer(Player player) async {
    final platform = player.platform as dynamic;
    Future<String> prop(String key) async {
      try {
        final v = await platform.getProperty(key);
        return v?.toString().trim() ?? '';
      } catch (_) {
        return '';
      }
    }

    final results = await Future.wait([
      prop('hwdec-current'),
      prop('video-codec'),
      prop('estimated-vf-fps'),
      prop('frame-drop-count'),
      prop('decoder-frame-drop-count'),
      prop('demuxer-cache-duration'),
    ]);

    return PlayerLiveStatsSnapshot(
      hwdecCurrent: results[0],
      codec: results[1],
      width: player.state.width ?? 0,
      height: player.state.height ?? 0,
      fps: double.tryParse(results[2]),
      voDrops: int.tryParse(results[3]) ?? 0,
      decoderDrops: int.tryParse(results[4]) ?? 0,
      cacheSec: double.tryParse(results[5]),
      adaptiveTier: PlayerAdaptiveDecodeGovernor.instance.activeTierFor(player),
    );
  }
}

/// 播放器设置底板内嵌的实时解码/丢帧诊断条
class PlayerLiveStatsBanner extends StatefulWidget {
  final Player player;
  final Duration pollInterval;

  const PlayerLiveStatsBanner({
    super.key,
    required this.player,
    this.pollInterval = const Duration(milliseconds: 800),
  });

  @override
  State<PlayerLiveStatsBanner> createState() => _PlayerLiveStatsBannerState();
}

class _PlayerLiveStatsBannerState extends State<PlayerLiveStatsBanner> {
  Timer? _timer;
  PlayerLiveStatsSnapshot _snapshot = const PlayerLiveStatsSnapshot();

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(widget.pollInterval, (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final next = await PlayerLiveStatsSnapshot.readFromPlayer(widget.player);
    if (!mounted) return;
    setState(() => _snapshot = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isSw = _snapshot.isSoftwareDecode;
    final badgeColor = isSw
        ? (isDark ? Colors.orangeAccent : const Color(0xFFB45309))
        : (isDark ? Colors.greenAccent : const Color(0xFF15803D));
    final warnColor = isDark ? Colors.orangeAccent : const Color(0xFFB45309);
    final fpsText = _snapshot.fps != null ? '${_snapshot.fps!.toStringAsFixed(1)} fps' : '--';
    final cacheText = _snapshot.cacheSec != null ? '${_snapshot.cacheSec!.toStringAsFixed(1)}s' : '--';
    final hint = _snapshot.warningHint;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.55),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor.withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Text('实时解码诊断', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor.withOpacity(isDark ? 0.16 : 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _snapshot.decodeBadgeLabel,
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: badgeColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text('规格: ${_snapshot.resolutionLabel}', style: TextStyle(fontSize: 11, color: theme.hintColor)),
              if (_snapshot.codec.isNotEmpty)
                Text('编码: ${_snapshot.codec}', style: TextStyle(fontSize: 11, color: theme.hintColor)),
              Text('输出: $fpsText', style: TextStyle(fontSize: 11, color: theme.hintColor)),
              Text('丢帧(VO/Dec): ${_snapshot.voDrops}/${_snapshot.decoderDrops}', style: TextStyle(fontSize: 11, color: theme.hintColor)),
              Text('缓冲: $cacheText', style: TextStyle(fontSize: 11, color: theme.hintColor)),
              Text('自适应: ${_snapshot.adaptiveTier.displayLabel}', style: TextStyle(fontSize: 11, color: theme.hintColor)),
            ],
          ),
          if (hint != null) ...[
            const SizedBox(height: 5),
            Text(hint, style: TextStyle(fontSize: 11, color: warnColor)),
          ],
        ],
      ),
    );
  }
}
