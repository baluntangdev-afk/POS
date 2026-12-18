/// Where the app looks for a newer release. A public JSON file with no
/// secrets:
/// `{ "version_code": 10, "version_name": "1.6.0", "apk_url": "...",
///    "apk_sha256": "...", "notes": "..." }`
///
/// Override at build time with `--dart-define=UPDATE_MANIFEST_URL=...`
/// (an empty value turns the update check off).
const kUpdateManifestUrl = String.fromEnvironment(
  'UPDATE_MANIFEST_URL',
  defaultValue:
      'https://pos-kiosk-updates-138798371201.s3.ap-southeast-1.amazonaws.com/mobile-pos/pos-mobile.json',
);
