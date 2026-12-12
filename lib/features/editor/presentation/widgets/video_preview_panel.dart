import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/theme/ward_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/models/ward_project.dart';
import '../../domain/timeline_operations.dart';

class VideoPreviewPanel extends StatefulWidget {
  const VideoPreviewPanel({
    super.key,
    required this.project,
    required this.playheadMs,
    required this.isPlaying,
    required this.onPlayheadChanged,
    required this.onPlaybackEnded,
    required this.onTapImport,
  });

  final WardProject project;
  final int playheadMs;
  final bool isPlaying;
  final ValueChanged<int> onPlayheadChanged;
  final VoidCallback onPlaybackEnded;
  final VoidCallback onTapImport;

  @override
  State<VideoPreviewPanel> createState() => _VideoPreviewPanelState();
}

class _VideoPreviewPanelState extends State<VideoPreviewPanel> {
  VideoPlayerController? _controller;
  String? _loadedPath;
  String? _loadedClipId;
  bool _isInitializing = false;
  Timer? _playbackTimer;
  DateTime _lastSeekTime = DateTime.fromMillisecondsSinceEpoch(0);
  bool _internalTickUpdating = false;

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant VideoPreviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_internalTickUpdating) {
      _internalTickUpdating = false;
      if (oldWidget.isPlaying != widget.isPlaying) {
        _syncPlayState();
      }
      return;
    }

    final lookup = TimelineOperations.findClipAtPosition(
      widget.project,
      widget.playheadMs,
    );
    if (lookup == null) {
      _disposeController();
      return;
    }

    final targetPath = lookup.clip.playbackPath;
    if (targetPath != _loadedPath || lookup.clip.id != _loadedClipId) {
      _syncController();
    } else {
      if (oldWidget.isPlaying != widget.isPlaying) {
        _syncPlayState();
      }
      if (!widget.isPlaying && oldWidget.playheadMs != widget.playheadMs) {
        _throttledSeek(lookup.sourcePositionMs);
      }
    }
  }

  Future<void> _syncController() async {
    final lookup = TimelineOperations.findClipAtPosition(
      widget.project,
      widget.playheadMs,
    );
    if (lookup == null) {
      _disposeController();
      return;
    }

    final path = lookup.clip.playbackPath;
    if (_loadedPath == path && _controller != null && _controller!.value.isInitialized) {
      _loadedClipId = lookup.clip.id;
      await _controller!.seekTo(Duration(milliseconds: lookup.sourcePositionMs));
      _syncPlayState();
      return;
    }

    if (_isInitializing) return;
    _isInitializing = true;

    final prev = _controller;
    _controller = null;
    _loadedPath = path;
    _loadedClipId = lookup.clip.id;
    _playbackTimer?.cancel();

    final file = File(path);
    if (!await file.exists()) {
      _isInitializing = false;
      await prev?.dispose();
      if (mounted) setState(() {});
      return;
    }

    final next = VideoPlayerController.file(file);
    try {
      await next.initialize();
      await next.seekTo(Duration(milliseconds: lookup.sourcePositionMs));
      await prev?.dispose();
      if (!mounted) {
        await next.dispose();
        return;
      }
      setState(() {
        _controller = next;
      });
      _syncPlayState();
    } catch (_) {
      await next.dispose();
    } finally {
      _isInitializing = false;
    }
  }

  void _syncPlayState() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;

    if (widget.isPlaying) {
      if (!ctrl.value.isPlaying) {
        ctrl.play();
      }
      _startPlaybackTimer();
    } else {
      _playbackTimer?.cancel();
      if (ctrl.value.isPlaying) {
        ctrl.pause();
      }
    }
  }

  void _startPlaybackTimer() {
    _playbackTimer?.cancel();
    _playbackTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      final ctrl = _controller;
      if (!mounted || ctrl == null || !ctrl.value.isInitialized || !widget.isPlaying) {
        return;
      }

      final lookup = TimelineOperations.findClipAtPosition(
        widget.project,
        widget.playheadMs,
      );
      if (lookup == null) {
        widget.onPlaybackEnded();
        return;
      }

      final posMs = ctrl.value.position.inMilliseconds;
      final clip = lookup.clip;

      if (posMs >= clip.trimEndMs - 20 || !ctrl.value.isPlaying && posMs >= clip.trimEndMs - 60) {
        final nextTimelineMs = clip.timelineEndMs;
        if (nextTimelineMs >= widget.project.totalDurationMs) {
          ctrl.pause();
          _playbackTimer?.cancel();
          _internalTickUpdating = true;
          widget.onPlayheadChanged(widget.project.totalDurationMs);
          widget.onPlaybackEnded();
        } else {
          // Advance into next clip
          widget.onPlayheadChanged(nextTimelineMs + 1);
        }
        return;
      }

      final clampedSource = posMs.clamp(clip.trimStartMs, clip.trimEndMs);
      final mappedTimeline =
          clip.timelineStartMs + ((clampedSource - clip.trimStartMs) / clip.speed).round();
      if (mappedTimeline != widget.playheadMs) {
        _internalTickUpdating = true;
        widget.onPlayheadChanged(mappedTimeline);
      }
    });
  }

  void _throttledSeek(int sourceMs) {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final now = DateTime.now();
    if (now.difference(_lastSeekTime).inMilliseconds < 50) return;
    _lastSeekTime = now;
    ctrl.seekTo(Duration(milliseconds: sourceMs));
  }

  void _disposeController() {
    _playbackTimer?.cancel();
    _controller?.dispose();
    _controller = null;
    _loadedPath = null;
    _loadedClipId = null;
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final clips = widget.project.primaryClips;

    if (clips.isEmpty) {
      return Container(
        color: Colors.black,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.video_call_rounded,
                  size: 52,
                  color: WardTheme.accent,
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.noClipsInTimeline,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: WardTheme.textSecondary),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: widget.onTapImport,
                  icon: const Icon(Icons.add_rounded),
                  label: Text(l10n.importVideo),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final lookup = TimelineOperations.findClipAtPosition(
      widget.project,
      widget.playheadMs,
    );
    final ctrl = _controller;

    return Container(
      color: Colors.black,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: widget.project.previewAspectRatio.clamp(0.4, 2.4),
              child: Container(
                color: const Color(0xFF06060A),
                clipBehavior: Clip.hardEdge,
                decoration: BoxDecoration(
                  border: Border.all(color: WardTheme.border, width: 1),
                ),
                child: (ctrl != null && ctrl.value.isInitialized)
                    ? FittedBox(
                        fit: BoxFit.contain,
                        child: SizedBox(
                          width: ctrl.value.size.width > 0
                              ? ctrl.value.size.width
                              : 16,
                          height: ctrl.value.size.height > 0
                              ? ctrl.value.size.height
                              : 9,
                          child: VideoPlayer(ctrl),
                        ),
                      )
                    : const Center(
                        child: CircularProgressIndicator(
                          color: WardTheme.accent,
                          strokeWidth: 2.5,
                        ),
                      ),
              ),
            ),
          ),
          if (lookup != null && lookup.clip.usesProxy)
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: WardTheme.border),
                ),
                child: Text(
                  l10n.proxyActiveBadge,
                  style: const TextStyle(
                    fontSize: 10,
                    color: WardTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
