import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/ward_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/models/ward_project.dart';
import '../../domain/timeline_operations.dart';

class TransitionSheetResult {
  const TransitionSheetResult({
    required this.spec,
    required this.applyToAll,
  });

  final TransitionSpec spec;
  final bool applyToAll;
}

class TransitionPickerSheet extends StatefulWidget {
  const TransitionPickerSheet({
    super.key,
    required this.leftClip,
    required this.rightClip,
  });

  final ClipItem leftClip;
  final ClipItem rightClip;

  static Future<TransitionSheetResult?> show(
    BuildContext context, {
    required ClipItem leftClip,
    required ClipItem rightClip,
  }) {
    return showModalBottomSheet<TransitionSheetResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => TransitionPickerSheet(
        leftClip: leftClip,
        rightClip: rightClip,
      ),
    );
  }

  @override
  State<TransitionPickerSheet> createState() => _TransitionPickerSheetState();
}

class _TransitionPickerSheetState extends State<TransitionPickerSheet>
    with SingleTickerProviderStateMixin {
  late TransitionSpec _spec;
  late int _maxDurationMs;
  late AnimationController _previewAnim;

  @override
  void initState() {
    super.initState();
    _maxDurationMs = TimelineOperations.maxAllowedTransitionMs(
      widget.leftClip,
      widget.rightClip,
    ).clamp(100, 3000);
    final initial = widget.leftClip.transitionOut ??
        const TransitionSpec(type: TransitionType.fade, durationMs: 500);
    _spec = initial.copyWith(
      durationMs: initial.durationMs.clamp(100, _maxDurationMs),
    );
    _previewAnim = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _spec.durationMs.clamp(250, 3000)),
    )..repeat();
  }

  void _updateSpec(TransitionSpec next) {
    final clamped = next.copyWith(
      durationMs: next.durationMs.clamp(100, _maxDurationMs),
    );
    setState(() => _spec = clamped);
    _previewAnim
      ..duration = Duration(milliseconds: clamped.durationMs.clamp(250, 3000))
      ..reset()
      ..repeat();
  }

  @override
  void dispose() {
    _previewAnim.dispose();
    super.dispose();
  }

  bool get _supportsDirection {
    return _spec.type == TransitionType.push ||
        _spec.type == TransitionType.wipe ||
        _spec.type == TransitionType.whipPan;
  }

  static String transitionLabelAr(TransitionType type) {
    return switch (type) {
      TransitionType.none => 'بدون',
      TransitionType.fade => 'تلاشي',
      TransitionType.dissolve => 'ذوبان',
      TransitionType.slideLeft => 'انزلاق يسار',
      TransitionType.slideRight => 'انزلاق يمين',
      TransitionType.slideUp => 'انزلاق أعلى',
      TransitionType.slideDown => 'انزلاق أسفل',
      TransitionType.push => 'دفع',
      TransitionType.zoomIn => 'تكبير',
      TransitionType.zoomOut => 'تصغير',
      TransitionType.spin => 'دوران',
      TransitionType.blur => 'تمويه',
      TransitionType.glitch => 'جليتش',
      TransitionType.wipe => 'مسح',
      TransitionType.flash => 'وميض',
      TransitionType.shake => 'اهتزاز',
      TransitionType.cube => 'مكعب',
      TransitionType.pageCurl => 'تقليب صفحة',
      TransitionType.mirror => 'مرآة',
      TransitionType.luma => 'ضوئي',
      TransitionType.whipPan => 'سحب سريع',
    };
  }

  static IconData transitionIcon(TransitionType type) {
    return switch (type) {
      TransitionType.none => Icons.block_rounded,
      TransitionType.fade => Icons.gradient_rounded,
      TransitionType.dissolve => Icons.blur_on_rounded,
      TransitionType.slideLeft => Icons.arrow_back_rounded,
      TransitionType.slideRight => Icons.arrow_forward_rounded,
      TransitionType.slideUp => Icons.arrow_upward_rounded,
      TransitionType.slideDown => Icons.arrow_downward_rounded,
      TransitionType.push => Icons.swipe_rounded,
      TransitionType.zoomIn => Icons.zoom_in_rounded,
      TransitionType.zoomOut => Icons.zoom_out_rounded,
      TransitionType.spin => Icons.rotate_right_rounded,
      TransitionType.blur => Icons.deblur_rounded,
      TransitionType.glitch => Icons.broken_image_rounded,
      TransitionType.wipe => Icons.cleaning_services_rounded,
      TransitionType.flash => Icons.flash_on_rounded,
      TransitionType.shake => Icons.vibration_rounded,
      TransitionType.cube => Icons.view_in_ar_rounded,
      TransitionType.pageCurl => Icons.auto_stories_rounded,
      TransitionType.mirror => Icons.flip_rounded,
      TransitionType.luma => Icons.wb_twilight_rounded,
      TransitionType.whipPan => Icons.fast_forward_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final leftThumb = widget.leftClip.thumbnailPath;
    final rightThumb = widget.rightClip.thumbnailPath;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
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
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    l10n.transitionsTitle,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  Text(
                    '${(_spec.durationMs / 1000.0).toStringAsFixed(1)} ${l10n.secondsShort}',
                    style: const TextStyle(
                      color: WardTheme.accent,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Live Animated Transition Preview
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    width: 210,
                    height: 118,
                    color: Colors.black,
                    child: AnimatedBuilder(
                      animation: _previewAnim,
                      builder: (ctx, _) {
                        return TransitionVisualComposer(
                          spec: _spec,
                          progress: _spec.applyEasing(_previewAnim.value),
                          outgoing: _ThumbBox(
                            path: leftThumb,
                            fallbackColor: const Color(0xFF2B2D42),
                            label: 'A',
                          ),
                          incoming: _ThumbBox(
                            path: rightThumb,
                            fallbackColor: const Color(0xFF5C1B35),
                            label: 'B',
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // 20 Transitions Grid
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.08,
                  ),
                  itemCount: TransitionType.values.length,
                  itemBuilder: (ctx, i) {
                    final type = TransitionType.values[i];
                    final selected = _spec.type == type;
                    return Material(
                      color: selected
                          ? WardTheme.accentSoft
                          : WardTheme.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _updateSpec(_spec.copyWith(type: type));
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected
                                  ? WardTheme.accent
                                  : WardTheme.border,
                              width: selected ? 2 : 1,
                            ),
                          ),
                          padding: const EdgeInsets.all(6),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                transitionIcon(type),
                                size: 20,
                                color: selected
                                    ? WardTheme.accent
                                    : WardTheme.textPrimary,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                transitionLabelAr(type),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: selected
                                      ? WardTheme.accent
                                      : WardTheme.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              // Duration Slider (capped automatically to half of shorter clip)
              Row(
                children: [
                  Text(
                    l10n.transitionDurationLabel,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: WardTheme.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${l10n.maxLabel}: ${(_maxDurationMs / 1000.0).toStringAsFixed(1)}${l10n.secondsShort}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: WardTheme.textSecondary,
                    ),
                  ),
                ],
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Slider(
                  value: _spec.durationMs.toDouble().clamp(
                        100.0,
                        _maxDurationMs.toDouble(),
                      ),
                  min: 100.0,
                  max: _maxDurationMs > 100 ? _maxDurationMs.toDouble() : 101.0,
                  activeColor: WardTheme.accent,
                  inactiveColor: WardTheme.border,
                  onChanged: _spec.type == TransitionType.none
                      ? null
                      : (v) => _updateSpec(_spec.copyWith(durationMs: v.round())),
                ),
              ),
              // Direction & Easing controls
              if (_spec.type != TransitionType.none) ...[
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      if (_supportsDirection)
                        for (final dir in TransitionDirection.values)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              label: Text(_dirLabel(dir)),
                              selected: _spec.direction == dir,
                              selectedColor: WardTheme.accent,
                              backgroundColor: WardTheme.surfaceElevated,
                              labelStyle: const TextStyle(fontSize: 11),
                              onSelected: (_) =>
                                  _updateSpec(_spec.copyWith(direction: dir)),
                            ),
                          ),
                      for (final ease in TransitionEasing.values)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(_easeLabel(ease)),
                            selected: _spec.easing == ease,
                            selectedColor: WardTheme.accentSoft,
                            backgroundColor: WardTheme.surfaceElevated,
                            labelStyle: const TextStyle(fontSize: 11),
                            onSelected: (_) =>
                                _updateSpec(_spec.copyWith(easing: ease)),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(
                        TransitionSheetResult(spec: _spec, applyToAll: true),
                      ),
                      child: Text(l10n.applyToAllLabel),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).pop(
                        TransitionSheetResult(spec: _spec, applyToAll: false),
                      ),
                      child: Text(l10n.applyLabel),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _dirLabel(TransitionDirection dir) {
    return switch (dir) {
      TransitionDirection.left => 'يسار',
      TransitionDirection.right => 'يمين',
      TransitionDirection.up => 'أعلى',
      TransitionDirection.down => 'أسفل',
    };
  }

  String _easeLabel(TransitionEasing ease) {
    return switch (ease) {
      TransitionEasing.linear => 'خطي',
      TransitionEasing.easeIn => 'دخول ناعم',
      TransitionEasing.easeOut => 'خروج ناعم',
      TransitionEasing.easeInOut => 'سلس',
    };
  }
}

class _ThumbBox extends StatelessWidget {
  const _ThumbBox({
    required this.path,
    required this.fallbackColor,
    required this.label,
  });

  final String? path;
  final Color fallbackColor;
  final String label;

  @override
  Widget build(BuildContext context) {
    if (path != null && File(path!).existsSync()) {
      return Image.file(
        File(path!),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
      );
    }
    return Container(
      color: fallbackColor,
      alignment: Alignment.center,
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w800,
          color: Colors.white54,
        ),
      ),
    );
  }
}

/// Shared visual transition renderer used in BOTH the live Transition Picker
/// and the live Video Preview Panel so preview matches export behavior.
class TransitionVisualComposer extends StatelessWidget {
  const TransitionVisualComposer({
    super.key,
    required this.spec,
    required this.progress,
    required this.outgoing,
    required this.incoming,
  });

  final TransitionSpec spec;
  final double progress;
  final Widget outgoing;
  final Widget incoming;

  @override
  Widget build(BuildContext context) {
    final t = progress.clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;

        switch (spec.type) {
          case TransitionType.none:
            return t < 0.5 ? outgoing : incoming;

          case TransitionType.fade:
          case TransitionType.dissolve:
            return Stack(
              fit: StackFit.expand,
              children: [
                outgoing,
                Opacity(opacity: t, child: incoming),
              ],
            );

          case TransitionType.slideLeft:
            return Stack(
              fit: StackFit.expand,
              children: [
                outgoing,
                Transform.translate(
                  offset: Offset(w * (1.0 - t), 0),
                  child: incoming,
                ),
              ],
            );

          case TransitionType.slideRight:
            return Stack(
              fit: StackFit.expand,
              children: [
                outgoing,
                Transform.translate(
                  offset: Offset(-w * (1.0 - t), 0),
                  child: incoming,
                ),
              ],
            );

          case TransitionType.slideUp:
            return Stack(
              fit: StackFit.expand,
              children: [
                outgoing,
                Transform.translate(
                  offset: Offset(0, h * (1.0 - t)),
                  child: incoming,
                ),
              ],
            );

          case TransitionType.slideDown:
            return Stack(
              fit: StackFit.expand,
              children: [
                outgoing,
                Transform.translate(
                  offset: Offset(0, -h * (1.0 - t)),
                  child: incoming,
                ),
              ],
            );

          case TransitionType.push:
          case TransitionType.whipPan:
            final (dx, dy) = switch (spec.direction) {
              TransitionDirection.left => (-w, 0.0),
              TransitionDirection.right => (w, 0.0),
              TransitionDirection.up => (0.0, -h),
              TransitionDirection.down => (0.0, h),
            };
            final blurAmt = spec.type == TransitionType.whipPan
                ? math.sin(t * math.pi) * 8.0
                : 0.0;
            final content = Stack(
              fit: StackFit.expand,
              children: [
                Transform.translate(
                  offset: Offset(dx * t, dy * t),
                  child: outgoing,
                ),
                Transform.translate(
                  offset: Offset(-dx * (1.0 - t), -dy * (1.0 - t)),
                  child: incoming,
                ),
              ],
            );
            return blurAmt > 0.2
                ? ImageFiltered(
                    imageFilter:
                        ui.ImageFilter.blur(sigmaX: blurAmt, sigmaY: 0.5),
                    child: content,
                  )
                : content;

          case TransitionType.zoomIn:
            return Stack(
              fit: StackFit.expand,
              children: [
                Transform.scale(scale: 1.0 + 0.6 * t, child: outgoing),
                Opacity(
                  opacity: t,
                  child: Transform.scale(scale: 0.6 + 0.4 * t, child: incoming),
                ),
              ],
            );

          case TransitionType.zoomOut:
            return Stack(
              fit: StackFit.expand,
              children: [
                Transform.scale(scale: 1.0 - 0.35 * t, child: outgoing),
                Opacity(
                  opacity: t,
                  child: Transform.scale(scale: 1.4 - 0.4 * t, child: incoming),
                ),
              ],
            );

          case TransitionType.spin:
            final angle = math.sin(t * math.pi) * 0.9;
            return Stack(
              fit: StackFit.expand,
              children: [
                Transform.rotate(angle: angle, child: outgoing),
                Opacity(
                  opacity: t,
                  child: Transform.rotate(angle: -angle, child: incoming),
                ),
              ],
            );

          case TransitionType.blur:
            final sigma = math.sin(t * math.pi) * 12.0;
            return ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  outgoing,
                  Opacity(opacity: t, child: incoming),
                ],
              ),
            );

          case TransitionType.glitch:
            final jitter = math.sin(t * math.pi * 12) * 10 * math.sin(t * math.pi);
            return Stack(
              fit: StackFit.expand,
              children: [
                Transform.translate(
                  offset: Offset(jitter, 0),
                  child: t < 0.5 ? outgoing : incoming,
                ),
                Opacity(
                  opacity: math.sin(t * math.pi) * 0.35,
                  child: Transform.translate(
                    offset: Offset(-jitter * 1.4, 2),
                    child: ColorFiltered(
                      colorFilter: const ColorFilter.mode(
                        Colors.cyanAccent,
                        BlendMode.modulate,
                      ),
                      child: incoming,
                    ),
                  ),
                ),
              ],
            );

          case TransitionType.wipe:
            return Stack(
              fit: StackFit.expand,
              children: [
                outgoing,
                ClipRect(
                  clipper: _WipeClipper(progress: t, direction: spec.direction),
                  child: incoming,
                ),
              ],
            );

          case TransitionType.flash:
            final flashAlpha = math.sin(t * math.pi).clamp(0.0, 1.0);
            return Stack(
              fit: StackFit.expand,
              children: [
                t < 0.5 ? outgoing : incoming,
                Container(color: Colors.white.withValues(alpha: flashAlpha)),
              ],
            );

          case TransitionType.luma:
            final dip = math.sin(t * math.pi).clamp(0.0, 1.0);
            return Stack(
              fit: StackFit.expand,
              children: [
                t < 0.5 ? outgoing : incoming,
                Container(color: Colors.black.withValues(alpha: dip)),
              ],
            );

          case TransitionType.shake:
            final amp = math.sin(t * math.pi) * 14.0;
            final ox = math.sin(t * math.pi * 10) * amp;
            final oy = math.cos(t * math.pi * 8) * amp * 0.6;
            return Transform.translate(
              offset: Offset(ox, oy),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  outgoing,
                  Opacity(opacity: t, child: incoming),
                ],
              ),
            );

          case TransitionType.cube:
            final matOut = Matrix4.identity()
              ..setEntry(3, 2, 0.002)
              ..rotateY(-t * math.pi / 2);
            final matIn = Matrix4.identity()
              ..setEntry(3, 2, 0.002)
              ..rotateY((1.0 - t) * math.pi / 2);
            return Stack(
              fit: StackFit.expand,
              children: [
                if (t < 0.55)
                  Transform(
                    alignment: Alignment.centerRight,
                    transform: matOut,
                    child: outgoing,
                  ),
                if (t > 0.45)
                  Transform(
                    alignment: Alignment.centerLeft,
                    transform: matIn,
                    child: incoming,
                  ),
              ],
            );

          case TransitionType.pageCurl:
            final mat = Matrix4.identity()
              ..setEntry(3, 2, 0.0015)
              ..rotateY(-t * math.pi * 0.85);
            return Stack(
              fit: StackFit.expand,
              children: [
                incoming,
                if (t < 0.92)
                  Transform(
                    alignment: Alignment.centerLeft,
                    transform: mat,
                    child: Opacity(opacity: (1.0 - t).clamp(0.0, 1.0), child: outgoing),
                  ),
              ],
            );

          case TransitionType.mirror:
            final flipX = math.cos(t * math.pi);
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.diagonal3Values(
                flipX.abs().clamp(0.05, 1.0),
                1.0,
                1.0,
              ),
              child: t < 0.5 ? outgoing : incoming,
            );
        }
      },
    );
  }
}

class _WipeClipper extends CustomClipper<Rect> {
  const _WipeClipper({required this.progress, required this.direction});

  final double progress;
  final TransitionDirection direction;

  @override
  Rect getClip(Size size) {
    return switch (direction) {
      TransitionDirection.left =>
        Rect.fromLTRB(size.width * (1 - progress), 0, size.width, size.height),
      TransitionDirection.right =>
        Rect.fromLTRB(0, 0, size.width * progress, size.height),
      TransitionDirection.up =>
        Rect.fromLTRB(0, size.height * (1 - progress), size.width, size.height),
      TransitionDirection.down =>
        Rect.fromLTRB(0, 0, size.width, size.height * progress),
    };
  }

  @override
  bool shouldReclip(covariant _WipeClipper oldClipper) {
    return oldClipper.progress != progress || oldClipper.direction != direction;
  }
}
