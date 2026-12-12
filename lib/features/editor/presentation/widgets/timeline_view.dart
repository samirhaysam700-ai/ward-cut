import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/ward_theme.dart';
import '../../../../core/utils/time_formatter.dart';
import '../../../captions/domain/caption_models.dart';
import '../../domain/models/ward_project.dart';
import '../../domain/timeline_operations.dart';

class TimelineView extends StatefulWidget {
  const TimelineView({
    super.key,
    required this.project,
    required this.selectedClipId,
    required this.playheadMs,
    required this.pixelsPerSecond,
    required this.isPlaying,
    required this.onScrubToMs,
    required this.onSelectClip,
    required this.onZoomChanged,
    required this.onTrimClip,
    required this.onReorderVideoClips,
    required this.onMoveAudioClip,
    required this.onTapTransitionJunction,
    this.onMoveCaptionSegment,
  });

  final WardProject project;
  final String? selectedClipId;
  final int playheadMs;
  final double pixelsPerSecond;
  final bool isPlaying;
  final ValueChanged<int> onScrubToMs;
  final ValueChanged<String?> onSelectClip;
  final ValueChanged<double> onZoomChanged;
  final void Function(String clipId, int newTrimStartMs, int newTrimEndMs)
      onTrimClip;
  final void Function(int oldIndex, int newIndex) onReorderVideoClips;
  final void Function(String clipId, int newStartMs) onMoveAudioClip;
  final void Function(ClipItem leftClip, ClipItem rightClip)
      onTapTransitionJunction;
  final void Function(String segmentId, int newStartMs)? onMoveCaptionSegment;

  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> {
  final ScrollController _scrollController = ScrollController();
  bool _isUserScrolling = false;
  double _baseZoom = 64.0;
  int? _lastSnappedMs;

  @override
  void didUpdateWidget(covariant TimelineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isUserScrolling &&
        (oldWidget.playheadMs != widget.playheadMs ||
            oldWidget.pixelsPerSecond != widget.pixelsPerSecond)) {
      _jumpScrollToPlayhead();
    }
  }

  void _jumpScrollToPlayhead() {
    if (!_scrollController.hasClients) return;
    final targetOffset = (widget.playheadMs / 1000.0) * widget.pixelsPerSecond;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final clamped = targetOffset.clamp(0.0, maxScroll);
    if ((_scrollController.offset - clamped).abs() > 0.5) {
      _scrollController.jumpTo(clamped);
    }
  }

  int _applySnapping(int rawMs, {bool haptic = false}) {
    const snapThresholdMs = 95;
    final snapTargets = <int>[0];
    for (final clip in widget.project.primaryClips) {
      snapTargets
        ..add(clip.timelineStartMs)
        ..add(clip.timelineEndMs);
    }
    for (final clip in widget.project.allAudioClips) {
      snapTargets
        ..add(clip.timelineStartMs)
        ..add(clip.timelineEndMs);
    }

    for (final target in snapTargets) {
      if ((rawMs - target).abs() <= snapThresholdMs) {
        if (haptic && _lastSnappedMs != target) {
          _lastSnappedMs = target;
          HapticFeedback.selectionClick();
        }
        return target;
      }
    }
    _lastSnappedMs = null;
    return rawMs;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final videoClips = widget.project.primaryClips;
    final audioTracks = widget.project.audioTracks;
    final totalMs = widget.project.totalDurationMs;
    final pps = widget.pixelsPerSecond;

    return LayoutBuilder(
      builder: (context, constraints) {
        final halfWidth = constraints.maxWidth / 2;
        final contentWidth =
            ((totalMs / 1000.0) * pps).clamp(160.0, 200000.0);

        return Directionality(
          textDirection: TextDirection.ltr,
          child: Container(
            color: WardTheme.surface,
            child: GestureDetector(
              onScaleStart: (details) {
                if (details.pointerCount >= 2) {
                  _baseZoom = widget.pixelsPerSecond;
                }
              },
              onScaleUpdate: (details) {
                if (details.pointerCount >= 2) {
                  widget.onZoomChanged(
                    (_baseZoom * details.scale).clamp(20.0, 240.0),
                  );
                }
              },
              child: Stack(
                children: [
                  NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification is ScrollStartNotification &&
                          notification.dragDetails != null) {
                        _isUserScrolling = true;
                      } else if (notification is ScrollUpdateNotification &&
                          _isUserScrolling) {
                        final rawMs =
                            ((_scrollController.offset / pps) * 1000).round();
                        final clamped =
                            totalMs <= 0 ? 0 : rawMs.clamp(0, totalMs);
                        final snapped = _applySnapping(clamped, haptic: true);
                        widget.onScrubToMs(snapped);
                      } else if (notification is ScrollEndNotification &&
                          _isUserScrolling) {
                        _isUserScrolling = false;
                        final rawMs =
                            ((_scrollController.offset / pps) * 1000).round();
                        final snapped = totalMs <= 0
                            ? 0
                            : _applySnapping(rawMs.clamp(0, totalMs));
                        widget.onScrubToMs(snapped);
                      }
                      return false;
                    },
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      scrollDirection: Axis.horizontal,
                      physics: const ClampingScrollPhysics(),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: halfWidth),
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Time Ruler
                              SizedBox(
                                height: 24,
                                width: contentWidth,
                                child: CustomPaint(
                                  painter: _TimeRulerPainter(
                                    totalMs: totalMs < 3000 ? 3000 : totalMs,
                                    pixelsPerSecond: pps,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              // Primary Video Track with long-press reorder
                              SizedBox(
                                height: 66,
                                child: videoClips.isEmpty
                                    ? Container(
                                        width: 140,
                                        decoration: BoxDecoration(
                                          color: WardTheme.surfaceElevated,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: WardTheme.border,
                                          ),
                                        ),
                                      )
                                    : Row(
                                        children: [
                                          for (var index = 0;
                                              index < videoClips.length;
                                              index++) ...[
                                            Builder(
                                              builder: (ctx) {
                                                final clip = videoClips[index];
                                                final width =
                                                    ((clip.effectiveDurationMs /
                                                                1000.0) *
                                                            pps)
                                                        .clamp(32.0, 20000.0);
                                                final isSelected = clip.id ==
                                                    widget.selectedClipId;
                                                return DragTarget<int>(
                                                  onAcceptWithDetails:
                                                      (details) {
                                                    HapticFeedback
                                                        .mediumImpact();
                                                    widget.onReorderVideoClips(
                                                      details.data,
                                                      index > details.data
                                                          ? index + 1
                                                          : index,
                                                    );
                                                  },
                                                  builder: (ctx, cand, _) {
                                                    final tile =
                                                        _TimelineClipTile(
                                                      key: ValueKey(clip.id),
                                                      clip: clip,
                                                      width: width,
                                                      pixelsPerSecond: pps,
                                                      isSelected: isSelected,
                                                      highlightDrop:
                                                          cand.isNotEmpty,
                                                      onTap: () {
                                                        HapticFeedback
                                                            .selectionClick();
                                                        widget.onSelectClip(
                                                          clip.id,
                                                        );
                                                      },
                                                      onTrimEndCommitted:
                                                          (newStart, newEnd) {
                                                        HapticFeedback
                                                            .selectionClick();
                                                        widget.onTrimClip(
                                                          clip.id,
                                                          newStart,
                                                          newEnd,
                                                        );
                                                      },
                                                    );

                                                    return LongPressDraggable<
                                                        int>(
                                                      data: index,
                                                      onDragStarted: () =>
                                                          HapticFeedback
                                                              .mediumImpact(),
                                                      feedback: Opacity(
                                                        opacity: 0.85,
                                                        child: Material(
                                                          color: Colors
                                                              .transparent,
                                                          child: SizedBox(
                                                            width: width.clamp(
                                                              64.0,
                                                              160.0,
                                                            ),
                                                            height: 58,
                                                            child: tile,
                                                          ),
                                                        ),
                                                      ),
                                                      childWhenDragging:
                                                          Opacity(
                                                        opacity: 0.35,
                                                        child: tile,
                                                      ),
                                                      child: tile,
                                                    );
                                                  },
                                                );
                                              },
                                            ),
                                            if (index < videoClips.length - 1)
                                              _TransitionJunctionButton(
                                                hasTransition: videoClips[index]
                                                        .transitionOut
                                                        ?.isActive ??
                                                    false,
                                                onTap: () {
                                                  HapticFeedback
                                                      .selectionClick();
                                                  widget
                                                      .onTapTransitionJunction(
                                                    videoClips[index],
                                                    videoClips[index + 1],
                                                  );
                                                },
                                              ),
                                          ],
                                        ],
                                      ),
                              ),
                              // Draggable Captions Track
                              if (widget.project.captions.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                SizedBox(
                                  height: 30,
                                  width: contentWidth + 80,
                                  child: Stack(
                                    children: widget.project.captions.map((seg) {
                                      final left = (seg.startMs / 1000.0) * pps;
                                      final width =
                                          ((seg.durationMs / 1000.0) * pps)
                                              .clamp(42.0, 20000.0);
                                      return Positioned(
                                        left: left,
                                        top: 0,
                                        bottom: 0,
                                        child: _CaptionTrackTile(
                                          key: ValueKey(seg.id),
                                          segment: seg,
                                          width: width,
                                          pixelsPerSecond: pps,
                                          onMovedMs: (newStart) {
                                            final snapped = _applySnapping(
                                              newStart,
                                              haptic: true,
                                            );
                                            widget.onMoveCaptionSegment?.call(
                                              seg.id,
                                              snapped,
                                            );
                                          },
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ),
                              ],
                              // Independent Audio Tracks (Detached audio, Music, Voiceover, SFX)
                              for (final track in audioTracks)
                                if (track.clips.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    height: 40,
                                    width: contentWidth + 80,
                                    child: Stack(
                                      children: track.clips.map((audioClip) {
                                        final left =
                                            (audioClip.timelineStartMs / 1000.0) *
                                                pps;
                                        final width =
                                            ((audioClip.effectiveDurationMs /
                                                        1000.0) *
                                                    pps)
                                                .clamp(36.0, 20000.0);
                                        final isSelected = audioClip.id ==
                                            widget.selectedClipId;
                                        return Positioned(
                                          left: left,
                                          top: 0,
                                          bottom: 0,
                                          child: _AudioTrackClipTile(
                                            key: ValueKey(audioClip.id),
                                            clip: audioClip,
                                            width: width,
                                            pixelsPerSecond: pps,
                                            isSelected: isSelected,
                                            onTap: () {
                                              HapticFeedback.selectionClick();
                                              widget.onSelectClip(audioClip.id);
                                            },
                                            onMovedMs: (newStartMs) {
                                              final snapped = _applySnapping(
                                                newStartMs,
                                                haptic: true,
                                              );
                                              widget.onMoveAudioClip(
                                                audioClip.id,
                                                snapped,
                                              );
                                            },
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ),
                                ],
                              const SizedBox(height: 12),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Center Fixed Playhead Line
                  IgnorePointer(
                    child: Center(
                      child: Column(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: const BoxDecoration(
                              color: WardTheme.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          Expanded(
                            child: Container(
                              width: 2,
                              color: WardTheme.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TimelineClipTile extends StatefulWidget {
  const _TimelineClipTile({
    super.key,
    required this.clip,
    required this.width,
    required this.pixelsPerSecond,
    required this.isSelected,
    required this.onTap,
    required this.onTrimEndCommitted,
    this.highlightDrop = false,
  });

  final ClipItem clip;
  final double width;
  final double pixelsPerSecond;
  final bool isSelected;
  final bool highlightDrop;
  final VoidCallback onTap;
  final void Function(int newTrimStartMs, int newTrimEndMs) onTrimEndCommitted;

  @override
  State<_TimelineClipTile> createState() => _TimelineClipTileState();
}

class _TimelineClipTileState extends State<_TimelineClipTile> {
  double _leftDragDeltaPx = 0;
  double _rightDragDeltaPx = 0;

  @override
  Widget build(BuildContext context) {
    final clip = widget.clip;
    final frames = clip.filmstripPaths;
    final tileCount = (widget.width / 46).ceil().clamp(1, 30);

    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        width: widget.width,
        height: 64,
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          color: WardTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: widget.highlightDrop
                ? WardTheme.warning
                : widget.isSelected
                    ? WardTheme.accent
                    : WardTheme.border,
            width: widget.isSelected || widget.highlightDrop ? 2.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (frames.isNotEmpty)
              Row(
                children: List.generate(tileCount, (i) {
                  final path = frames[(i * frames.length) ~/ tileCount];
                  return Expanded(
                    child: File(path).existsSync()
                        ? Image.file(
                            File(path),
                            fit: BoxFit.cover,
                            height: 64,
                            cacheWidth: 160,
                          )
                        : Container(color: WardTheme.surfaceElevated),
                  );
                }),
              )
            else
              const Center(
                child: Icon(
                  Icons.movie_outlined,
                  color: WardTheme.textSecondary,
                  size: 20,
                ),
              ),
            // Waveform & Fade overlay along bottom of clip
            if (clip.hasAudio && !clip.isMuted && !clip.isFreezeFrame)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 22,
                child: CustomPaint(
                  painter: _WaveformOverlayPainter(
                    clip: clip,
                    waveColor: Colors.cyanAccent.withValues(alpha: 0.72),
                  ),
                ),
              ),
            // Status badges (speed / ramp / slow-mo / reverse / freeze / mute)
            Positioned(
              top: 3,
              left: 6,
              child: Row(
                children: [
                  if (clip.hasSpeedRamp)
                    const _ClipMiniBadge('RAMP')
                  else if ((clip.speed - 1.0).abs() > 0.02)
                    _ClipMiniBadge('${clip.speed.toStringAsFixed(1)}x'),
                  if (clip.slowMotionMode != SlowMotionMode.none)
                    const _ClipMiniBadge('SLOW+'),
                  if (clip.isReversed) const _ClipMiniBadge('REV'),
                  if (clip.isFreezeFrame) const _ClipMiniBadge('FREEZE'),
                  if (clip.isMuted) const _ClipMiniBadge('MUTE'),
                ],
              ),
            ),
            Positioned(
              bottom: 3,
              left: 6,
              child: _ClipMiniBadge(
                formatPreciseTimecodeMs(clip.effectiveDurationMs),
              ),
            ),
            if (widget.isSelected) ...[
              // Left trim handle
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) => _leftDragDeltaPx = 0,
                  onHorizontalDragUpdate: (d) => _leftDragDeltaPx += d.delta.dx,
                  onHorizontalDragEnd: (_) {
                    final deltaMs =
                        ((_leftDragDeltaPx / widget.pixelsPerSecond) *
                                1000 *
                                clip.speed)
                            .round();
                    if (deltaMs.abs() >= 30) {
                      final nextStart = (clip.trimStartMs + deltaMs).clamp(
                        0,
                        clip.trimEndMs - TimelineOperations.minClipDurationMs,
                      );
                      widget.onTrimEndCommitted(nextStart, clip.trimEndMs);
                    }
                    _leftDragDeltaPx = 0;
                  },
                  child: Container(
                    width: 16,
                    color: WardTheme.accent,
                    child: const Icon(
                      Icons.drag_indicator_rounded,
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              // Right trim handle
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) => _rightDragDeltaPx = 0,
                  onHorizontalDragUpdate: (d) =>
                      _rightDragDeltaPx += d.delta.dx,
                  onHorizontalDragEnd: (_) {
                    final deltaMs =
                        ((_rightDragDeltaPx / widget.pixelsPerSecond) *
                                1000 *
                                clip.speed)
                            .round();
                    if (deltaMs.abs() >= 30) {
                      final nextEnd = clip.isFreezeFrame
                          ? (clip.trimEndMs + deltaMs).clamp(
                              TimelineOperations.minClipDurationMs,
                              30000,
                            )
                          : (clip.trimEndMs + deltaMs).clamp(
                              clip.trimStartMs +
                                  TimelineOperations.minClipDurationMs,
                              clip.sourceDurationMs,
                            );
                      widget.onTrimEndCommitted(clip.trimStartMs, nextEnd);
                    }
                    _rightDragDeltaPx = 0;
                  },
                  child: Container(
                    width: 16,
                    color: WardTheme.accent,
                    child: const Icon(
                      Icons.drag_indicator_rounded,
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AudioTrackClipTile extends StatefulWidget {
  const _AudioTrackClipTile({
    super.key,
    required this.clip,
    required this.width,
    required this.pixelsPerSecond,
    required this.isSelected,
    required this.onTap,
    required this.onMovedMs,
  });

  final ClipItem clip;
  final double width;
  final double pixelsPerSecond;
  final bool isSelected;
  final VoidCallback onTap;
  final ValueChanged<int> onMovedMs;

  @override
  State<_AudioTrackClipTile> createState() => _AudioTrackClipTileState();
}

class _AudioTrackClipTileState extends State<_AudioTrackClipTile> {
  double _dragDx = 0;

  Color _roleColor(AudioRole role) {
    return switch (role) {
      AudioRole.voiceover => const Color(0xFF10B981),
      AudioRole.sfx => const Color(0xFFF59E0B),
      AudioRole.music => const Color(0xFF3B82F6),
      AudioRole.original => const Color(0xFF06B6D4),
    };
  }

  @override
  Widget build(BuildContext context) {
    final baseColor = _roleColor(widget.clip.audioRole);

    return GestureDetector(
      onTap: widget.onTap,
      onHorizontalDragStart: (_) => _dragDx = 0,
      onHorizontalDragUpdate: (d) => _dragDx += d.delta.dx,
      onHorizontalDragEnd: (_) {
        final deltaMs = ((_dragDx / widget.pixelsPerSecond) * 1000).round();
        if (deltaMs.abs() >= 25) {
          widget.onMovedMs(
            (widget.clip.timelineStartMs + deltaMs).clamp(0, 36000000),
          );
        }
        _dragDx = 0;
      },
      child: Container(
        width: widget.width,
        decoration: BoxDecoration(
          color: baseColor.withValues(alpha: 0.24),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: widget.isSelected ? Colors.white : baseColor,
            width: widget.isSelected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: _WaveformOverlayPainter(
                clip: widget.clip,
                waveColor: baseColor.withValues(alpha: 0.85),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Align(
                alignment: Alignment.topLeft,
                child: Text(
                  widget.clip.label ?? 'صوت',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CaptionTrackTile extends StatefulWidget {
  const _CaptionTrackTile({
    super.key,
    required this.segment,
    required this.width,
    required this.pixelsPerSecond,
    required this.onMovedMs,
  });

  final CaptionSegment segment;
  final double width;
  final double pixelsPerSecond;
  final ValueChanged<int> onMovedMs;

  @override
  State<_CaptionTrackTile> createState() => _CaptionTrackTileState();
}

class _CaptionTrackTileState extends State<_CaptionTrackTile> {
  double _dragDx = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragStart: (_) => _dragDx = 0,
      onHorizontalDragUpdate: (d) => _dragDx += d.delta.dx,
      onHorizontalDragEnd: (_) {
        final deltaMs = ((_dragDx / widget.pixelsPerSecond) * 1000).round();
        if (deltaMs.abs() >= 25) {
          widget.onMovedMs(
            (widget.segment.startMs + deltaMs).clamp(0, 36000000),
          );
        }
        _dragDx = 0;
      },
      child: Container(
        width: widget.width,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: const Color(0xFF9333EA).withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: const Color(0xFFA855F7), width: 1),
        ),
        child: Text(
          widget.segment.fullText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: TextDirection.rtl,
          style: const TextStyle(
            fontSize: 10,
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _TransitionJunctionButton extends StatelessWidget {
  const _TransitionJunctionButton({
    required this.hasTransition,
    required this.onTap,
  });

  final bool hasTransition;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 24,
        height: 24,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: hasTransition ? WardTheme.accent : WardTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: hasTransition ? Colors.white : WardTheme.border,
            width: 1.2,
          ),
        ),
        child: Icon(
          hasTransition ? Icons.auto_awesome_rounded : Icons.compare_arrows_rounded,
          size: 14,
          color: hasTransition ? Colors.white : WardTheme.textSecondary,
        ),
      ),
    );
  }
}

class _ClipMiniBadge extends StatelessWidget {
  const _ClipMiniBadge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 4),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 8.5,
          color: Colors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _WaveformOverlayPainter extends CustomPainter {
  const _WaveformOverlayPainter({
    required this.clip,
    required this.waveColor,
  });

  final ClipItem clip;
  final Color waveColor;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = Colors.black.withValues(alpha: 0.35);
    canvas.drawRect(Offset.zero & size, bgPaint);

    final peaks = clip.waveformPeaks;
    final barPaint = Paint()
      ..color = waveColor
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    final barCount = (size.width / 3.5).floor().clamp(4, 160);
    final dur = clip.effectiveDurationMs;
    if (dur <= 0) return;

    for (var i = 0; i < barCount; i++) {
      final frac = i / barCount;
      final localMs = (frac * dur).round();
      final amp = peaks.isNotEmpty
          ? clip.waveformAmplitudeAtMs(localMs)
          : (0.25 + ((i * 37) % 10) * 0.06);
      final gainScale = (clip.effectiveVolumeAtMs(localMs) / 1.5).clamp(0.0, 1.0);
      final barH = (amp * gainScale * size.height).clamp(2.0, size.height);
      final x = frac * size.width + 1.5;
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x, size.height - barH),
        barPaint,
      );
    }

    // Fade envelopes
    final fadePaint = Paint()..color = Colors.black.withValues(alpha: 0.45);
    if (clip.fadeInMs > 0) {
      final fadeW = (clip.fadeInMs / dur) * size.width;
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(fadeW, 0)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(path, fadePaint);
    }
    if (clip.fadeOutMs > 0) {
      final fadeW = (clip.fadeOutMs / dur) * size.width;
      final path = Path()
        ..moveTo(size.width, 0)
        ..lineTo(size.width - fadeW, 0)
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, fadePaint);
    }

    // Volume automation points
    if (clip.volumePoints.isNotEmpty) {
      final ptPaint = Paint()..color = Colors.amberAccent;
      for (final pt in clip.volumePoints) {
        final x = (pt.timeMs / dur).clamp(0.0, 1.0) * size.width;
        final y = size.height * (1.0 - (pt.volume / 2.0).clamp(0.0, 1.0));
        canvas.drawCircle(Offset(x, y), 3.0, ptPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformOverlayPainter oldDelegate) {
    return oldDelegate.clip != clip || oldDelegate.waveColor != waveColor;
  }
}

class _TimeRulerPainter extends CustomPainter {
  const _TimeRulerPainter({
    required this.totalMs,
    required this.pixelsPerSecond,
  });

  final int totalMs;
  final double pixelsPerSecond;

  @override
  void paint(Canvas canvas, Size size) {
    final tickPaint = Paint()
      ..color = WardTheme.border
      ..strokeWidth = 1;

    final stepSeconds = pixelsPerSecond < 36
        ? 5
        : pixelsPerSecond < 70
            ? 2
            : 1;
    final totalSeconds = (totalMs / 1000.0).ceil() + stepSeconds;

    for (var sec = 0; sec <= totalSeconds; sec += stepSeconds) {
      final x = sec * pixelsPerSecond;
      if (x > size.width + 20) break;
      canvas.drawLine(
        Offset(x, size.height - 8),
        Offset(x, size.height),
        tickPaint,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: formatDurationMs(sec * 1000),
          style: const TextStyle(
            color: WardTheme.textSecondary,
            fontSize: 10,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x + 3, 2));
    }
  }

  @override
  bool shouldRepaint(covariant _TimeRulerPainter oldDelegate) {
    return oldDelegate.totalMs != totalMs ||
        oldDelegate.pixelsPerSecond != pixelsPerSecond;
  }
}
