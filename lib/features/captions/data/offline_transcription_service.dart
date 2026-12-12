import 'dart:convert';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

import '../../../core/storage/project_file_store.dart';
import '../../editor/domain/models/ward_project.dart';
import '../domain/arabic_text_processor.dart';
import '../domain/caption_models.dart';

enum TranscriptionStage {
  extractingAudio,
  preparingModel,
  transcribing,
}

class OfflineTranscriptionService {
  OfflineTranscriptionService({required ProjectFileStore fileStore})
      : _fileStore = fileStore;

  final ProjectFileStore _fileStore;
  final WhisperController _whisper = WhisperController();
  static const _uuid = Uuid();
  static const _kUserTemplatesKey = 'ward_cut_user_caption_templates_v1';

  Future<List<CaptionSegment>> transcribeProject({
    required WardProject project,
    required CaptionLanguageMode languageMode,
    required CaptionLineLayout layout,
    bool useHighAccuracyModel = false,
    void Function(TranscriptionStage stage, int percent)? onProgress,
  }) async {
    if (project.primaryClips.isEmpty) {
      throw StateError('No video clips to transcribe');
    }

    final proxyDir = await _fileStore.proxyDir(project.id);
    final wavPath = p.join(proxyDir.path, 'stt_${_uuid.v4()}.wav');

    try {
      // 1. Extract mono 16kHz PCM WAV off UI thread (required by whisper.cpp)
      onProgress?.call(TranscriptionStage.extractingAudio, 10);
      final extracted = await _extractProjectSpeechWav(project, wavPath);
      if (!extracted) {
        throw StateError('Failed to extract audio for transcription');
      }

      // 2. Ensure local Whisper multilingual model is cached on device
      final model = useHighAccuracyModel ? WhisperModel.base : WhisperModel.tiny;
      onProgress?.call(TranscriptionStage.preparingModel, 25);
      await _whisper.downloadModel(model);

      // 3. Run on-device offline transcription with word-level timestamps
      onProgress?.call(TranscriptionStage.transcribing, 35);
      final langCode = switch (languageMode) {
        CaptionLanguageMode.auto => 'auto',
        CaptionLanguageMode.arabic => 'ar',
        CaptionLanguageMode.english => 'en',
      };

      final prompt = languageMode == CaptionLanguageMode.english
          ? 'Clear punctuation and accurate English words.'
          : 'كلام عربي فصحى ولهجة مصرية وخليجية وشامية مع كلمات إنجليزية واضحة وعلامات ترقيم.';

      final result = await _whisper.transcribe(
        model: model,
        audioPath: wavPath,
        lang: langCode,
        withSegments: true,
        splitOnWord: true,
        suppressNonSpeechTokens: true,
        initialPrompt: prompt,
        onProgress: (pct) {
          final scaled = (35 + (pct * 0.65)).round().clamp(35, 99);
          onProgress?.call(TranscriptionStage.transcribing, scaled);
        },
      );

      final rawSegments = result?.transcription.segments ?? const [];
      if (rawSegments.isEmpty) {
        final fullText = result?.transcription.text.trim() ?? '';
        if (fullText.isEmpty) return const [];
        final segId = _uuid.v4();
        final words = ArabicTextProcessor.buildTimedWords(
          segmentId: segId,
          text: fullText,
          startMs: 0,
          endMs: project.totalDurationMs.clamp(1000, 600000),
        );
        return ArabicTextProcessor.regroupSegments(
          [
            CaptionSegment(
              id: segId,
              startMs: 0,
              endMs: project.totalDurationMs.clamp(1000, 600000),
              words: words,
              language: langCode == 'en' ? 'en' : 'ar',
            ),
          ],
          layout,
        );
      }

      final timedWords = <CaptionWord>[];
      var wordCounter = 0;
      for (final seg in rawSegments) {
        final cleaned = seg.text.trim();
        if (cleaned.isEmpty) continue;
        final startMs = seg.fromTs.inMilliseconds.clamp(0, project.totalDurationMs);
        final endMs = seg.toTs.inMilliseconds
            .clamp(startMs + 80, project.totalDurationMs + 200);

        final tokens = cleaned
            .split(RegExp(r'\s+'))
            .where((t) => t.isNotEmpty)
            .toList();
        if (tokens.length == 1) {
          final tok = tokens.first;
          timedWords.add(
            CaptionWord(
              id: 'w_${wordCounter++}_$startMs',
              text: tok,
              startMs: startMs,
              endMs: endMs,
              isEmphasized: ArabicTextProcessor.isImportantWord(tok),
              emoji: ArabicTextProcessor.detectEmojiForWord(tok),
            ),
          );
        } else {
          timedWords.addAll(
            ArabicTextProcessor.buildTimedWords(
              segmentId: 'seg_${wordCounter++}',
              text: cleaned,
              startMs: startMs,
              endMs: endMs,
            ),
          );
        }
      }

      if (timedWords.isEmpty) return const [];
      final rawSingle = CaptionSegment(
        id: 'raw_all',
        startMs: timedWords.first.startMs,
        endMs: timedWords.last.endMs,
        words: timedWords,
        language: langCode == 'en' ? 'en' : 'ar',
      );
      return ArabicTextProcessor.regroupSegments([rawSingle], layout);
    } finally {
      final f = File(wavPath);
      if (await f.exists()) {
        await f.delete();
      }
    }
  }

  Future<bool> _extractProjectSpeechWav(
    WardProject project,
    String outputWavPath,
  ) async {
    final clips = project.primaryClips;
    final args = <String>['-y'];
    final parts = <String>[];
    final concatLabels = StringBuffer();

    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      if (clip.isFreezeFrame || !clip.hasAudio || clip.isMuted) {
        final durSec = (clip.effectiveDurationMs / 1000.0).toStringAsFixed(3);
        parts.add('anullsrc=channel_layout=mono:sample_rate=16000:d=$durSec[a$i]');
      } else {
        final inputIdx = args.where((a) => a == '-i').length;
        args.addAll(['-i', clip.sourcePath]);
        final st = (clip.trimStartMs / 1000.0).toStringAsFixed(3);
        final en = (clip.trimEndMs / 1000.0).toStringAsFixed(3);
        parts.add(
          '[$inputIdx:a]atrim=start=$st:end=$en,asetpts=PTS-STARTPTS,'
          'aformat=sample_rates=16000:channel_layouts=mono[a$i]',
        );
      }
      concatLabels.write('[a$i]');
    }

    if (!args.contains('-i')) {
      return false;
    }

    String outLabel = 'a0';
    if (clips.length > 1) {
      parts.add('${concatLabels.toString()}concat=n=${clips.length}:v=0:a=1[aout]');
      outLabel = 'aout';
    }

    args.addAll([
      '-filter_complex',
      parts.join(';'),
      '-map',
      '[$outLabel]',
      '-ac',
      '1',
      '-ar',
      '16000',
      '-c:a',
      'pcm_s16le',
      outputWavPath,
    ]);

    final session = await FFmpegKit.executeWithArguments(args);
    final rc = await session.getReturnCode();
    return ReturnCode.isSuccess(rc) && File(outputWavPath).existsSync();
  }

  Future<String> exportSubtitleFile({
    required String projectId,
    required List<CaptionSegment> segments,
    required CaptionTrackSettings settings,
    required bool asVtt,
  }) async {
    final exportDir = await _fileStore.exportDir(projectId);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final ext = asVtt ? 'vtt' : 'srt';
    final path = p.join(exportDir.path, 'ward_cut_captions_$ts.$ext');
    final content = asVtt
        ? ArabicTextProcessor.exportToVtt(
            segments,
            numeralStyle: settings.numeralStyle,
            preserveDiacritics: settings.preserveDiacritics,
          )
        : ArabicTextProcessor.exportToSrt(
            segments,
            numeralStyle: settings.numeralStyle,
            preserveDiacritics: settings.preserveDiacritics,
          );
    await File(path).writeAsString(content, flush: true);
    return path;
  }

  Future<List<CaptionStylePreset>> loadUserTemplates() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kUserTemplatesKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => CaptionStylePreset.fromJson(
                Map<String, dynamic>.from(e as Map),
              ))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveUserTemplate(CaptionStylePreset preset) async {
    final existing = await loadUserTemplates();
    final stamped = preset.copyWith(
      id: 'user_${DateTime.now().millisecondsSinceEpoch}',
      isUserTemplate: true,
    );
    final next = [stamped, ...existing];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kUserTemplatesKey,
      jsonEncode(next.map((p) => p.toJson()).toList()),
    );
  }
}
