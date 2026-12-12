import 'dart:io';

import 'package:just_audio/just_audio.dart';

import '../../editor/domain/models/ward_project.dart';
import '../../editor/domain/timeline_operations.dart';

/// Synchronizes playback of separate audio tracks (detached audio, music,
/// voiceover, and sound effects) with the video preview playhead.
class AudioPreviewMixer {
  final Map<String, AudioPlayer> _players = {};
  final Map<String, String> _loadedPaths = {};

  Future<void> sync({
    required WardProject project,
    required int playheadMs,
    required bool isPlaying,
  }) async {
    final audioClips = project.allAudioClips;
    final validIds = audioClips.map((c) => c.id).toSet();

    // Dispose removed clips
    final toRemove = _players.keys.where((id) => !validIds.contains(id)).toList();
    for (final id in toRemove) {
      await _players.remove(id)?.dispose();
      _loadedPaths.remove(id);
    }

    for (final clip in audioClips) {
      final isInRange =
          playheadMs >= clip.timelineStartMs && playheadMs < clip.timelineEndMs;
      final player = _players[clip.id];

      if (!isPlaying || !isInRange || clip.isMuted) {
        if (player != null && player.playing) {
          await player.pause();
        }
        continue;
      }

      if (!File(clip.sourcePath).existsSync()) continue;

      final activePlayer = player ?? (_players[clip.id] = AudioPlayer());
      if (_loadedPaths[clip.id] != clip.sourcePath) {
        try {
          await activePlayer.setFilePath(clip.sourcePath);
          _loadedPaths[clip.id] = clip.sourcePath;
        } catch (_) {
          continue;
        }
      }

      final localMs = playheadMs - clip.timelineStartMs;
      final desiredSourceMs =
          (clip.trimStartMs + (localMs * clip.speed).round())
              .clamp(clip.trimStartMs, clip.trimEndMs);

      var gain = clip.effectiveVolumeAtMs(localMs);
      if (TimelineOperations.isDuckedAt(project, clip, playheadMs)) {
        gain *= TimelineOperations.duckingGainFactor;
      }
      // Android AudioPlayer caps native gain at 1.0 (full 0..200% boost is rendered in FFmpeg).
      await activePlayer.setVolume(gain.clamp(0.0, 1.0));
      await activePlayer.setSpeed(clip.speed.clamp(0.25, 4.0));

      final currentPosMs = activePlayer.position.inMilliseconds;
      if ((currentPosMs - desiredSourceMs).abs() > 140) {
        await activePlayer.seek(Duration(milliseconds: desiredSourceMs));
      }

      if (!activePlayer.playing) {
        activePlayer.play();
      }
    }
  }

  Future<void> pauseAll() async {
    for (final player in _players.values) {
      if (player.playing) {
        await player.pause();
      }
    }
  }

  Future<void> dispose() async {
    for (final player in _players.values) {
      await player.dispose();
    }
    _players.clear();
    _loadedPaths.clear();
  }
}
