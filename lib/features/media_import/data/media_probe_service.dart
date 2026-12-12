import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/storage/project_file_store.dart';
import '../../editor/domain/models/ward_project.dart';

enum ImportStage {
  copying,
  probing,
  thumbnails,
  proxy,
}

class MediaProbeService {
  MediaProbeService({required ProjectFileStore fileStore})
      : _fileStore = fileStore;

  final ProjectFileStore _fileStore;
  static const _uuid = Uuid();

  Future<ClipItem> importVideoClip({
    required String projectId,
    required String originalFilePath,
    void Function(ImportStage stage)? onStage,
  }) async {
    final clipId = _uuid.v4();

    onStage?.call(ImportStage.copying);
    final localPath = await _fileStore.copyMediaIntoProject(
      projectId: projectId,
      sourcePath: originalFilePath,
      clipId: clipId,
    );

    onStage?.call(ImportStage.probing);
    final probe = await _probeFile(localPath);

    onStage?.call(ImportStage.thumbnails);
    final thumbDir = await _fileStore.thumbnailDir(projectId);
    final coverPath = p.join(thumbDir.path, '${clipId}_cover.jpg');
    await _extractSingleThumbnail(localPath, coverPath);
    final filmstrip = await _extractFilmstrip(
      sourcePath: localPath,
      thumbDirPath: thumbDir.path,
      clipId: clipId,
      durationMs: probe.durationMs,
    );

    String? proxyPath;
    if (probe.width > 1280 || probe.height > 1280) {
      onStage?.call(ImportStage.proxy);
      final pDir = await _fileStore.proxyDir(projectId);
      final candidate = p.join(pDir.path, '${clipId}_proxy.mp4');
      final ok = await _generatePreviewProxy(localPath, candidate);
      if (ok) {
        proxyPath = candidate;
      }
    }

    return ClipItem(
      id: clipId,
      sourcePath: localPath,
      proxyPath: proxyPath,
      thumbnailPath: File(coverPath).existsSync() ? coverPath : null,
      filmstripPaths: filmstrip,
      sourceDurationMs: probe.durationMs,
      trimStartMs: 0,
      trimEndMs: probe.durationMs,
      timelineStartMs: 0,
      width: probe.width,
      height: probe.height,
      fps: probe.fps,
      hasAudio: probe.hasAudio,
    );
  }

  Future<_ProbeMetadata> _probeFile(String filePath) async {
    final session = await FFprobeKit.getMediaInformation(filePath);
    final info = session.getMediaInformation();

    var durationMs = 5000;
    var width = 1080;
    var height = 1920;
    var fps = 30.0;
    var hasAudio = false;

    if (info != null) {
      final rawDur = double.tryParse(info.getDuration() ?? '');
      if (rawDur != null && rawDur > 0) {
        durationMs = (rawDur * 1000).round();
      }

      for (final stream in info.getStreams()) {
        final type = stream.getType();
        if (type == 'video') {
          var w = stream.getWidth() ?? width;
          var h = stream.getHeight() ?? height;
          final props = stream.getAllProperties();
          final rotation = _extractRotation(props);
          if (rotation.abs() == 90 || rotation.abs() == 270) {
            final tmp = w;
            w = h;
            h = tmp;
          }
          if (w > 0 && h > 0) {
            width = w;
            height = h;
          }
          final rateStr = stream.getAverageFrameRate() ?? stream.getRealFrameRate();
          final parsedFps = _parseFrameRate(rateStr);
          if (parsedFps != null && parsedFps > 1 && parsedFps <= 240) {
            fps = parsedFps;
          }
        } else if (type == 'audio') {
          hasAudio = true;
        }
      }
    }

    return _ProbeMetadata(
      durationMs: durationMs < 200 ? 200 : durationMs,
      width: width,
      height: height,
      fps: fps,
      hasAudio: hasAudio,
    );
  }

  int _extractRotation(Map<dynamic, dynamic>? props) {
    if (props == null) return 0;
    final tags = props['tags'];
    if (tags is Map && tags['rotate'] != null) {
      return int.tryParse(tags['rotate'].toString()) ?? 0;
    }
    final sideData = props['side_data_list'];
    if (sideData is List) {
      for (final item in sideData) {
        if (item is Map && item['rotation'] != null) {
          return int.tryParse(item['rotation'].toString()) ?? 0;
        }
      }
    }
    return 0;
  }

  double? _parseFrameRate(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    if (raw.contains('/')) {
      final parts = raw.split('/');
      if (parts.length == 2) {
        final numVal = double.tryParse(parts[0]);
        final denVal = double.tryParse(parts[1]);
        if (numVal != null && denVal != null && denVal > 0) {
          return numVal / denVal;
        }
      }
    }
    return double.tryParse(raw);
  }

  Future<void> _extractSingleThumbnail(String sourcePath, String outPath) async {
    await FFmpegKit.executeWithArguments([
      '-y',
      '-ss',
      '0.2',
      '-i',
      sourcePath,
      '-vframes',
      '1',
      '-vf',
      'scale=320:-2',
      '-q:v',
      '5',
      outPath,
    ]);
  }

  Future<List<String>> _extractFilmstrip({
    required String sourcePath,
    required String thumbDirPath,
    required String clipId,
    required int durationMs,
  }) async {
    const frameCount = 6;
    final durSec = (durationMs / 1000.0).clamp(0.5, 36000.0);
    final fpsFilter = (frameCount / durSec).toStringAsFixed(4);
    final pattern = p.join(thumbDirPath, '${clipId}_strip_%02d.jpg');

    await FFmpegKit.executeWithArguments([
      '-y',
      '-i',
      sourcePath,
      '-vf',
      'fps=$fpsFilter,scale=160:-2',
      '-vframes',
      '$frameCount',
      '-q:v',
      '7',
      pattern,
    ]);

    final paths = <String>[];
    for (var i = 1; i <= frameCount; i++) {
      final file = File(
        p.join(thumbDirPath, '${clipId}_strip_${i.toString().padLeft(2, '0')}.jpg'),
      );
      if (await file.exists()) {
        paths.add(file.path);
      }
    }
    return paths;
  }

  Future<bool> _generatePreviewProxy(String sourcePath, String proxyPath) async {
    final session = await FFmpegKit.executeWithArguments([
      '-y',
      '-i',
      sourcePath,
      '-vf',
      "scale='min(540,iw)':-2",
      '-c:v',
      'libx264',
      '-preset',
      'ultrafast',
      '-crf',
      '28',
      '-g',
      '15',
      '-pix_fmt',
      'yuv420p',
      '-c:a',
      'aac',
      '-b:a',
      '96k',
      '-movflags',
      '+faststart',
      proxyPath,
    ]);
    final rc = await session.getReturnCode();
    return ReturnCode.isSuccess(rc) && File(proxyPath).existsSync();
  }
}

class _ProbeMetadata {
  const _ProbeMetadata({
    required this.durationMs,
    required this.width,
    required this.height,
    required this.fps,
    required this.hasAudio,
  });

  final int durationMs;
  final int width;
  final int height;
  final double fps;
  final bool hasAudio;
}
