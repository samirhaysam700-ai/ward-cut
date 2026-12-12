import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/audio/data/audio_tools_service.dart';
import '../../features/captions/data/offline_transcription_service.dart';
import '../../features/fonts/data/arabic_font_repository.dart';
import '../../features/fonts/domain/font_repository.dart';
import '../../features/media_import/data/media_probe_service.dart';
import '../../features/projects/data/project_repository.dart';
import '../../features/projects/data/ward_database.dart';
import '../../features/rendering/data/export_service.dart';
import '../../features/rendering/domain/ffmpeg_filter_graph_builder.dart';
import '../storage/project_file_store.dart';

final wardDatabaseProvider = Provider<WardDatabase>((ref) {
  final db = WardDatabase();
  ref.onDispose(db.close);
  return db;
});

final projectFileStoreProvider = Provider<ProjectFileStore>((ref) {
  return ProjectFileStore();
});

final projectRepositoryProvider = Provider<ProjectRepository>((ref) {
  return ProjectRepository(
    database: ref.watch(wardDatabaseProvider),
    fileStore: ref.watch(projectFileStoreProvider),
  );
});

final mediaProbeServiceProvider = Provider<MediaProbeService>((ref) {
  return MediaProbeService(fileStore: ref.watch(projectFileStoreProvider));
});

final audioToolsServiceProvider = Provider<AudioToolsService>((ref) {
  final service = AudioToolsService(
    fileStore: ref.watch(projectFileStoreProvider),
    probeService: ref.watch(mediaProbeServiceProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

final fontRepositoryProvider = Provider<FontRepository>((ref) {
  return ArabicFontRepository(
    fileStore: ref.watch(projectFileStoreProvider),
  );
});

final offlineTranscriptionServiceProvider =
    Provider<OfflineTranscriptionService>((ref) {
  return OfflineTranscriptionService(
    fileStore: ref.watch(projectFileStoreProvider),
  );
});

final ffmpegBuilderProvider = Provider<FfmpegFilterGraphBuilder>((ref) {
  return const FfmpegFilterGraphBuilder();
});

final exportServiceProvider = Provider<ExportService>((ref) {
  return ExportService(
    fileStore: ref.watch(projectFileStoreProvider),
    builder: ref.watch(ffmpegBuilderProvider),
    fontRepository: ref.watch(fontRepositoryProvider),
  );
});

final projectsStreamProvider = StreamProvider((ref) {
  return ref.watch(projectRepositoryProvider).watchAllProjects();
});
