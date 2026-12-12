import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/storage/project_file_store.dart';
import '../../editor/domain/models/ward_project.dart';
import 'ward_database.dart';

class ProjectRepository {
  ProjectRepository({
    required WardDatabase database,
    required ProjectFileStore fileStore,
  })  : _db = database,
        _fileStore = fileStore;

  final WardDatabase _db;
  final ProjectFileStore _fileStore;
  static const _uuid = Uuid();

  Stream<List<WardProject>> watchAllProjects() {
    return _db.watchAllProjects().map(
          (rows) => rows
              .map((row) => WardProject.fromJsonString(row.projectJson))
              .toList(),
        );
  }

  Future<WardProject?> getProjectById(String id) async {
    final row = await _db.getProjectRow(id);
    if (row == null) return null;
    return WardProject.fromJsonString(row.projectJson);
  }

  Future<WardProject> createProject({required String name}) async {
    final project = WardProject.empty(
      id: _uuid.v4(),
      name: name,
    );
    await _fileStore.projectDir(project.id);
    await saveProject(project);
    return project;
  }

  Future<void> saveProject(WardProject project) async {
    await _db.upsertProject(
      ProjectsTableCompanion(
        id: Value(project.id),
        name: Value(project.name),
        projectJson: Value(project.toJsonString()),
        thumbnailPath: Value(project.thumbnailPath),
        durationMs: Value(project.totalDurationMs),
        createdAt: Value(project.createdAt),
        updatedAt: Value(project.updatedAt),
        syncVersion: Value(project.syncVersion),
        syncStatus: Value(project.syncStatus.name),
        remoteId: Value(project.remoteId),
      ),
    );
  }

  Future<void> renameProject(String id, String newName) async {
    final existing = await getProjectById(id);
    if (existing == null) return;
    final updated = existing.copyWith(
      name: newName.trim(),
      updatedAt: DateTime.now(),
      syncVersion: existing.syncVersion + 1,
      syncStatus: SyncStatus.dirty,
    );
    await saveProject(updated);
  }

  Future<WardProject?> duplicateProject(
    String id, {
    required String copySuffix,
  }) async {
    final existing = await getProjectById(id);
    if (existing == null) return null;

    final newId = _uuid.v4();
    await _fileStore.copyProjectDirectory(
      fromProjectId: existing.id,
      toProjectId: newId,
    );

    final rewrittenJson = existing.toJsonString().replaceAll(existing.id, newId);
    final now = DateTime.now();
    final duplicated = WardProject.fromJsonString(rewrittenJson).copyWith(
      id: newId,
      name: '${existing.name} ($copySuffix)',
      createdAt: now,
      updatedAt: now,
      syncVersion: 1,
      syncStatus: SyncStatus.local,
    );
    await saveProject(duplicated);
    return duplicated;
  }

  Future<void> deleteProject(String id) async {
    await _db.deleteProjectRow(id);
    await _fileStore.deleteProjectFiles(id);
  }
}
