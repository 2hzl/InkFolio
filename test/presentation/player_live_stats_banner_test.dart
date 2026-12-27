import 'package:flutter_test/flutter_test.dart';
import 'package:deepcloud_mobile/presentation/components/player/player_live_stats_banner.dart';

void main() {
  test('PlayerLiveStatsSnapshot 准确识别软解、拷贝硬解、直通硬解与 4K60 告警文案', () {
    const sw4k60 = PlayerLiveStatsSnapshot(
      hwdecCurrent: 'no',
      codec: 'hevc',
      width: 3840,
      height: 2160,
      fps: 60.0,
      voDrops: 3,
      decoderDrops: 0,
      cacheSec: 4.5,
    );
    expect(sw4k60.isSoftwareDecode, isTrue);
    expect(sw4k60.decodeBadgeLabel, '软解 (CPU)');
    expect(sw4k60.resolutionLabel, '3840×2160');
    expect(sw4k60.warningHint, contains('CPU 软解'));

    const copy4k = PlayerLiveStatsSnapshot(
      hwdecCurrent: 'd3d11va-copy',
      width: 3840,
      height: 1634,
      fps: 60.0,
      voDrops: 1006,
    );
    expect(copy4k.isSoftwareDecode, isFalse);
    expect(copy4k.decodeBadgeLabel, '硬解拷回 (d3d11va-copy)');
    expect(copy4k.warningHint, contains('拷贝硬解'));
    expect(copy4k.warningHint, contains('1006'));

    const decDrops = PlayerLiveStatsSnapshot(
      hwdecCurrent: 'mediacodec',
      width: 1920,
      height: 1080,
      fps: 60.0,
      decoderDrops: 5,
    );
    expect(decDrops.isSoftwareDecode, isFalse);
    expect(decDrops.decodeBadgeLabel, '硬解直通 (mediacodec)');
    expect(decDrops.warningHint, contains('解码层丢帧 (5)'));

    const healthy = PlayerLiveStatsSnapshot(
      hwdecCurrent: 'd3d11va',
      width: 3840,
      height: 2160,
      fps: 60.0,
    );
    expect(healthy.warningHint, isNull);
  });
}
