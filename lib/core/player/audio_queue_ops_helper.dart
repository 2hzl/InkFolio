import 'dart:math';
import '../database/app_database.dart';
import '../history/history_replay_service.dart';
import 'models/music_track.dart';

/// 音频队列增删重排、相邻选曲与进度/足迹持久化助手（从 AudioService 拆出以保持单文件精简）
class AudioQueueOpsHelper {
  AudioQueueOpsHelper._();

  static int pickAdjacentIndex(int length, int currentIndex, AudioLoopMode loopMode, {required bool forward}) {
    if (length <= 1) return 0;
    if (loopMode == AudioLoopMode.shuffle) {
      final candidates = List.generate(length, (i) => i)..remove(currentIndex);
      return candidates[Random().nextInt(candidates.length)];
    }
    return forward ? (currentIndex + 1) % length : (currentIndex - 1 + length) % length;
  }

  /// 防止底层播放器瞬态发出 Duration.zero 抹掉已知有效总时长
  static Duration resolveEffectiveDuration({
    required Duration incoming,
    required Duration current,
    Duration? trackDuration,
  }) {
    if (incoming > Duration.zero) return incoming;
    if (current > Duration.zero) return current;
    if (trackDuration != null && trackDuration > Duration.zero) return trackDuration;
    return Duration.zero;
  }

  /// 夹紧 seek 目标时间（杜绝负时长或越界到总时长之后）
  static Duration clampSeekTarget(Duration target, Duration duration) {
    if (target <= Duration.zero) return Duration.zero;
    if (duration > Duration.zero && target > duration) return duration;
    return target;
  }

  /// 按精确索引优先定位曲目，避免播放列表出现重复 id 时切歌总跳回第一首
  static int resolvePlaylistIndex(List<AudioTrack> playlist, AudioTrack track, {int? preferredIndex}) {
    if (preferredIndex != null &&
        preferredIndex >= 0 &&
        preferredIndex < playlist.length &&
        playlist[preferredIndex].id == track.id) {
      return preferredIndex;
    }
    return playlist.indexWhere((t) => t.id == track.id);
  }

  /// 判定点「上一曲」时是重播当前曲还是直接切回上一曲（错误/EOF/2.5s内连按均直切上一曲）
  static bool shouldRestartCurrentOnPrevious({
    required Duration position,
    required int playlistLength,
    required bool hasPlaybackError,
    required bool isCompleted,
    required int lastPrevRestartAtMs,
    required int nowMs,
    int doubleTapWindowMs = 2500,
  }) {
    if (hasPlaybackError || isCompleted) return false;
    if (playlistLength <= 1) return true;
    if (position.inSeconds <= 3) return false;
    if (lastPrevRestartAtMs > 0 && (nowMs - lastPrevRestartAtMs) < doubleTapWindowMs) return false;
    return true;
  }

  /// 计算「上一曲」目标索引：随机模式下优先回溯真实播放历史栈，避免乱跳
  static int resolvePreviousTargetIndex({
    required int length,
    required int currentIndex,
    required AudioLoopMode loopMode,
    required List<int> historyIndices,
  }) {
    if (length <= 1) return 0;
    if (loopMode == AudioLoopMode.shuffle) {
      while (historyIndices.isNotEmpty) {
        final prev = historyIndices.removeLast();
        if (prev >= 0 && prev < length && prev != currentIndex) return prev;
      }
    }
    final safeCur = currentIndex < 0 ? 0 : currentIndex;
    return (safeCur - 1 + length) % length;
  }

  /// 过滤失效/空播与同一请求短时间内的重复 completed 事件（避免列表循环连跳或死循环）
  static bool shouldAcceptTrackCompletion({
    required bool hasTrack,
    required bool requestMatched,
    required Duration duration,
    required Duration position,
    required int playRequest,
    required int lastCompletedRequest,
    required int lastCompletedAtMs,
    required int nowMs,
    int cooldownMs = 1200,
  }) {
    if (!hasTrack || !requestMatched) return false;
    if (duration <= Duration.zero && position <= Duration.zero) return false;
    if (position.inSeconds < 3 && duration.inSeconds > 10) return false;
    if (playRequest == lastCompletedRequest && (nowMs - lastCompletedAtMs) < cooldownMs) return false;
    return true;
  }

  static int insertPlayNext(List<AudioTrack> playlist, int currentIndex, AudioTrack track) {
    final existingIdx = playlist.indexWhere((t) => t.id == track.id);
    if (existingIdx != -1 && existingIdx == currentIndex) return currentIndex;
    var nextCurrentIdx = currentIndex;
    AudioTrack item = track;
    if (existingIdx != -1) {
      item = playlist.removeAt(existingIdx);
      if (existingIdx < nextCurrentIdx) nextCurrentIdx--;
    }
    final insertIdx = ((nextCurrentIdx < 0 ? 0 : nextCurrentIdx) + 1).clamp(0, playlist.length);
    playlist.insert(insertIdx, item);
    return nextCurrentIdx;
  }

  static int reorder(List<AudioTrack> playlist, AudioTrack? current, int currentIndex, int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= playlist.length || newIndex < 0 || newIndex > playlist.length || oldIndex == newIndex) {
      return currentIndex;
    }
    final targetIndex = oldIndex < newIndex ? newIndex - 1 : newIndex;
    final item = playlist.removeAt(oldIndex);
    playlist.insert(targetIndex, item);
    return current != null ? playlist.indexWhere((t) => t.id == current.id) : currentIndex;
  }

  static Future<DateTime> flushProgress({
    required AudioTrack? track,
    required int currentIndex,
    required Duration position,
    required Duration duration,
    required DateTime lastHistorySyncAt,
    bool force = false,
  }) async {
    if (track == null || track.isLive || position.inMilliseconds <= 1000) return lastHistorySyncAt;
    if (track.effectiveIsAudiobook && track.bookId != null) {
      await AppDatabase.instance.saveAudiobookProgress(track.bookId!, track.chapterIndex ?? currentIndex, position.inMilliseconds);
    }
    final now = DateTime.now();
    if (position.inSeconds > 3 && (force || now.difference(lastHistorySyncAt).inSeconds >= 5)) {
      final series = (track.album != null && track.album!.isNotEmpty) ? track.album! : track.artist;
      await AppDatabase.instance.updateHistoryProgress(
        ruleTitle: track.ruleTitle ?? '音频',
        seriesTitle: series,
        episodeTitle: track.title,
        detailUrl: track.detailUrl ?? '',
        progress: position.inSeconds,
        duration: duration.inSeconds,
      );
      return now;
    }
    return lastHistorySyncAt;
  }

  static Future<void> recordHistory({
    required AudioTrack track,
    required List<AudioTrack> playlist,
    required int currentIndex,
    required Duration position,
    required Duration duration,
  }) {
    final m = HistoryReplayService.buildAudioHistoryMetadata(track, playlist: playlist, currentIndex: currentIndex);
    final series = (track.album != null && track.album!.isNotEmpty) ? track.album! : track.artist;
    return AppDatabase.instance.addHistory(
      ruleTitle: track.ruleTitle ?? '音频',
      seriesTitle: series,
      episodeTitle: track.title,
      detailUrl: track.detailUrl ?? '',
      videoUrl: track.url,
      picUrl: track.coverUrl,
      mediaType: m.mediaType,
      sourceUrl: m.sourceUrl,
      extraJson: m.extraJson,
      progress: position.inSeconds,
      duration: duration.inSeconds,
    );
  }
}
