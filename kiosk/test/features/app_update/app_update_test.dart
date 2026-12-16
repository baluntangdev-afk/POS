import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/features/app_update/app_update.dart';

void main() {
  const manifest = {
    'version_code': 10106,
    'version_name': '1.1.6',
    'apk_url': 'https://example.com/pos/POSKiosk-1.1.6.apk',
    'apk_sha256': 'ABC123',
    'windows_url': 'https://example.com/pos/POSKiosk-Setup-1.1.6.exe',
    'notes': 'Split payment',
  };

  test('android offer uses the apk url when the manifest is newer', () {
    final offer = parseAppUpdate(manifest, currentCode: 10105, platform: UpdatePlatform.android);
    expect(offer, isNotNull);
    expect(offer!.versionName, '1.1.6');
    expect(offer.url, 'https://example.com/pos/POSKiosk-1.1.6.apk');
    expect(offer.sha256, 'abc123');
    expect(offer.notes, 'Split payment');
  });

  test('windows offer uses the installer url', () {
    final offer = parseAppUpdate(manifest, currentCode: 10105, platform: UpdatePlatform.windows);
    expect(offer?.url, 'https://example.com/pos/POSKiosk-Setup-1.1.6.exe');
    expect(offer?.sha256, isNull);
  });

  test('same or older version code is not offered', () {
    expect(parseAppUpdate(manifest, currentCode: 10106, platform: UpdatePlatform.android), isNull);
    expect(parseAppUpdate(manifest, currentCode: 20000, platform: UpdatePlatform.android), isNull);
  });

  test('missing platform url or bad data is not offered', () {
    expect(
      parseAppUpdate(
        {'version_code': 5, 'apk_url': 'https://x/a.apk'},
        currentCode: 1,
        platform: UpdatePlatform.windows,
      ),
      isNull,
    );
    expect(parseAppUpdate('nope', currentCode: 1, platform: UpdatePlatform.android), isNull);
    expect(parseAppUpdate({'apk_url': 'x'}, currentCode: 1, platform: UpdatePlatform.android), isNull);
  });

  test('version code may arrive as a string', () {
    final offer = parseAppUpdate(
      {'version_code': '7', 'apk_url': 'https://x/a.apk'},
      currentCode: 3,
      platform: UpdatePlatform.android,
    );
    expect(offer?.versionCode, 7);
    expect(offer?.versionName, '7');
  });
}
