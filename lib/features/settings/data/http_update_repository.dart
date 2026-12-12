import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/app_update_info.dart';
import '../domain/update_repository.dart';
import 'update_source_config.dart';

class HttpUpdateRepository implements UpdateRepository {
  static const _installerChannel = MethodChannel('com.wardcut.editor/updater');

  http.Client? _activeDownloadClient;
  bool _downloadCancelled = false;

  @override
  Future<InstalledAppVersion> getInstalledVersion() async {
    final info = await PackageInfo.fromPlatform();
    final code = int.tryParse(info.buildNumber) ?? 1;
    return InstalledAppVersion(
      versionName: info.version,
      versionCode: code,
    );
  }

  @override
  Future<AppUpdateInfo?> fetchLatestUpdate() async {
    final uri = Uri.parse(UpdateSourceConfig.latestUpdateEndpoint);
    try {
      final response = await http.get(
        uri,
        headers: const {
          'Accept': 'application/json',
          'User-Agent': 'WardCut-Android',
        },
      ).timeout(UpdateSourceConfig.requestTimeout);

      if (response.statusCode == 404) {
        return null;
      }
      if (response.statusCode != 200) {
        throw const UpdateCheckException();
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const UpdateCheckException();
      }

      return parseUpdatePayload(decoded);
    } on UpdateCheckException {
      rethrow;
    } catch (_) {
      throw const UpdateCheckException();
    }
  }

  /// Parses the remote manifest into a provider-agnostic [AppUpdateInfo].
  /// Supports both custom server JSON (`versionCode`, `versionName`, `downloadUrl`)
  /// and standard release manifest payloads.
  static AppUpdateInfo? parseUpdatePayload(Map<String, dynamic> json) {
    // 1. Custom JSON format support (if switched to a custom server later)
    if (json['versionCode'] is int && json['downloadUrl'] is String) {
      final downloadUrl = (json['downloadUrl'] as String).trim();
      if (downloadUrl.isEmpty) return null;
      return AppUpdateInfo(
        versionName: (json['versionName'] as String?)?.trim() ?? '1.0.0',
        versionCode: json['versionCode'] as int,
        releaseNotes: (json['releaseNotes'] as String?)?.trim() ?? '',
        downloadUrl: downloadUrl,
        fileName: (json['fileName'] as String?)?.trim() ?? 'ward-cut-update.apk',
        fileSizeBytes: (json['fileSizeBytes'] as int?) ?? 0,
      );
    }

    // 2. Standard release manifest format
    final tag = (json['tag_name'] as String?)?.trim() ?? '';
    final parsed = _extractVersionFromTag(tag);
    if (parsed == null) return null;

    final assets = (json['assets'] as List?) ?? const [];
    Map<String, dynamic>? apkAsset;
    for (final raw in assets) {
      if (raw is Map) {
        final asset = Map<String, dynamic>.from(raw);
        final name = (asset['name'] as String?) ?? '';
        if (name.toLowerCase().endsWith('.apk')) {
          apkAsset = asset;
          break;
        }
      }
    }
    if (apkAsset == null) return null;

    final url = (apkAsset['browser_download_url'] as String?)?.trim() ?? '';
    if (url.isEmpty) return null;

    return AppUpdateInfo(
      versionName: parsed.$1,
      versionCode: parsed.$2,
      releaseNotes: (json['body'] as String?)?.trim() ?? '',
      downloadUrl: url,
      fileName: (apkAsset['name'] as String?) ?? 'ward-cut-update.apk',
      fileSizeBytes: (apkAsset['size'] as int?) ?? 0,
    );
  }

  /// Extracts `(versionName, versionCode)` from tags like `v1.0.0+6`.
  static (String, int)? _extractVersionFromTag(String tag) {
    final cleaned = tag.trim().replaceFirst(RegExp(r'^[vV]'), '');
    if (cleaned.isEmpty) return null;

    final plusParts = cleaned.split('+');
    if (plusParts.length < 2) return null;

    final versionName = plusParts.first.trim();
    final versionCode =
        int.tryParse(plusParts[1].replaceAll(RegExp(r'[^0-9]'), ''));
    if (versionName.isEmpty || versionCode == null) return null;

    return (versionName, versionCode);
  }

  @override
  Future<String> downloadUpdatePackage({
    required AppUpdateInfo update,
    required void Function(int receivedBytes, int totalBytes) onProgress,
  }) async {
    _downloadCancelled = false;
    final cacheDir = await getTemporaryDirectory();
    final updatesDir = Directory(p.join(cacheDir.path, 'updates'));
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }

    final safeName =
        update.fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final targetPath = p.join(updatesDir.path, safeName);
    final file = File(targetPath);

    final client = http.Client();
    _activeDownloadClient = client;
    IOSink? sink;

    try {
      final request = http.Request('GET', Uri.parse(update.downloadUrl));
      request.headers['User-Agent'] = 'WardCut-Android';

      final response = await client.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const UpdateDownloadException();
      }

      final total = (response.contentLength != null && response.contentLength! > 0)
          ? response.contentLength!
          : update.fileSizeBytes;
      var received = 0;
      sink = file.openWrite();

      await for (final chunk in response.stream) {
        if (_downloadCancelled) {
          throw const UpdateCancelledException();
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, total);
      }

      if (_downloadCancelled) {
        throw const UpdateCancelledException();
      }

      await sink.flush();
      await sink.close();
      sink = null;
      return targetPath;
    } on UpdateCancelledException {
      await sink?.close();
      if (await file.exists()) await file.delete();
      rethrow;
    } catch (_) {
      await sink?.close();
      if (await file.exists()) await file.delete();
      if (_downloadCancelled) {
        throw const UpdateCancelledException();
      }
      throw const UpdateDownloadException();
    } finally {
      if (_activeDownloadClient == client) {
        _activeDownloadClient = null;
      }
      client.close();
    }
  }

  @override
  void cancelDownload() {
    _downloadCancelled = true;
    _activeDownloadClient?.close();
    _activeDownloadClient = null;
  }

  @override
  Future<ApkInstallResult> installUpdatePackage(String apkFilePath) async {
    final status = await _installerChannel.invokeMethod<String>(
      'installApk',
      {'path': apkFilePath},
    );
    if (status == 'NEED_PERMISSION') {
      return ApkInstallResult.needPermission;
    }
    return ApkInstallResult.launched;
  }
}
