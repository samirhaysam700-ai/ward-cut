import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/ward_theme.dart';
import '../../../../core/utils/time_formatter.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/models/ward_project.dart';

class SpeedRampSheetResult {
  const SpeedRampSheetResult({
    required this.curve,
    required this.slowMotionMode,
  });

  final SpeedRampCurve? curve;
  final SlowMotionMode slowMotionMode;
}

class SpeedRampEditorSheet extends StatefulWidget {
  const SpeedRampEditorSheet({
    super.key,
    required this.clip,
  });

  final ClipItem clip;

  static Future<SpeedRampSheetResult?> show(
    BuildContext context, {
    required ClipItem clip,
  }) {
    return showModalBottomSheet<SpeedRampSheetResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SpeedRampEditorSheet(clip: clip),
    );
  }

  @override
  State<SpeedRampEditorSheet> createState() => _SpeedRampEditorSheetState();
}

class _SpeedRampEditorSheetState extends State<SpeedRampEditorSheet> {
  late SpeedRampCurve _curve;
  late SlowMotionMode _slowMotionMode;
  int? _activePointIndex;

  @override
  void initState() {
    super.initState();
    _curve = widget.clip.speedRamp ??
        SpeedRampCurve.forPreset(SpeedRampPreset.montage);
    _slowMotionMode = widget.clip.slowMotionMode;
  }

  // Log mapping so slow-motion (0.1x..1x) and fast-motion (1x..10x) share space evenly.
  static double _speedToNormY(double speed) {
    final s = speed.clamp(0.1, 10.0);
    // log10(0.1) = -1, log10(1) = 0, log10(10) = 1 -> map [-1..1] to [1..0]
    final logVal = math.log(s) / math.ln10;
    return (1.0 - (logVal + 1.0) / 2.0).clamp(0.0, 1.0);
  }

  static double _normYToSpeed(double normY) {
    final y = normY.clamp(0.0, 1.0);
    final logVal = (1.0 - y) * 2.0 - 1.0;
    return math.pow(10.0, logVal).toDouble().clamp(0.1, 10.0);
  }

  void _selectPreset(SpeedRampPreset preset) {
    HapticFeedback.selectionClick();
    setState(() {
      _curve = SpeedRampCurve.forPreset(preset);
      _activePointIndex = null;
    });
  }

  void _addMidPoint() {
    final sorted = [..._curve.points]
      ..sort((a, b) => a.position.compareTo(b.position));
    // Insert in the widest gap
    var bestIdx = 0;
    var bestGap = -1.0;
    for (var i = 0; i < sorted.length - 1; i++) {
      final gap = sorted[i + 1].position - sorted[i].position;
      if (gap > bestGap) {
        bestGap = gap;
        bestIdx = i;
      }
    }
    if (bestGap < 0.08) return;
    final pos = (sorted[bestIdx].position + sorted[bestIdx + 1].position) * 0.5;
    final spd = _curve.evaluateSpeedAt(pos);
    sorted.insert(bestIdx + 1, SpeedRampPoint(position: pos, speed: spd));
    HapticFeedback.selectionClick();
    setState(() {
      _curve = SpeedRampCurve(preset: SpeedRampPreset.custom, points: sorted);
      _activePointIndex = bestIdx + 1;
    });
  }

  void _handleDragStart(Offset localPos, Size size) {
    final sorted = [..._curve.points]
      ..sort((a, b) => a.position.compareTo(b.position));
    var closest = -1;
    var bestDist = 34.0;
    for (var i = 0; i < sorted.length; i++) {
      final px = sorted[i].position * size.width;
      final py = _speedToNormY(sorted[i].speed) * size.height;
      final d = (Offset(px, py) - localPos).distance;
      if (d < bestDist) {
        bestDist = d;
        closest = i;
      }
    }
    setState(() => _activePointIndex = closest >= 0 ? closest : null);
  }

  void _handleDragUpdate(Offset localPos, Size size) {
    final idx = _activePointIndex;
    if (idx == null) return;
    final sorted = [..._curve.points]
      ..sort((a, b) => a.position.compareTo(b.position));
    if (idx < 0 || idx >= sorted.length) return;

    final isFirst = idx == 0;
    final isLast = idx == sorted.length - 1;
    final minX = isFirst ? 0.0 : (sorted[idx - 1].position + 0.05);
    final maxX = isLast ? 1.0 : (sorted[idx + 1].position - 0.05);

    final nextPos = isFirst
        ? 0.0
        : isLast
            ? 1.0
            : (localPos.dx / size.width).clamp(minX, maxX);
    final nextSpeed = _normYToSpeed(localPos.dy / size.height);

    sorted[idx] = SpeedRampPoint(position: nextPos, speed: nextSpeed);
    setState(() {
      _curve = SpeedRampCurve(preset: SpeedRampPreset.custom, points: sorted);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final resultingMs =
        _curve.computeOutputDurationMs(widget.clip.trimmedSourceMs);

    final presets = <(SpeedRampPreset, String)>[
      (SpeedRampPreset.montage, 'Montage'),
      (SpeedRampPreset.bullet, 'Bullet'),
      (SpeedRampPreset.hero, 'Hero'),
      (SpeedRampPreset.flashIn, 'Flash In'),
      (SpeedRampPreset.flashOut, 'Flash Out'),
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: WardTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  l10n.speedRampTitle,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: WardTheme.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${l10n.resultingDurationLabel}: ${formatPreciseTimecodeMs(resultingMs)}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: WardTheme.accent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Preset chips
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: presets.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final (preset, label) = presets[i];
                  final selected = _curve.preset == preset;
                  return ChoiceChip(
                    label: Text(label),
                    selected: selected,
                    selectedColor: WardTheme.accent,
                    backgroundColor: WardTheme.surfaceElevated,
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : WardTheme.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) => _selectPreset(preset),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            // Interactive Curve Editor Canvas
            Directionality(
              textDirection: TextDirection.ltr,
              child: Container(
                height: 175,
                decoration: BoxDecoration(
                  color: WardTheme.background,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: WardTheme.border),
                ),
                padding: const EdgeInsets.all(12),
                child: LayoutBuilder(
                  builder: (ctx, constraints) {
                    final size = Size(
                      constraints.maxWidth,
                      constraints.maxHeight,
                    );
                    return GestureDetector(
                      onPanStart: (d) =>
                          _handleDragStart(d.localPosition, size),
                      onPanUpdate: (d) =>
                          _handleDragUpdate(d.localPosition, size),
                      onPanEnd: (_) => setState(() => _activePointIndex = null),
                      child: CustomPaint(
                        size: size,
                        painter: _SpeedCurvePainter(
                          curve: _curve,
                          activeIndex: _activePointIndex,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _addMidPoint,
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 17),
                  label: Text(l10n.addRampPointLabel),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () {
                    Navigator.of(context).pop(
                      SpeedRampSheetResult(
                        curve: null,
                        slowMotionMode: _slowMotionMode,
                      ),
                    );
                  },
                  child: Text(
                    l10n.resetSpeedLabel,
                    style: const TextStyle(color: WardTheme.textSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Smooth Slow Motion Quality selector
            Text(
              l10n.smoothSlowMoTitle,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: WardTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text(l10n.slowMoOff),
                  selected: _slowMotionMode == SlowMotionMode.none,
                  selectedColor: WardTheme.accent,
                  backgroundColor: WardTheme.surfaceElevated,
                  onSelected: (_) =>
                      setState(() => _slowMotionMode = SlowMotionMode.none),
                ),
                ChoiceChip(
                  label: Text(l10n.slowMoFastBlend),
                  selected: _slowMotionMode == SlowMotionMode.frameBlend,
                  selectedColor: WardTheme.accent,
                  backgroundColor: WardTheme.surfaceElevated,
                  onSelected: (_) => setState(
                    () => _slowMotionMode = SlowMotionMode.frameBlend,
                  ),
                ),
                ChoiceChip(
                  label: Text(l10n.slowMoHighOptical),
                  selected: _slowMotionMode == SlowMotionMode.opticalFlow,
                  selectedColor: WardTheme.accent,
                  backgroundColor: WardTheme.surfaceElevated,
                  onSelected: (_) => setState(
                    () => _slowMotionMode = SlowMotionMode.opticalFlow,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(
                SpeedRampSheetResult(
                  curve: _curve,
                  slowMotionMode: _slowMotionMode,
                ),
              ),
              child: Text(l10n.applyLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpeedCurvePainter extends CustomPainter {
  const _SpeedCurvePainter({
    required this.curve,
    required this.activeIndex,
  });

  final SpeedRampCurve curve;
  final int? activeIndex;

  static double _speedToY(double speed, double height) {
    final s = speed.clamp(0.1, 10.0);
    final logVal = math.log(s) / math.ln10;
    return (1.0 - (logVal + 1.0) / 2.0).clamp(0.0, 1.0) * height;
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Grid lines: 10x, 1x, 0.1x
    final gridPaint = Paint()
      ..color = WardTheme.border.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    final refY = _speedToY(1.0, size.height);
    canvas.drawLine(Offset(0, refY), Offset(size.width, refY), gridPaint);
    canvas.drawLine(const Offset(0, 0), Offset(size.width, 0), gridPaint);
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      gridPaint,
    );

    _drawLabel(canvas, '10x', const Offset(2, 2));
    _drawLabel(canvas, '1x', Offset(2, refY - 12));
    _drawLabel(canvas, '0.1x', Offset(2, size.height - 13));

    // Smooth curve path
    final curvePath = Path();
    final fillPath = Path();
    const samples = 64;
    for (var i = 0; i <= samples; i++) {
      final u = i / samples;
      final x = u * size.width;
      final y = _speedToY(curve.evaluateSpeedAt(u), size.height);
      if (i == 0) {
        curvePath.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        curvePath.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath
      ..lineTo(size.width, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          WardTheme.accent.withValues(alpha: 0.32),
          WardTheme.accent.withValues(alpha: 0.02),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = WardTheme.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(curvePath, strokePaint);

    // Control points
    final sorted = [...curve.points]
      ..sort((a, b) => a.position.compareTo(b.position));
    for (var i = 0; i < sorted.length; i++) {
      final pt = sorted[i];
      final center = Offset(
        pt.position * size.width,
        _speedToY(pt.speed, size.height),
      );
      final isActive = i == activeIndex;
      canvas.drawCircle(
        center,
        isActive ? 9 : 7,
        Paint()..color = isActive ? Colors.white : WardTheme.accent,
      );
      canvas.drawCircle(
        center,
        isActive ? 5 : 3.5,
        Paint()..color = WardTheme.background,
      );
      _drawLabel(
        canvas,
        '${pt.speed.toStringAsFixed(1)}x',
        Offset(
          (center.dx - 12).clamp(0.0, size.width - 28),
          (center.dy - 22).clamp(0.0, size.height - 14),
        ),
      );
    }
  }

  void _drawLabel(Canvas canvas, String text, Offset offset) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: WardTheme.textSecondary,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _SpeedCurvePainter oldDelegate) {
    return oldDelegate.curve != curve || oldDelegate.activeIndex != activeIndex;
  }
}
