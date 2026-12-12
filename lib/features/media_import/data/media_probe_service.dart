import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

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
  waveform,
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
    final probe = await probeFile(localPath);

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

    var waveform = const <double>[];
    if (probe.hasAudio) {
      onStage?.call(ImportStage.waveform);
      waveform = await extractWaveformPeaks(
        sourcePath: localPath,
        projectId: projectId,
        clipId: clipId,
      );
    }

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
      waveformPeaks: waveform,
    );
  }

  Future<ProbeMetadata> probeFile(String filePath) async {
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
          final rateStr =
              stream.getAverageFrameRate() ?? stream.getRealFrameRate();
          final parsedFps = _parseFrameRate(rateStr);
          if (parsedFps != null && parsedFps > 1 && parsedFps <= 240) {
            fps = parsedFps;
          }
        } else if (type == 'audio') {
          hasAudio = true;
        }
      }
    }

    return ProbeMetadata(
      durationMs: durationMs < 200 ? 200 : durationMs,
      width: width,
      height: height,
      fps: fps,
      hasAudio: hasAudio,
    );
  }

  /// Extracts lightweight normalized waveform peaks (0.0..1.0) using low-rate
  /// mono PCM decoding so memory stays tiny even for long videos.
  Future<List<double>> extractWaveformPeaks({
    required String sourcePath,
    required String projectId,
    required String clipId,
    int bucketCount = 120,
  }) async {
    final pDir = await _fileStore.proxyDir(projectId);
    final tempPcm = File(p.join(pDir.path, '${clipId}_wave.pcm'));

    try {
      final session = await FFmpegKit.executeWithArguments([
        '-y',
        '-i',
        sourcePath,
        '-vn',
        '-ac',
        '1',
        '-ar',
        '800',
        '-f',
        's16le',
        tempPcm.path,
      ]);
      final rc = await session.getReturnCode();
      if (!ReturnCode.isSuccess(rc) || !await tempPcm.exists()) {
        return const [];
      }

      final bytes = await tempPcm.readAsBytes();
      if (bytes.length < 4) return const [];

      final sampleCount = bytes.length ~/ 2;
      final byteData = ByteData.sublistView(bytes);
      final targetBuckets = math.min(bucketCount, math.max(12, sampleCount));
      final samplesPerBucket = math.max(1, sampleCount ~/ targetBuckets);

      final peaks = <double>[];
      var maxPeak = 0.001;
      for (var b = 0; b < targetBuckets; b++) {
        final start = b * samplesPerBucket;
        final end = math.min(sampleCount, start + samplesPerBucket);
        var localMax = 0.0;
        for (var i = start; i < end; i++) {
          final val = byteData.getInt16(i * 2, Endian.little).abs() / 32768.0;
          if (val > localMax) localMax = val;
        }
        if (localMax > maxPeak) maxPeak = localMax;
        peaks.add(localMax);
      }

      return peaks
          .map((v) => (v / maxPeak).clamp(0.05, 1.0))
          .toList(growable: false);
    } catch (_) {
      return const [];
    } finally {
      if (await tempPcm.exists()) {
        await tempPcm.delete();
      }
    }
  }

  /// Extracts a high-resolution PNG frame at [sourcePositionMs] for Freeze Frame.
  Future<String?> extractFreezeFrameImage({
    required String projectId,
    required String sourcePath,
    required int sourcePositionMs,
  }) async {
    final thumbDir = await _fileStore.thumbnailDir(projectId);
    final outPath = p.join(thumbDir.path, 'freeze_${_uuid.v4()}.png');
    final sec = (sourcePositionMs / 1000.0).toStringAsFixed(3);
    final session = await FFmpegKit.executeWithArguments([
      '-y',
      '-ss',
      sec,
      '-i',
      sourcePath,
      '-vframes',
      '1',
      outPath,
    ]);
    final rc = await session.getReturnCode();
    if (ReturnCode.isSuccess(rc) && File(outPath).existsSync()) {
      return outPath;
    }
    return null;
  }

  /// Generates a fast low-res reversed preview proxy so reversed playback
  /// runs smoothly at 60fps in the preview player.
  Future<String?> generateReversedPreview({
    required String projectId,
    required ClipItem clip,
  }) async {
    final pDir = await _fileStore.proxyDir(projectId);
    final outPath = p.join(pDir.path, '${clip.id}_rev_proxy.mp4');
    final inputPath = clip.proxyPath ?? clip.sourcePath;
    final startSec = (clip.trimStartMs / 1000.0).toStringAsFixed(3);
    final endSec = (clip.trimEndMs / 1000.0).toStringAsFixed(3);

    final args = <String>[
      '-y',
      '-i',
      inputPath,
      '-vf',
      "trim=start=$startSec:end=$endSec,setpts=PTS-STARTPTS,reverse,scale='min(540,iw)':-2",
    ];
    if (clip.hasAudio) {
      args.addAll([
        '-af',
        'atrim=start=$startSec:end=$endSec,asetpts=PTS-STARTPTS,areverse',
        '-c:a',
        'aac',
        '-b:a',
        '96k',
      ]);
    } else {
      args.add('-an');
    }
    args.addAll([
      '-c:v',
      'libx264',
      '-preset',
      'ultrafast',
      '-crf',
      '28',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      outPath,
    ]);

    final session = await FFmpegKit.executeWithArguments(args);
    final rc = await session.getReturnCode();
    if (ReturnCode.isSuccess(rc) && File(outPath).existsSync()) {
      return outPath;
    }
    return null;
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
        p.join(
          thumbDirPath,
          '${clipId}_strip_${i.toString().padLeft(2, '0')}.jpg',
        ),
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

class ProbeMetadata {
  const ProbeMetadata({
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
