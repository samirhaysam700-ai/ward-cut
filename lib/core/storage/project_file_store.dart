import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class ProjectFileStore {
  Future<Directory> _projectsRoot() async {
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory(p.join(docs.path, 'ward_cut_projects'));
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    return root;
  }

  Future<Directory> projectDir(String projectId) async {
    final root = await _projectsRoot();
    final dir = Directory(p.join(root.path, projectId));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> mediaDir(String projectId) async {
    final base = await projectDir(projectId);
    final dir = Directory(p.join(base.path, 'media'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> proxyDir(String projectId) async {
    final base = await projectDir(projectId);
    final dir = Directory(p.join(base.path, 'proxies'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> thumbnailDir(String projectId) async {
    final base = await projectDir(projectId);
    final dir = Directory(p.join(base.path, 'thumbnails'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> exportDir(String projectId) async {
    final base = await projectDir(projectId);
    final dir = Directory(p.join(base.path, 'exports'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copies imported media using buffered file streams so large videos are
  /// never loaded into memory.
  Future<String> copyMediaIntoProject({
    required String projectId,
    required String sourcePath,
    required String clipId,
  }) async {
    final targetDir = await mediaDir(projectId);
    final ext = p.extension(sourcePath).isNotEmpty ? p.extension(sourcePath) : '.mp4';
    final destPath = p.join(targetDir.path, '$clipId$ext');
    final sourceFile = File(sourcePath);
    if (p.equals(sourceFile.path, destPath)) {
      return destPath;
    }
    final sink = File(destPath).openWrite();
    try {
      await sink.addStream(sourceFile.openRead());
      await sink.flush();
    } finally {
      await sink.close();
    }
    return destPath;
  }

  Future<void> deleteProjectFiles(String projectId) async {
    final root = await _projectsRoot();
    final dir = Directory(p.join(root.path, projectId));
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  Future<void> copyProjectDirectory({
    required String fromProjectId,
    required String toProjectId,
  }) async {
    final src = await projectDir(fromProjectId);
    final dst = await projectDir(toProjectId);
    await _copyDirRecursive(src, dst);
  }

  Future<void> _copyDirRecursive(Directory src, Directory dst) async {
    if (!await src.exists()) return;
    if (!await dst.exists()) {
      await dst.create(recursive: true);
    }
    await for (final entity in src.list(followLinks: false)) {
      final targetPath = p.join(dst.path, p.basename(entity.path));
      if (entity is Directory) {
        await _copyDirRecursive(entity, Directory(targetPath));
      } else if (entity is File) {
        final sink = File(targetPath).openWrite();
        try {
          await sink.addStream(entity.openRead());
          await sink.flush();
        } finally {
          await sink.close();
        }
      }
    }
  }
}
