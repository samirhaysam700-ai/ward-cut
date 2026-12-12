import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../../core/storage/project_file_store.dart';
import '../../editor/domain/models/ward_project.dart';
import '../../fonts/domain/arabic_font_item.dart';
import '../../fonts/domain/font_repository.dart';
import '../domain/ffmpeg_filter_graph_builder.dart';
import 'caption_frame_rasterizer.dart';
import 'text_overlay_rasterizer.dart';

@pragma('vm:entry-point')
void wardCutExportTaskCallback() {
  FlutterForegroundTask.setTaskHandler(_WardExportTaskHandler());
}

class _WardExportTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

enum ExportPhase {
  idle,
  running,
  completed,
  cancelled,
  failed,
}

class ExportProgressState {
  const ExportProgressState({
    this.phase = ExportPhase.idle,
    this.progress = 0.0,
    this.outputPath,
    this.errorMessage,
  });

  final ExportPhase phase;
  final double progress;
  final String? outputPath;
  final String? errorMessage;

  int get percent => (progress * 100).round().clamp(0, 100);

  ExportProgressState copyWith({
    ExportPhase? phase,
    double? progress,
    String? outputPath,
    String? errorMessage,
  }) {
    return ExportProgressState(
      phase: phase ?? this.phase,
      progress: progress ?? this.progress,
      outputPath: outputPath ?? this.outputPath,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class ExportService {
  ExportService({
    required ProjectFileStore fileStore,
    required FfmpegFilterGraphBuilder builder,
    required FontRepository fontRepository,
    TextOverlayRasterizer rasterizer = const TextOverlayRasterizer(),
    CaptionFrameRasterizer captionRasterizer = const CaptionFrameRasterizer(),
  })  : _fileStore = fileStore,
        _builder = builder,
        _fontRepository = fontRepository,
        _rasterizer = rasterizer,
        _captionRasterizer = captionRasterizer;

  final ProjectFileStore _fileStore;
  final FfmpegFilterGraphBuilder _builder;
  final FontRepository _fontRepository;
  final TextOverlayRasterizer _rasterizer;
  final CaptionFrameRasterizer _captionRasterizer;

  int? _activeSessionId;
  bool _cancelRequested = false;

  static void initForegroundTask() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'ward_cut_export_channel',
        channelName: 'تصدير الفيديو — Ward Cut',
        channelDescription: 'إشعار تقدم تصدير الفيديو في الخلفية',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: true,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: false,
      ),
    );
  }

  Future<ExportProgressState> exportProject({
    required WardProject project,
    required ExportSettings settings,
    required String notificationTitle,
    required String Function(int percent) notificationProgressText,
    required void Function(ExportProgressState state) onProgress,
  }) async {
    _cancelRequested = false;
    final outDir = await _fileStore.exportDir(project.id);
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final outputPath = p.join(outDir.path, 'ward_cut_$timestamp.mp4');

    // FontPreloadGuard: ensure every Arabic/custom font used by text overlays
    // AND captions is downloaded and loaded into FontLoader BEFORE rasterizing.
    final overlayLayers = <RenderedOverlayLayer>[];
    if (project.textOverlays.isNotEmpty || project.captions.isNotEmpty) {
      try {
        await _fontRepository.ensureProjectFontsReady(
          project.usedFonts,
          projectId: project.id,
        );
      } on FontUnavailableOfflineException catch (e) {
        final failedState = ExportProgressState(
          phase: ExportPhase.failed,
          progress: 0.0,
          errorMessage:
              'تعذّر تحميل الخطوط المطلوبة للتصدير بدون إنترنت: ${e.missingFamilies.join('، ')}',
        );
        onProgress(failedState);
        return failedState;
      }

      final (targetW, targetH) = FfmpegFilterGraphBuilder.resolveTargetDimensions(
        project: project,
        resolution: settings.resolution,
      );
      final proxyDir = await _fileStore.proxyDir(project.id);
      for (final overlay in project.textOverlays) {
        if (overlay.text.trim().isEmpty) continue;
        final pngPath = await _rasterizer.renderOverlayToPng(
          overlay: overlay,
          targetWidth: targetW,
          targetHeight: targetH,
          outputDirPath: proxyDir.path,
        );
        if (pngPath != null) {
          overlayLayers.add(
            RenderedOverlayLayer(
              imagePath: pngPath,
              startMs: overlay.startMs,
              endMs: overlay.endMs,
            ),
          );
        }
      }

      if (project.captions.isNotEmpty) {
        final captionLayers = await _captionRasterizer.rasterizeAllCaptions(
          segments: project.captions,
          settings: project.captionSettings,
          targetWidth: targetW,
          targetHeight: targetH,
          outputDirPath: proxyDir.path,
        );
        overlayLayers.addAll(captionLayers);
      }
    }

    final buildResult = _builder.buildExportCommand(
      project: project,
      settings: settings,
      outputPath: outputPath,
      overlayLayers: overlayLayers,
    );

    final completer = Completer<ExportProgressState>();
    var lastNotifiedPercent = -1;

    await _startForegroundExportNotification(
      title: notificationTitle,
      text: notificationProgressText(0),
    );

    onProgress(const ExportProgressState(
      phase: ExportPhase.running,
      progress: 0.0,
    ));

    final session = await FFmpegKit.executeWithArgumentsAsync(
      buildResult.arguments,
      (FFmpegSession completedSession) async {
        _activeSessionId = null;
        await _stopForegroundExportNotification();

        final rc = await completedSession.getReturnCode();
        if (_cancelRequested || ReturnCode.isCancel(rc)) {
          final partial = File(outputPath);
          if (await partial.exists()) {
            await partial.delete();
          }
          const cancelledState = ExportProgressState(
            phase: ExportPhase.cancelled,
            progress: 0.0,
          );
          onProgress(cancelledState);
          if (!completer.isCompleted) completer.complete(cancelledState);
          return;
        }

        if (ReturnCode.isSuccess(rc) && File(outputPath).existsSync()) {
          final doneState = ExportProgressState(
            phase: ExportPhase.completed,
            progress: 1.0,
            outputPath: outputPath,
          );
          onProgress(doneState);
          if (!completer.isCompleted) completer.complete(doneState);
        } else {
          final logs = await completedSession.getFailStackTrace();
          final output = await completedSession.getOutput();
          final failedState = ExportProgressState(
            phase: ExportPhase.failed,
            progress: 0.0,
            errorMessage: logs ?? output ?? 'FFmpeg error ($rc)',
          );
          onProgress(failedState);
          if (!completer.isCompleted) completer.complete(failedState);
        }
      },
      null,
      (statistics) {
        final timeMs = statistics.getTime();
        if (timeMs > 0 && buildResult.expectedDurationMs > 0) {
          final ratio =
              (timeMs / buildResult.expectedDurationMs).clamp(0.0, 0.99);
          final state = ExportProgressState(
            phase: ExportPhase.running,
            progress: ratio,
          );
          onProgress(state);
          final pct = state.percent;
          if (pct != lastNotifiedPercent && pct % 2 == 0) {
            lastNotifiedPercent = pct;
            FlutterForegroundTask.updateService(
              notificationTitle: notificationTitle,
              notificationText: notificationProgressText(pct),
            );
          }
        }
      },
    );

    _activeSessionId = session.getSessionId();
    return completer.future;
  }

  Future<void> cancelExport() async {
    _cancelRequested = true;
    final id = _activeSessionId;
    if (id != null) {
      await FFmpegKit.cancel(id);
    } else {
      await FFmpegKit.cancel();
    }
    await _stopForegroundExportNotification();
  }

  Future<void> saveToGallery(String videoPath) async {
    final hasPerm = await Gal.hasPermission(toAlbum: true);
    if (!hasPerm) {
      await Gal.requestPermission(toAlbum: true);
    }
    await Gal.putVideo(videoPath, album: 'Ward Cut');
  }

  Future<void> shareVideo(String videoPath, {String? title}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(videoPath)],
        title: title ?? 'Ward Cut',
      ),
    );
  }

  Future<void> _startForegroundExportNotification({
    required String title,
    required String text,
  }) async {
    try {
      final perm = await FlutterForegroundTask.checkNotificationPermission();
      if (perm != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.updateService(
          notificationTitle: title,
          notificationText: text,
        );
      } else {
        await FlutterForegroundTask.startService(
          serviceId: 7001,
          notificationTitle: title,
          notificationText: text,
          callback: wardCutExportTaskCallback,
        );
      }
    } catch (_) {
      // Export still runs even if notification permission was denied.
    }
  }

  Future<void> _stopForegroundExportNotification() async {
    try {
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } catch (_) {}
  }
}
