import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/theme/ward_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../audio/data/audio_preview_mixer.dart';
import '../../../captions/presentation/caption_renderer_widget.dart';
import '../../domain/models/ward_project.dart';
import '../../domain/timeline_operations.dart';
import 'transition_picker_sheet.dart';

class VideoPreviewPanel extends StatefulWidget {
  const VideoPreviewPanel({
    super.key,
    required this.project,
    required this.playheadMs,
    required this.isPlaying,
    required this.onPlayheadChanged,
    required this.onPlaybackEnded,
    required this.onTapImport,
    this.onTapTextOverlay,
    this.onMoveTextOverlay,
  });

  final WardProject project;
  final int playheadMs;
  final bool isPlaying;
  final ValueChanged<int> onPlayheadChanged;
  final VoidCallback onPlaybackEnded;
  final VoidCallback onTapImport;
  final ValueChanged<TextOverlayItem>? onTapTextOverlay;
  final void Function(TextOverlayItem overlay, double posX, double posY)?
      onMoveTextOverlay;

  @override
  State<VideoPreviewPanel> createState() => _VideoPreviewPanelState();
}

class _VideoPreviewPanelState extends State<VideoPreviewPanel> {
  final AudioPreviewMixer _audioMixer = AudioPreviewMixer();
  VideoPlayerController? _controller;
  String? _loadedPath;
  String? _loadedClipId;
  bool _isInitializing = false;
  Timer? _playbackTimer;
  DateTime _lastSeekTime = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastTickTime = DateTime.now();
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
      _audioMixer.pauseAll();
      return;
    }

    if (lookup.clip.isFreezeFrame) {
      _disposeController();
      _loadedClipId = lookup.clip.id;
      _syncPlayState();
      return;
    }

    final targetPath = lookup.clip.playbackPath;
    if (targetPath != _loadedPath || lookup.clip.id != _loadedClipId) {
      _syncController();
    } else {
      _applyRealtimeAudioAndSpeed(lookup.clip);
      if (oldWidget.isPlaying != widget.isPlaying) {
        _syncPlayState();
      }
      if (!widget.isPlaying && oldWidget.playheadMs != widget.playheadMs) {
        _throttledSeek(_playerSeekPositionMs(lookup));
      }
    }
  }

  int _playerSeekPositionMs(ActiveClipLookup lookup) {
    final clip = lookup.clip;
    if (clip.isReversed &&
        clip.reversedPreviewPath != null &&
        clip.reversedPreviewPath!.isNotEmpty) {
      // Reversed preview file is already trimmed & reversed starting at 0.
      final localMs = (widget.playheadMs - clip.timelineStartMs)
          .clamp(0, clip.effectiveDurationMs);
      return (localMs * clip.speed).round().clamp(0, clip.trimmedSourceMs);
    }
    return lookup.sourcePositionMs;
  }

  Future<void> _applyRealtimeAudioAndSpeed(ClipItem clip) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;

    final localMs = (widget.playheadMs - clip.timelineStartMs)
        .clamp(0, clip.effectiveDurationMs);
    var gain = clip.effectiveVolumeAtMs(localMs);
    if (TimelineOperations.isDuckedAt(widget.project, clip, widget.playheadMs)) {
      gain *= TimelineOperations.duckingGainFactor;
    }
    await ctrl.setVolume(gain.clamp(0.0, 1.0));
    final instantSpeed = clip.instantaneousSpeedAtOutputMs(localMs);
    await ctrl.setPlaybackSpeed(instantSpeed.clamp(0.25, 4.0));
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

    if (lookup.clip.isFreezeFrame) {
      _disposeController();
      _loadedClipId = lookup.clip.id;
      if (mounted) setState(() {});
      _syncPlayState();
      return;
    }

    final path = lookup.clip.playbackPath;
    if (_loadedPath == path &&
        _controller != null &&
        _controller!.value.isInitialized) {
      _loadedClipId = lookup.clip.id;
      await _applyRealtimeAudioAndSpeed(lookup.clip);
      await _controller!.seekTo(
        Duration(milliseconds: _playerSeekPositionMs(lookup)),
      );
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
      await next.seekTo(Duration(milliseconds: _playerSeekPositionMs(lookup)));
      await prev?.dispose();
      if (!mounted) {
        await next.dispose();
        return;
      }
      setState(() {
        _controller = next;
      });
      await _applyRealtimeAudioAndSpeed(lookup.clip);
      _syncPlayState();
    } catch (_) {
      await next.dispose();
    } finally {
      _isInitializing = false;
    }
  }

  void _syncPlayState() {
    final lookup = TimelineOperations.findClipAtPosition(
      widget.project,
      widget.playheadMs,
    );
    final isFreeze = lookup?.clip.isFreezeFrame ?? false;
    final ctrl = _controller;

    if (widget.isPlaying) {
      if (!isFreeze && ctrl != null && ctrl.value.isInitialized) {
        if (!ctrl.value.isPlaying) {
          ctrl.play();
        }
      }
      _lastTickTime = DateTime.now();
      _startPlaybackTimer();
      _audioMixer.sync(
        project: widget.project,
        playheadMs: widget.playheadMs,
        isPlaying: true,
      );
    } else {
      _playbackTimer?.cancel();
      if (ctrl != null && ctrl.value.isInitialized && ctrl.value.isPlaying) {
        ctrl.pause();
      }
      _audioMixer.pauseAll();
    }
  }

  void _startPlaybackTimer() {
    _playbackTimer?.cancel();
    _playbackTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (!mounted || !widget.isPlaying) return;

      final lookup = TimelineOperations.findClipAtPosition(
        widget.project,
        widget.playheadMs,
      );
      if (lookup == null) {
        widget.onPlaybackEnded();
        return;
      }

      final clip = lookup.clip;
      final now = DateTime.now();
      final dtMs = now.difference(_lastTickTime).inMilliseconds.clamp(1, 120);
      _lastTickTime = now;

      if (clip.isFreezeFrame) {
        final nextMs = widget.playheadMs + dtMs;
        if (nextMs >= widget.project.totalDurationMs) {
          _playbackTimer?.cancel();
          _internalTickUpdating = true;
          widget.onPlayheadChanged(widget.project.totalDurationMs);
          widget.onPlaybackEnded();
        } else {
          _internalTickUpdating = true;
          widget.onPlayheadChanged(nextMs);
        }
        _audioMixer.sync(
          project: widget.project,
          playheadMs: widget.playheadMs,
          isPlaying: true,
        );
        return;
      }

      final ctrl = _controller;
      if (ctrl == null || !ctrl.value.isInitialized) return;

      _applyRealtimeAudioAndSpeed(clip);
      _audioMixer.sync(
        project: widget.project,
        playheadMs: widget.playheadMs,
        isPlaying: true,
      );

      final usingReversedProxy = clip.isReversed &&
          clip.reversedPreviewPath != null &&
          clip.reversedPreviewPath!.isNotEmpty;
      final posMs = ctrl.value.position.inMilliseconds;

      final endBoundMs = usingReversedProxy ? clip.trimmedSourceMs : clip.trimEndMs;
      if (posMs >= endBoundMs - 25 ||
          (!ctrl.value.isPlaying && posMs >= endBoundMs - 70)) {
        final nextTimelineMs = clip.timelineEndMs;
        if (nextTimelineMs >= widget.project.totalDurationMs) {
          ctrl.pause();
          _playbackTimer?.cancel();
          _internalTickUpdating = true;
          widget.onPlayheadChanged(widget.project.totalDurationMs);
          widget.onPlaybackEnded();
        } else {
          widget.onPlayheadChanged(nextTimelineMs + 1);
        }
        return;
      }

      final int mappedTimeline;
      if (usingReversedProxy) {
        mappedTimeline = clip.timelineStartMs + (posMs / clip.speed).round();
      } else if (clip.hasSpeedRamp) {
        final nextMs = widget.playheadMs + dtMs;
        mappedTimeline = nextMs.clamp(clip.timelineStartMs, clip.timelineEndMs);
      } else {
        final clampedSource = posMs.clamp(clip.trimStartMs, clip.trimEndMs);
        mappedTimeline = clip.timelineStartMs +
            ((clampedSource - clip.trimStartMs) / clip.speed).round();
      }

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
    if (now.difference(_lastSeekTime).inMilliseconds < 45) return;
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
    _audioMixer.dispose();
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
    final activeTransition = TimelineOperations.findActiveTransitionAt(
      widget.project,
      widget.playheadMs,
    );
    final meter = widget.isPlaying
        ? TimelineOperations.computeMixMeterAt(widget.project, widget.playheadMs)
        : const AudioMixMeterSample(level: 0.0, isClipping: false);
    final ctrl = _controller;

    Widget buildActiveVideoFrame() {
      if (lookup != null && lookup.clip.isFreezeFrame) {
        return File(lookup.clip.sourcePath).existsSync()
            ? Image.file(File(lookup.clip.sourcePath), fit: BoxFit.contain)
            : const SizedBox.shrink();
      }
      if (ctrl != null && ctrl.value.isInitialized) {
        return FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: ctrl.value.size.width > 0 ? ctrl.value.size.width : 16,
            height: ctrl.value.size.height > 0 ? ctrl.value.size.height : 9,
            child: VideoPlayer(ctrl),
          ),
        );
      }
      return const Center(
        child: CircularProgressIndicator(
          color: WardTheme.accent,
          strokeWidth: 2.5,
        ),
      );
    }

    Widget buildTransitionAwarePreview() {
      final activeWidget = buildActiveVideoFrame();
      if (activeTransition == null || lookup == null) {
        return activeWidget;
      }
      final isOutgoingLive = lookup.clip.id == activeTransition.leftClip.id;
      final otherThumbPath = isOutgoingLive
          ? activeTransition.rightClip.thumbnailPath
          : activeTransition.leftClip.thumbnailPath;
      final otherWidget =
          (otherThumbPath != null && File(otherThumbPath).existsSync())
              ? Image.file(
                  File(otherThumbPath),
                  fit: BoxFit.contain,
                  width: double.infinity,
                  height: double.infinity,
                )
              : Container(color: Colors.black);

      return TransitionVisualComposer(
        spec: activeTransition.spec,
        progress: activeTransition.easedProgress,
        outgoing: isOutgoingLive ? activeWidget : otherWidget,
        incoming: isOutgoingLive ? otherWidget : activeWidget,
      );
    }

    final activeOverlays = TimelineOperations.activeTextOverlaysAt(
      widget.project,
      widget.playheadMs,
    );
    final activeCaption = TimelineOperations.activeCaptionAt(
      widget.project,
      widget.playheadMs,
    );

    return Container(
      color: Colors.black,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: widget.project.previewAspectRatio.clamp(0.4, 2.4),
              child: LayoutBuilder(
                builder: (ctx, box) => Container(
                  color: const Color(0xFF06060A),
                  clipBehavior: Clip.hardEdge,
                  decoration: BoxDecoration(
                    border: Border.all(color: WardTheme.border, width: 1),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      buildTransitionAwarePreview(),
                      if (activeCaption != null)
                        CaptionPreviewOverlay(
                          segment: activeCaption,
                          settings: widget.project.captionSettings,
                          timelineMs: widget.playheadMs,
                        ),
                      for (final overlay in activeOverlays)
                        Positioned(
                          left: 8,
                          right: 8,
                          top: (overlay.posY * box.maxHeight - 28)
                              .clamp(4.0, box.maxHeight - 36),
                          child: GestureDetector(
                            onTap: () => widget.onTapTextOverlay?.call(overlay),
                            onPanUpdate: (d) {
                              final nextX =
                                  (overlay.posX + d.delta.dx / box.maxWidth)
                                      .clamp(0.1, 0.9);
                              final nextY =
                                  (overlay.posY + d.delta.dy / box.maxHeight)
                                      .clamp(0.1, 0.9);
                              widget.onMoveTextOverlay?.call(
                                overlay,
                                nextX,
                                nextY,
                              );
                            },
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Color(overlay.backgroundColorValue)
                                      .withValues(alpha: overlay.opacity * 0.6),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  overlay.text,
                                  textAlign: TextAlign.center,
                                  textDirection: TextDirection.rtl,
                                  style: TextStyle(
                                    fontFamily:
                                        overlay.font.effectiveFlutterFamily,
                                    fontWeight: overlay.font.fontWeight,
                                    fontSize: (overlay.fontSize *
                                            (box.maxWidth / 360.0))
                                        .clamp(12.0, 46.0),
                                    color: Color(overlay.colorValue)
                                        .withValues(alpha: overlay.opacity),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Live Audio Level Meter with Clipping Warning
          Positioned(
            left: 6,
            top: 16,
            bottom: 16,
            child: _LiveAudioLevelMeter(sample: meter),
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

class _LiveAudioLevelMeter extends StatelessWidget {
  const _LiveAudioLevelMeter({required this.sample});

  final AudioMixMeterSample sample;

  @override
  Widget build(BuildContext context) {
    final fillColor = sample.isClipping
        ? Colors.redAccent
        : sample.level > 0.72
            ? WardTheme.warning
            : WardTheme.success;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: sample.isClipping
                ? Colors.redAccent
                : WardTheme.surfaceElevated,
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: Container(
            width: 8,
            decoration: BoxDecoration(
              color: WardTheme.surfaceElevated.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: WardTheme.border, width: 0.8),
            ),
            alignment: Alignment.bottomCenter,
            clipBehavior: Clip.antiAlias,
            child: AnimatedFractionallySizedBox(
              duration: const Duration(milliseconds: 50),
              heightFactor: sample.level.clamp(0.0, 1.0),
              widthFactor: 1.0,
              child: Container(color: fillColor),
            ),
          ),
        ),
      ],
    );
  }
}
