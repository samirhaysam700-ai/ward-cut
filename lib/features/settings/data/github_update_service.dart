import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/github_release.dart';

class UpdateSettingsConfig {
  const UpdateSettingsConfig({
    this.repo = defaultRepo,
    this.token = '',
    this.autoCheck = true,
  });

  static const String defaultRepo = 'samirhaysam700-ai/ward-cut';

  final String repo;
  final String token;
  final bool autoCheck;

  UpdateSettingsConfig copyWith({
    String? repo,
    String? token,
    bool? autoCheck,
  }) {
    return UpdateSettingsConfig(
      repo: repo ?? this.repo,
      token: token ?? this.token,
      autoCheck: autoCheck ?? this.autoCheck,
    );
  }
}

class AppVersionInfo {
  const AppVersionInfo({
    required this.version,
    required this.buildNumber,
  });

  final String version;
  final int buildNumber;

  String get display => 'v$version+$buildNumber';
}

enum ApkInstallLaunchResult {
  launched,
  needPermission,
}

class GitHubReleaseNotFoundException implements Exception {
  const GitHubReleaseNotFoundException();
}

class GitHubUpdateService {
  static const _channel = MethodChannel('com.wardcut.editor/updater');
  static const _kRepoKey = 'ward_cut_github_repo';
  static const _kTokenKey = 'ward_cut_github_token';
  static const _kAutoCheckKey = 'ward_cut_auto_check_updates';

  Future<AppVersionInfo> getInstalledVersion() async {
    final info = await PackageInfo.fromPlatform();
    final build = int.tryParse(info.buildNumber) ?? 1;
    return AppVersionInfo(version: info.version, buildNumber: build);
  }

  Future<UpdateSettingsConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    return UpdateSettingsConfig(
      repo: prefs.getString(_kRepoKey) ?? UpdateSettingsConfig.defaultRepo,
      token: prefs.getString(_kTokenKey) ?? '',
      autoCheck: prefs.getBool(_kAutoCheckKey) ?? true,
    );
  }

  Future<void> saveConfig(UpdateSettingsConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    final cleanRepo = config.repo.trim().isEmpty
        ? UpdateSettingsConfig.defaultRepo
        : config.repo.trim();
    await prefs.setString(_kRepoKey, cleanRepo);
    await prefs.setString(_kTokenKey, config.token.trim());
    await prefs.setBool(_kAutoCheckKey, config.autoCheck);
  }

  Future<GitHubRelease> fetchLatestRelease({
    required String repo,
    String token = '',
  }) async {
    final uri = Uri.parse('https://api.github.com/repos/$repo/releases/latest');
    final headers = <String, String>{
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'WardCut-Android',
    };
    if (token.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${token.trim()}';
    }

    final response =
        await http.get(uri, headers: headers).timeout(const Duration(seconds: 20));

    if (response.statusCode == 404) {
      throw const GitHubReleaseNotFoundException();
    }
    if (response.statusCode != 200) {
      throw HttpException(
        'GitHub API returned ${response.statusCode}',
        uri: uri,
      );
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final release = GitHubRelease.fromGitHubJson(decoded);
    if (release == null) {
      throw const GitHubReleaseNotFoundException();
    }
    return release;
  }

  /// Streams the APK directly to disk without holding it in memory.
  Future<String> downloadReleaseApk({
    required GitHubRelease release,
    String token = '',
    required void Function(int receivedBytes, int totalBytes) onProgress,
  }) async {
    final cacheDir = await getTemporaryDirectory();
    final updatesDir = Directory(p.join(cacheDir.path, 'updates'));
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }
    final safeName = release.apkAssetName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final targetPath = p.join(updatesDir.path, safeName);
    final file = File(targetPath);

    final useApiAsset = token.trim().isNotEmpty && release.apkApiAssetUrl.isNotEmpty;
    final downloadUri = Uri.parse(
      useApiAsset ? release.apkApiAssetUrl : release.apkBrowserDownloadUrl,
    );

    final client = http.Client();
    IOSink? sink;
    try {
      final request = http.Request('GET', downloadUri);
      request.headers['User-Agent'] = 'WardCut-Android';
      if (useApiAsset) {
        request.headers['Authorization'] = 'Bearer ${token.trim()}';
        request.headers['Accept'] = 'application/octet-stream';
      }

      final response = await client.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'APK download failed (${response.statusCode})',
          uri: downloadUri,
        );
      }

      final total = response.contentLength ?? release.apkSizeBytes;
      var received = 0;
      sink = file.openWrite();

      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      return targetPath;
    } catch (e) {
      await sink?.close();
      if (await file.exists()) {
        await file.delete();
      }
      rethrow;
    } finally {
      client.close();
    }
  }

  Future<ApkInstallLaunchResult> installDownloadedApk(String apkPath) async {
    final status = await _channel.invokeMethod<String>(
      'installApk',
      {'path': apkPath},
    );
    if (status == 'NEED_PERMISSION') {
      return ApkInstallLaunchResult.needPermission;
    }
    return ApkInstallLaunchResult.launched;
  }
}
