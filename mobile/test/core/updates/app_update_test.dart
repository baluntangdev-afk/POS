import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/updates/app_update.dart';

void main() {
  group('appUpdateManifestUrl', () {
    test('turns an API base into /mobile/pos-mobile.json', () {
      expect(
        appUpdateManifestUrl('https://example.com/api'),
        'https://example.com/mobile/pos-mobile.json',
      );
    });

    test('keeps a URL that already points at a json file', () {
      expect(
        appUpdateManifestUrl('https://example.com/mobile/pos-mobile.json'),
        'https://example.com/mobile/pos-mobile.json',
      );
    });

    test('returns null for blank or invalid input', () {
      expect(appUpdateManifestUrl(''), isNull);
      expect(appUpdateManifestUrl('not-a-url'), isNull);
    });
  });

  group('parseAppUpdate', () {
    test('returns null when the published code is not newer', () {
      expect(
        parseAppUpdate(
          {'version_code': 2, 'version_name': '1.0.0', 'apk_url': 'https://x/a.apk'},
          currentCode: 2,
        ),
        isNull,
      );
    });

    test('returns an offer when the published code is newer', () {
      final offer = parseAppUpdate(
        {
          'version_code': 3,
          'version_name': '1.2.0',
          'apk_url': 'https://x/a.apk',
          'apk_sha256': 'ABC',
          'notes': 'fixes',
        },
        currentCode: 2,
      );
      expect(offer, isNotNull);
      expect(offer!.versionCode, 3);
      expect(offer.versionName, '1.2.0');
      expect(offer.apkUrl, 'https://x/a.apk');
      expect(offer.sha256, 'abc');
      expect(offer.notes, 'fixes');
    });
  });
}
