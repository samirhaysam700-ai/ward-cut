import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';

import '../../../core/storage/project_file_store.dart';
import '../../editor/domain/models/ward_project.dart';
import '../../media_import/data/media_probe_service.dart';

class BuiltInSoundEffect {
  const BuiltInSoundEffect({
    required this.id,
    required this.assetPath,
    required this.nameAr,
    required this.nameEn,
  });

  final String id;
  final String assetPath;
  final String nameAr;
  final String nameEn;
}

class AudioToolsService {
  AudioToolsService({
    required ProjectFileStore fileStore,
    required MediaProbeService probeService,
  })  : _fileStore = fileStore,
        _probeService = probeService;

  final ProjectFileStore _fileStore;
  final MediaProbeService _probeService;
  final AudioRecorder _recorder = AudioRecorder();
  static const _uuid = Uuid();

  static const List<BuiltInSoundEffect> builtInSoundEffects = [
    BuiltInSoundEffect(
      id: 'whoosh',
      assetPath: 'assets/sfx/sfx_whoosh.wav',
      nameAr: 'سحبة هواء',
      nameEn: 'Whoosh',
    ),
    BuiltInSoundEffect(
      id: 'pop',
      assetPath: 'assets/sfx/sfx_pop.wav',
      nameAr: 'فرقعة بوب',
      nameEn: 'Pop',
    ),
    BuiltInSoundEffect(
      id: 'ding',
      assetPath: 'assets/sfx/sfx_ding.wav',
      nameAr: 'رنة تنبيه',
      nameEn: 'Ding',
    ),
    BuiltInSoundEffect(
      id: 'swoosh',
      assetPath: 'assets/sfx/sfx_swoosh.wav',
      nameAr: 'انزلاق سريع',
      nameEn: 'Swoosh',
    ),
    BuiltInSoundEffect(
      id: 'click',
      assetPath: 'assets/sfx/sfx_click.wav',
      nameAr: 'نقرة',
      nameEn: 'Click',
    ),
    BuiltInSoundEffect(
      id: 'chime',
      assetPath: 'assets/sfx/sfx_chime.wav',
      nameAr: 'نغمة نجاح',
      nameEn: 'Chime',
    ),
    BuiltInSoundEffect(
      id: 'bass_drop',
      assetPath: 'assets/sfx/sfx_bass_drop.wav',
      nameAr: 'نزول باس',
      nameEn: 'Bass Drop',
    ),
    BuiltInSoundEffect(
      id: 'shutter',
      assetPath: 'assets/sfx/sfx_shutter.wav',
      nameAr: 'غالق كاميرا',
      nameEn: 'Camera Shutter',
    ),
    BuiltInSoundEffect(
      id: 'bell',
      assetPath: 'assets/sfx/sfx_bell.wav',
      nameAr: 'جرس خفيف',
      nameEn: 'Bell',
    ),
    BuiltInSoundEffect(
      id: 'glitch',
      assetPath: 'assets/sfx/sfx_glitch.wav',
      nameAr: 'تأثير جليتش',
      nameEn: 'Glitch Hit',
    ),
  ];

  /// Extracts audio track from a video clip into a standalone M4A file.
  Future<({String audioPath, List<double> peaks})?> detachAudioFromVideo({
    required String projectId,
    required ClipItem videoClip,
  }) async {
    final mediaDir = await _fileStore.mediaDir(projectId);
    final outId = _uuid.v4();
    final outPath = p.join(mediaDir.path, 'detached_$outId.m4a');

    final session = await FFmpegKit.executeWithArguments([
      '-y',
      '-i',
      videoClip.sourcePath,
      '-vn',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      outPath,
    ]);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc) || !File(outPath).existsSync()) {
      return null;
    }

    final peaks = videoClip.waveformPeaks.isNotEmpty
        ? videoClip.waveformPeaks
        : await _probeService.extractWaveformPeaks(
            sourcePath: outPath,
            projectId: projectId,
            clipId: outId,
          );
    return (audioPath: outPath, peaks: peaks);
  }

  /// Imports an external music/audio file into the project.
  Future<ClipItem> importAudioClip({
    required String projectId,
    required String sourcePath,
    required int timelineStartMs,
    AudioRole role = AudioRole.music,
    String? label,
  }) async {
    final clipId = _uuid.v4();
    final localPath = await _fileStore.copyMediaIntoProject(
      projectId: projectId,
      sourcePath: sourcePath,
      clipId: clipId,
    );
    final probe = await _probeService.probeFile(localPath);
    final peaks = await _probeService.extractWaveformPeaks(
      sourcePath: localPath,
      projectId: projectId,
      clipId: clipId,
    );

    return ClipItem(
      id: clipId,
      sourcePath: localPath,
      sourceDurationMs: probe.durationMs,
      trimStartMs: 0,
      trimEndMs: probe.durationMs,
      timelineStartMs: timelineStartMs,
      hasAudio: true,
      isAudioOnly: true,
      label: label ?? p.basenameWithoutExtension(sourcePath),
      waveformPeaks: peaks,
      audioRole: role,
    );
  }

  /// Copies a built-in SFX WAV asset into the project and returns a ready ClipItem.
  Future<ClipItem> createBuiltInSfxClip({
    required String projectId,
    required BuiltInSoundEffect sfx,
    required int timelineStartMs,
  }) async {
    final clipId = _uuid.v4();
    final mediaDir = await _fileStore.mediaDir(projectId);
    final targetPath = p.join(mediaDir.path, '${sfx.id}_$clipId.wav');

    final data = await rootBundle.load(sfx.assetPath);
    await File(targetPath).writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );

    final probe = await _probeService.probeFile(targetPath);
    final peaks = await _probeService.extractWaveformPeaks(
      sourcePath: targetPath,
      projectId: projectId,
      clipId: clipId,
      bucketCount: 40,
    );

    return ClipItem(
      id: clipId,
      sourcePath: targetPath,
      sourceDurationMs: probe.durationMs,
      trimStartMs: 0,
      trimEndMs: probe.durationMs,
      timelineStartMs: timelineStartMs,
      hasAudio: true,
      isAudioOnly: true,
      label: sfx.nameAr,
      waveformPeaks: peaks,
      audioRole: AudioRole.sfx,
    );
  }

  Future<bool> hasMicrophonePermission() => _recorder.hasPermission();

  Future<String?> startVoiceoverRecording({
    required String projectId,
  }) async {
    final granted = await _recorder.hasPermission();
    if (!granted) return null;
    final mediaDir = await _fileStore.mediaDir(projectId);
    final filePath = p.join(mediaDir.path, 'vo_${_uuid.v4()}.m4a');
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        sampleRate: 44100,
        bitRate: 128000,
        numChannels: 1,
      ),
      path: filePath,
    );
    return filePath;
  }

  Future<ClipItem?> stopVoiceoverRecording({
    required String projectId,
    required int timelineStartMs,
    required String label,
  }) async {
    final recordedPath = await _recorder.stop();
    if (recordedPath == null || !File(recordedPath).existsSync()) return null;

    final clipId = _uuid.v4();
    final probe = await _probeService.probeFile(recordedPath);
    final peaks = await _probeService.extractWaveformPeaks(
      sourcePath: recordedPath,
      projectId: projectId,
      clipId: clipId,
    );

    return ClipItem(
      id: clipId,
      sourcePath: recordedPath,
      sourceDurationMs: probe.durationMs,
      trimStartMs: 0,
      trimEndMs: probe.durationMs,
      timelineStartMs: timelineStartMs,
      hasAudio: true,
      isAudioOnly: true,
      label: label,
      waveformPeaks: peaks,
      audioRole: AudioRole.voiceover,
    );
  }

  Future<void> dispose() async {
    await _recorder.dispose();
  }
}
