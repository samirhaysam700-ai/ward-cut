import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../core/theme/ward_theme.dart';
import '../../../../core/utils/time_formatter.dart';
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

  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> {
  final ScrollController _scrollController = ScrollController();
  bool _isUserScrolling = false;
  double _baseZoom = 64.0;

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

  int _applySnapping(int rawMs) {
    const snapThresholdMs = 90;
    for (final clip in widget.project.primaryClips) {
      if ((rawMs - clip.timelineStartMs).abs() <= snapThresholdMs) {
        return clip.timelineStartMs;
      }
      if ((rawMs - clip.timelineEndMs).abs() <= snapThresholdMs) {
        return clip.timelineEndMs;
      }
    }
    return rawMs;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clips = widget.project.primaryClips;
    final totalMs = widget.project.totalDurationMs;
    final pps = widget.pixelsPerSecond;

    return LayoutBuilder(
      builder: (context, constraints) {
        final halfWidth = constraints.maxWidth / 2;
        final contentWidth = (totalMs / 1000.0) * pps;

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
                        final clamped = totalMs <= 0
                            ? 0
                            : rawMs.clamp(0, totalMs);
                        widget.onScrubToMs(clamped);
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Time Ruler
                            SizedBox(
                              height: 26,
                              width: contentWidth < 160 ? 160 : contentWidth,
                              child: CustomPaint(
                                painter: _TimeRulerPainter(
                                  totalMs: totalMs < 3000 ? 3000 : totalMs,
                                  pixelsPerSecond: pps,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            // Primary Video Track
                            SizedBox(
                              height: 68,
                              child: clips.isEmpty
                                  ? Container(
                                      width: 140,
                                      decoration: BoxDecoration(
                                        color: WardTheme.surfaceElevated,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: WardTheme.border,
                                        ),
                                      ),
                                    )
                                  : Row(
                                      children: clips.map((clip) {
                                        final width =
                                            ((clip.effectiveDurationMs / 1000.0) *
                                                    pps)
                                                .clamp(28.0, 20000.0);
                                        final isSelected =
                                            clip.id == widget.selectedClipId;
                                        return _TimelineClipTile(
                                          key: ValueKey(clip.id),
                                          clip: clip,
                                          width: width,
                                          pixelsPerSecond: pps,
                                          isSelected: isSelected,
                                          onTap: () =>
                                              widget.onSelectClip(clip.id),
                                          onTrimEndCommitted: (newStart, newEnd) {
                                            widget.onTrimClip(
                                              clip.id,
                                              newStart,
                                              newEnd,
                                            );
                                          },
                                        );
                                      }).toList(),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Center Playhead Line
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
  });

  final ClipItem clip;
  final double width;
  final double pixelsPerSecond;
  final bool isSelected;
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
    final frames = widget.clip.filmstripPaths;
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
            color: widget.isSelected ? WardTheme.accent : WardTheme.border,
            width: widget.isSelected ? 2.5 : 1,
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
            Positioned(
              bottom: 3,
              left: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  formatPreciseTimecodeMs(widget.clip.effectiveDurationMs),
                  style: const TextStyle(
                    fontSize: 9,
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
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
                        ((_leftDragDeltaPx / widget.pixelsPerSecond) * 1000)
                            .round();
                    if (deltaMs.abs() >= 30) {
                      final nextStart = (widget.clip.trimStartMs + deltaMs)
                          .clamp(
                            0,
                            widget.clip.trimEndMs -
                                TimelineOperations.minClipDurationMs,
                          );
                      widget.onTrimEndCommitted(nextStart, widget.clip.trimEndMs);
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
                        ((_rightDragDeltaPx / widget.pixelsPerSecond) * 1000)
                            .round();
                    if (deltaMs.abs() >= 30) {
                      final nextEnd = (widget.clip.trimEndMs + deltaMs).clamp(
                        widget.clip.trimStartMs +
                            TimelineOperations.minClipDurationMs,
                        widget.clip.sourceDurationMs,
                      );
                      widget.onTrimEndCommitted(
                        widget.clip.trimStartMs,
                        nextEnd,
                      );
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
      canvas.drawLine(Offset(x, size.height - 8), Offset(x, size.height), tickPaint);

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
