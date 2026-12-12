import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/ward_theme.dart';
import '../../../core/utils/time_formatter.dart';
import '../../../l10n/app_localizations.dart';
import '../../editor/presentation/editor_controller.dart';
import '../../fonts/presentation/arabic_font_picker_sheet.dart';
import '../data/offline_transcription_service.dart';
import '../domain/arabic_text_processor.dart';
import '../domain/caption_models.dart';
import '../domain/caption_presets.dart';
import 'caption_renderer_widget.dart';

class CaptionsSheet extends ConsumerStatefulWidget {
  const CaptionsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const CaptionsSheet(),
    );
  }

  @override
  ConsumerState<CaptionsSheet> createState() => _CaptionsSheetState();
}

class _CaptionsSheetState extends ConsumerState<CaptionsSheet>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  CaptionLanguageMode _languageMode = CaptionLanguageMode.auto;
  bool _highAccuracyModel = false;
  bool _isTranscribing = false;
  int _transcribePercent = 0;
  TranscriptionStage? _transcribeStage;

  CaptionStyleCategory? _selectedCategory;
  bool _showUserTemplatesOnly = false;
  List<CaptionStylePreset> _userTemplates = const [];

  Timer? _livePreviewTimer;
  int _previewClockMs = 0;

  static final _samplePreviewSegment = CaptionSegment(
    id: 'sample_preview',
    startMs: 0,
    endMs: 3600,
    words: ArabicTextProcessor.buildTimedWords(
      segmentId: 'sample_preview',
      text: 'مَرحباً بِكَ في Ward Cut 2026 🔥',
      startMs: 0,
      endMs: 3600,
    ),
  );

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadUserTemplates();
    _livePreviewTimer = Timer.periodic(const Duration(milliseconds: 60), (_) {
      if (!mounted) return;
      setState(() => _previewClockMs = (_previewClockMs + 60) % 3600);
    });
  }

  Future<void> _loadUserTemplates() async {
    final loaded =
        await ref.read(offlineTranscriptionServiceProvider).loadUserTemplates();
    if (mounted) {
      setState(() => _userTemplates = loaded);
    }
  }

  @override
  void dispose() {
    _livePreviewTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _runOfflineTranscription() async {
    final editorState = ref.read(editorControllerProvider);
    if (editorState == null || editorState.project.primaryClips.isEmpty) return;

    setState(() {
      _isTranscribing = true;
      _transcribePercent = 5;
      _transcribeStage = TranscriptionStage.extractingAudio;
    });

    try {
      final segments = await ref
          .read(offlineTranscriptionServiceProvider)
          .transcribeProject(
            project: editorState.project,
            languageMode: _languageMode,
            layout: editorState.project.captionSettings.lineLayout,
            useHighAccuracyModel: _highAccuracyModel,
            onProgress: (stage, pct) {
              if (!mounted) return;
              setState(() {
                _transcribeStage = stage;
                _transcribePercent = pct;
              });
            },
          );

      if (!mounted) return;
      await ref.read(editorControllerProvider.notifier).setCaptions(segments);
      if (!mounted) return;
      setState(() => _isTranscribing = false);
      if (segments.isNotEmpty) {
        _tabController.animateTo(1);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isTranscribing = false);
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.operationFailed)),
      );
    }
  }

  Future<void> _addManualCaption() async {
    final l10n = AppLocalizations.of(context);
    final editorState = ref.read(editorControllerProvider);
    if (editorState == null) return;

    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.addManualCaptionLabel),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          textDirection: TextDirection.rtl,
          decoration: InputDecoration(
            hintText: l10n.enterTextHint,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || text.isEmpty || !mounted) return;

    final startMs = editorState.playheadMs;
    final maxMs = editorState.project.totalDurationMs > 0
        ? editorState.project.totalDurationMs
        : startMs + 3000;
    final endMs = (startMs + 3000).clamp(startMs + 500, maxMs + 3000);
    final segId = const Uuid().v4();
    final newSeg = CaptionSegment(
      id: segId,
      startMs: startMs,
      endMs: endMs,
      words: ArabicTextProcessor.buildTimedWords(
        segmentId: segId,
        text: text,
        startMs: startMs,
        endMs: endMs,
      ),
    );
    final updated = [...editorState.project.captions, newSeg];
    await ref.read(editorControllerProvider.notifier).setCaptions(updated);
  }

  Future<void> _importSrtOrVtt() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['srt', 'vtt'],
    );
    final path = file?.path;
    if (path == null || path.isEmpty || !mounted) return;
    final raw = await File(path).readAsString();
    final parsed = ArabicTextProcessor.parseSrtOrVtt(raw);
    if (parsed.isNotEmpty && mounted) {
      await ref.read(editorControllerProvider.notifier).setCaptions(parsed);
      _tabController.animateTo(1);
    }
  }

  Future<void> _exportSubtitles({required bool asVtt}) async {
    final editorState = ref.read(editorControllerProvider);
    if (editorState == null || editorState.project.captions.isEmpty) return;
    final path = await ref
        .read(offlineTranscriptionServiceProvider)
        .exportSubtitleFile(
          projectId: editorState.project.id,
          segments: editorState.project.captions,
          settings: editorState.project.captionSettings,
          asVtt: asVtt,
        );
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        title: editorState.project.name,
      ),
    );
  }

  Future<void> _editWordDialog(CaptionSegment seg, CaptionWord word) async {
    final l10n = AppLocalizations.of(context);
    final ctrl = TextEditingController(text: word.text);
    final nextText = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.editWordTitle),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textDirection: TextDirection.rtl,
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (nextText != null && nextText.isNotEmpty && mounted) {
      await ref.read(editorControllerProvider.notifier).updateCaptionWord(
            segmentId: seg.id,
            wordId: word.id,
            newText: nextText,
          );
    }
  }

  Future<void> _improveAllCaptions() async {
    final editorState = ref.read(editorControllerProvider);
    if (editorState == null || editorState.project.captions.isEmpty) return;
    final improved = editorState.project.captions.map((seg) {
      final improvedSentence =
          ArabicTextProcessor.improveCaptionText(seg.fullText);
      return seg.copyWith(
        words: ArabicTextProcessor.buildTimedWords(
          segmentId: seg.id,
          text: improvedSentence,
          startMs: seg.startMs,
          endMs: seg.endMs,
        ),
      );
    }).toList();
    await ref.read(editorControllerProvider.notifier).setCaptions(improved);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).captionsImprovedMsg)),
    );
  }

  Future<void> _saveCurrentStyleAsTemplate(CaptionStylePreset style) async {
    final l10n = AppLocalizations.of(context);
    final ctrl = TextEditingController(text: '${style.nameAr} (خاص)');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.saveCaptionTemplateLabel),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    await ref
        .read(offlineTranscriptionServiceProvider)
        .saveUserTemplate(style.copyWith(nameAr: name));
    await _loadUserTemplates();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.templateSavedMsg)),
    );
  }

  String _stageText(AppLocalizations l10n, TranscriptionStage? stage) {
    return switch (stage) {
      TranscriptionStage.extractingAudio => l10n.extractingSpeechAudio,
      TranscriptionStage.preparingModel => l10n.preparingOfflineModel,
      TranscriptionStage.transcribing || null => l10n.transcribingSpeech,
    };
  }

  String _catNameAr(CaptionStyleCategory cat) {
    return switch (cat) {
      CaptionStyleCategory.karaoke => 'كاريوكي',
      CaptionStyleCategory.reelsWord => 'ريلز',
      CaptionStyleCategory.cleanBar => 'شريط نظيف',
      CaptionStyleCategory.coloredBg => 'خلفية ملونة',
      CaptionStyleCategory.neon => 'نيون',
      CaptionStyleCategory.threeD => 'ثلاثي الأبعاد',
      CaptionStyleCategory.strokeShadow => 'حدود وظل',
      CaptionStyleCategory.handDrawn => 'يدوي',
      CaptionStyleCategory.emojiAuto => 'إيموجي تلقائي',
      CaptionStyleCategory.emphasisScale => 'تكبير المؤكد',
    };
  }

  String _animNameAr(CaptionAnimation anim) {
    return switch (anim) {
      CaptionAnimation.fade => 'ظهور',
      CaptionAnimation.pop => 'تكبير',
      CaptionAnimation.bounce => 'ارتداد',
      CaptionAnimation.slide => 'انزلاق',
      CaptionAnimation.typewriter => 'حرف حرف',
      CaptionAnimation.wave => 'تمويج',
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final editorState = ref.watch(editorControllerProvider);
    if (editorState == null) return const SizedBox.shrink();

    final project = editorState.project;
    final settings = project.captionSettings;
    final captions = project.captions;
    final ctrl = ref.read(editorControllerProvider.notifier);

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.86,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: WardTheme.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 8),
            TabBar(
              controller: _tabController,
              indicatorColor: WardTheme.accent,
              labelColor: WardTheme.accent,
              unselectedLabelColor: WardTheme.textSecondary,
              tabs: [
                Tab(text: l10n.captionsTabTranscribe),
                Tab(text: '${l10n.captionsTabEdit} (${captions.length})'),
                Tab(text: l10n.captionsTabStyles),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  // === TAB 1: OFFLINE TRANSCRIPTION & IMPORT/EXPORT ===
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text(
                        l10n.transcriptionLanguageLabel,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: Text(l10n.langAutoDetect),
                            selected: _languageMode == CaptionLanguageMode.auto,
                            selectedColor: WardTheme.accent,
                            onSelected: (_) => setState(
                              () => _languageMode = CaptionLanguageMode.auto,
                            ),
                          ),
                          ChoiceChip(
                            label: Text(l10n.langArabicDialects),
                            selected:
                                _languageMode == CaptionLanguageMode.arabic,
                            selectedColor: WardTheme.accent,
                            onSelected: (_) => setState(
                              () => _languageMode = CaptionLanguageMode.arabic,
                            ),
                          ),
                          ChoiceChip(
                            label: Text(l10n.langEnglish),
                            selected:
                                _languageMode == CaptionLanguageMode.english,
                            selectedColor: WardTheme.accent,
                            onSelected: (_) => setState(
                              () => _languageMode = CaptionLanguageMode.english,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: WardTheme.accent,
                        title: Text(
                          l10n.highAccuracyOfflineModel,
                          style: const TextStyle(fontSize: 13),
                        ),
                        value: _highAccuracyModel,
                        onChanged: (v) =>
                            setState(() => _highAccuracyModel = v),
                      ),
                      const SizedBox(height: 8),
                      if (_isTranscribing) ...[
                        LinearProgressIndicator(
                          value: _transcribePercent / 100.0,
                          color: WardTheme.accent,
                          backgroundColor: WardTheme.surfaceElevated,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${_stageText(l10n, _transcribeStage)} ($_transcribePercent%)',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: WardTheme.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ] else
                        ElevatedButton.icon(
                          onPressed: project.primaryClips.isEmpty
                              ? null
                              : _runOfflineTranscription,
                          icon: const Icon(Icons.auto_awesome_rounded),
                          label: Text(l10n.autoTranscribeOfflineBtn),
                        ),
                      const Divider(color: WardTheme.border, height: 28),
                      // Formatting options: Diacritics, Numerals 123/١٢٣, Line word count
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: WardTheme.accent,
                        title: Text(
                          l10n.preserveDiacriticsLabel,
                          style: const TextStyle(fontSize: 13),
                        ),
                        value: settings.preserveDiacritics,
                        onChanged: (v) => ctrl.updateCaptionSettings(
                          settings.copyWith(preserveDiacritics: v),
                        ),
                      ),
                      Row(
                        children: [
                          Text(
                            l10n.numeralStyleLabel,
                            style: const TextStyle(fontSize: 13),
                          ),
                          const Spacer(),
                          ChoiceChip(
                            label: const Text('123'),
                            selected: settings.numeralStyle ==
                                CaptionNumeralStyle.western,
                            selectedColor: WardTheme.accent,
                            onSelected: (_) => ctrl.updateCaptionSettings(
                              settings.copyWith(
                                numeralStyle: CaptionNumeralStyle.western,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ChoiceChip(
                            label: const Text('١٢٣'),
                            selected: settings.numeralStyle ==
                                CaptionNumeralStyle.arabicIndic,
                            selectedColor: WardTheme.accent,
                            onSelected: (_) => ctrl.updateCaptionSettings(
                              settings.copyWith(
                                numeralStyle: CaptionNumeralStyle.arabicIndic,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            l10n.wordsPerLineLabel,
                            style: const TextStyle(fontSize: 13),
                          ),
                          const Spacer(),
                          for (final layout in CaptionLineLayout.values)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(start: 6),
                              child: ChoiceChip(
                                label: Text(
                                  switch (layout) {
                                    CaptionLineLayout.oneWord => l10n.layoutOneWord,
                                    CaptionLineLayout.twoWords => l10n.layoutTwoWords,
                                    CaptionLineLayout.twoLines => l10n.layoutTwoLines,
                                  },
                                ),
                                selected: settings.lineLayout == layout,
                                selectedColor: WardTheme.accent,
                                onSelected: (_) async {
                                  await ctrl.updateCaptionSettings(
                                    settings.copyWith(lineLayout: layout),
                                  );
                                  if (captions.isNotEmpty) {
                                    final regrouped =
                                        ArabicTextProcessor.regroupSegments(
                                      captions,
                                      layout,
                                    );
                                    await ctrl.setCaptions(regrouped);
                                  }
                                },
                              ),
                            ),
                        ],
                      ),
                      const Divider(color: WardTheme.border, height: 28),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _addManualCaption,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: Text(l10n.addManualCaptionLabel),
                          ),
                          OutlinedButton.icon(
                            onPressed: _importSrtOrVtt,
                            icon: const Icon(Icons.file_open_rounded, size: 18),
                            label: Text(l10n.importSrtVttLabel),
                          ),
                          OutlinedButton.icon(
                            onPressed: captions.isEmpty
                                ? null
                                : () => _exportSubtitles(asVtt: false),
                            icon: const Icon(Icons.download_rounded, size: 18),
                            label: const Text('SRT'),
                          ),
                          OutlinedButton.icon(
                            onPressed: captions.isEmpty
                                ? null
                                : () => _exportSubtitles(asVtt: true),
                            icon: const Icon(Icons.download_rounded, size: 18),
                            label: const Text('VTT'),
                          ),
                        ],
                      ),
                    ],
                  ),

                  // === TAB 2: WORD-BY-WORD & SENTENCE EDITOR ===
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed:
                                    captions.isEmpty ? null : _improveAllCaptions,
                                icon: const Icon(Icons.auto_fix_high_rounded,
                                    size: 18),
                                label: Text(l10n.improveCaptionsBtn),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: _addManualCaption,
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: Text(l10n.addManualCaptionLabel),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: captions.isEmpty
                            ? Center(
                                child: Text(
                                  l10n.noCaptionsYet,
                                  style: const TextStyle(
                                    color: WardTheme.textSecondary,
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.all(14),
                                itemCount: captions.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (ctx, i) {
                                  final seg = captions[i];
                                  return Card(
                                    margin: EdgeInsets.zero,
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                '${formatPreciseTimecodeMs(seg.startMs)} - ${formatPreciseTimecodeMs(seg.endMs)}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: WardTheme.accent,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const Spacer(),
                                              if (i < captions.length - 1)
                                                IconButton(
                                                  tooltip: l10n.mergeCaptionLabel,
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  icon: const Icon(
                                                    Icons.merge_type_rounded,
                                                    size: 18,
                                                  ),
                                                  onPressed: () {
                                                    final merged =
                                                        ArabicTextProcessor
                                                            .mergeAdjacentSegments(
                                                      captions,
                                                      i,
                                                    );
                                                    ctrl.setCaptions(merged);
                                                  },
                                                ),
                                              if (seg.words.length >= 2)
                                                IconButton(
                                                  tooltip: l10n.splitCaptionLabel,
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  icon: const Icon(
                                                    Icons.call_split_rounded,
                                                    size: 18,
                                                  ),
                                                  onPressed: () {
                                                    final split =
                                                        ArabicTextProcessor
                                                            .splitSegmentAtWord(
                                                      captions,
                                                      seg.id,
                                                      seg.words.length ~/ 2,
                                                    );
                                                    ctrl.setCaptions(split);
                                                  },
                                                ),
                                              IconButton(
                                                tooltip: l10n.delete,
                                                visualDensity:
                                                    VisualDensity.compact,
                                                icon: const Icon(
                                                  Icons.delete_outline_rounded,
                                                  size: 18,
                                                  color: Colors.redAccent,
                                                ),
                                                onPressed: () =>
                                                    ctrl.deleteCaptionSegment(
                                                  seg.id,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: seg.words.map((word) {
                                              return ActionChip(
                                                label: Text(
                                                  ArabicTextProcessor
                                                      .formatWordForDisplay(
                                                    word.text,
                                                    numeralStyle:
                                                        settings.numeralStyle,
                                                    preserveDiacritics: settings
                                                        .preserveDiacritics,
                                                  ),
                                                ),
                                                backgroundColor:
                                                    WardTheme.surfaceElevated,
                                                onPressed: () =>
                                                    _editWordDialog(seg, word),
                                              );
                                            }).toList(),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),

                  // === TAB 3: 40 STYLES + LIVE PREVIEW + FULL CUSTOMIZATION ===
                  ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      // Live Animated RTL Style Preview
                      Container(
                        height: 112,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF1A1A28), Color(0xFF0D0D14)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: WardTheme.border),
                        ),
                        child: CaptionPreviewOverlay(
                          segment: _samplePreviewSegment,
                          settings: settings.copyWith(
                            style: settings.style.copyWith(posY: 0.52),
                          ),
                          timelineMs: _previewClockMs,
                        ),
                      ),
                      const SizedBox(height: 10),
                      // Category Chips
                      SizedBox(
                        height: 36,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: ChoiceChip(
                                label: Text(
                                  '${l10n.fontCatAll} (${CaptionPresets.builtIn40.length})',
                                ),
                                selected: _selectedCategory == null &&
                                    !_showUserTemplatesOnly,
                                selectedColor: WardTheme.accent,
                                onSelected: (_) => setState(() {
                                  _selectedCategory = null;
                                  _showUserTemplatesOnly = false;
                                }),
                              ),
                            ),
                            if (_userTemplates.isNotEmpty)
                              Padding(
                                padding:
                                    const EdgeInsetsDirectional.only(end: 6),
                                child: ChoiceChip(
                                  label: Text(
                                    '${l10n.myTemplatesLabel} (${_userTemplates.length})',
                                  ),
                                  selected: _showUserTemplatesOnly,
                                  selectedColor: WardTheme.accent,
                                  onSelected: (_) => setState(() {
                                    _showUserTemplatesOnly = true;
                                    _selectedCategory = null;
                                  }),
                                ),
                              ),
                            for (final cat in CaptionStyleCategory.values)
                              Padding(
                                padding:
                                    const EdgeInsetsDirectional.only(end: 6),
                                child: ChoiceChip(
                                  label: Text(_catNameAr(cat)),
                                  selected: _selectedCategory == cat,
                                  selectedColor: WardTheme.accent,
                                  onSelected: (_) => setState(() {
                                    _selectedCategory = cat;
                                    _showUserTemplatesOnly = false;
                                  }),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      // Styles Grid
                      Builder(
                        builder: (_) {
                          final list = _showUserTemplatesOnly
                              ? _userTemplates
                              : (_selectedCategory == null
                                  ? CaptionPresets.builtIn40
                                  : CaptionPresets.builtIn40
                                      .where((s) => s.category == _selectedCategory)
                                      .toList());
                          return GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                              childAspectRatio: 2.35,
                            ),
                            itemCount: list.length,
                            itemBuilder: (_, idx) {
                              final preset = list[idx];
                              final sel = settings.style.id == preset.id;
                              return Material(
                                color: sel
                                    ? WardTheme.accentSoft
                                    : WardTheme.surfaceElevated,
                                borderRadius: BorderRadius.circular(12),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => ctrl.updateCaptionSettings(
                                    settings.copyWith(style: preset),
                                  ),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: sel
                                            ? WardTheme.accent
                                            : WardTheme.border,
                                        width: sel ? 2 : 1,
                                      ),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          preset.nameAr,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: preset
                                                .font.effectiveFlutterFamily,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: Color(preset.activeWordColor),
                                          ),
                                        ),
                                        Text(
                                          preset.font.family,
                                          style: const TextStyle(
                                            fontSize: 9.5,
                                            color: WardTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                      const Divider(color: WardTheme.border, height: 24),
                      // Full Style Customization
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.font_download_rounded,
                          color: WardTheme.accent,
                        ),
                        title: Text(settings.style.font.family),
                        subtitle: Text(l10n.chooseFontLabel),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: () async {
                          final picked = await ArabicFontPickerSheet.show(
                            context,
                            projectId: project.id,
                            initialFont: settings.style.font,
                          );
                          if (picked != null) {
                            await ctrl.updateCaptionSettings(
                              settings.copyWith(
                                style: settings.style.copyWith(font: picked),
                              ),
                            );
                          }
                        },
                      ),
                      // Animations (6)
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: CaptionAnimation.values.map((anim) {
                          return ChoiceChip(
                            label: Text(_animNameAr(anim)),
                            selected: settings.style.animation == anim,
                            selectedColor: WardTheme.accent,
                            onSelected: (_) => ctrl.updateCaptionSettings(
                              settings.copyWith(
                                style:
                                    settings.style.copyWith(animation: anim),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                      // Size & Vertical Position sliders
                      Row(
                        children: [
                          Text(
                            '${l10n.fontSizeLabel}: ${settings.style.fontSize.round()}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          Expanded(
                            child: Directionality(
                              textDirection: TextDirection.ltr,
                              child: Slider(
                                value: settings.style.fontSize,
                                min: 20,
                                max: 68,
                                activeColor: WardTheme.accent,
                                onChanged: (v) => ctrl.updateCaptionSettings(
                                  settings.copyWith(
                                    style:
                                        settings.style.copyWith(fontSize: v),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Text(
                            l10n.captionPositionLabel,
                            style: const TextStyle(fontSize: 12),
                          ),
                          Expanded(
                            child: Directionality(
                              textDirection: TextDirection.ltr,
                              child: Slider(
                                value: settings.style.posY,
                                min: 0.18,
                                max: 0.90,
                                activeColor: WardTheme.accent,
                                onChanged: (v) => ctrl.updateCaptionSettings(
                                  settings.copyWith(
                                    style: settings.style.copyWith(posY: v),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: WardTheme.accent,
                        title: Text(
                          l10n.autoEmojiToggleLabel,
                          style: const TextStyle(fontSize: 13),
                        ),
                        value: settings.style.autoEmoji,
                        onChanged: (v) => ctrl.updateCaptionSettings(
                          settings.copyWith(
                            style: settings.style.copyWith(autoEmoji: v),
                          ),
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: WardTheme.accent,
                        title: Text(
                          l10n.emphasizeWordsToggleLabel,
                          style: const TextStyle(fontSize: 13),
                        ),
                        value: settings.style.emphasizeImportantWords,
                        onChanged: (v) => ctrl.updateCaptionSettings(
                          settings.copyWith(
                            style: settings.style
                                .copyWith(emphasizeImportantWords: v),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () =>
                                  _saveCurrentStyleAsTemplate(settings.style),
                              icon: const Icon(Icons.bookmark_add_rounded,
                                  size: 18),
                              label: Text(l10n.saveCaptionTemplateLabel),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: Text(l10n.applyToAllVideoLabel),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
