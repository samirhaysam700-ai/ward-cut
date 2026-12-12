import 'package:flutter_test/flutter_test.dart';
import 'package:ward_cut/features/settings/data/http_update_repository.dart';
import 'package:ward_cut/features/settings/domain/app_update_info.dart';

void main() {
  group('UpdateVersionPolicy', () {
    test('compares versions strictly by integer versionCode', () {
      expect(
        UpdateVersionPolicy.isNewerVersion(
          installedVersionCode: 5,
          availableVersionCode: 6,
        ),
        isTrue,
      );
      expect(
        UpdateVersionPolicy.isNewerVersion(
          installedVersionCode: 6,
          availableVersionCode: 6,
        ),
        isFalse,
      );
      expect(
        UpdateVersionPolicy.isNewerVersion(
          installedVersionCode: 10,
          availableVersionCode: 6,
        ),
        isFalse,
      );
    });
  });

  group('HttpUpdateRepository.parseUpdatePayload', () {
    test('parses standard release manifest and extracts integer versionCode', () {
      final info = HttpUpdateRepository.parseUpdatePayload({
        'tag_name': 'v1.0.0+6',
        'body': 'تحسينات في الأداء وإضافة فحص التحديثات',
        'assets': [
          {
            'name': 'ward-cut-v1.0.0+6.apk',
            'size': 52428800,
            'browser_download_url': 'https://example.com/ward-cut-v1.0.0+6.apk',
          },
        ],
      });

      expect(info, isNotNull);
      expect(info!.versionName, '1.0.0');
      expect(info.versionCode, 6);
      expect(info.fileName, 'ward-cut-v1.0.0+6.apk');
      expect(info.fileSizeBytes, 52428800);
      expect(info.releaseNotes, 'تحسينات في الأداء وإضافة فحص التحديثات');
    });

    test('parses custom server JSON format seamlessly', () {
      final info = HttpUpdateRepository.parseUpdatePayload({
        'versionName': '1.2.0',
        'versionCode': 12,
        'releaseNotes': 'مزايا جديدة للمونتاج',
        'downloadUrl': 'https://updates.wardcut.app/ward-cut-12.apk',
        'fileName': 'ward-cut-12.apk',
        'fileSizeBytes': 40000000,
      });

      expect(info, isNotNull);
      expect(info!.versionName, '1.2.0');
      expect(info.versionCode, 12);
      expect(info.downloadUrl, 'https://updates.wardcut.app/ward-cut-12.apk');
    });

    test('returns null when tag lacks numeric versionCode', () {
      final info = HttpUpdateRepository.parseUpdatePayload({
        'tag_name': 'v1.0.0',
        'assets': [
          {
            'name': 'ward-cut.apk',
            'browser_download_url': 'https://example.com/ward-cut.apk',
          },
        ],
      });

      expect(info, isNull);
    });
  });
}
