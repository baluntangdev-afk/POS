import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/config/environment/server_address.dart';

void main() {
  group('normalizeServerAddress', () {
    test('adds http:// and keeps the port', () {
      expect(normalizeServerAddress('192.168.1.10:3100'), 'http://192.168.1.10:3100');
    });

    test('trims spaces and drops path and trailing slash', () {
      expect(
        normalizeServerAddress('  http://pos-pc:3100/api/v1/  '),
        'http://pos-pc:3100',
      );
    });

    test('keeps https', () {
      expect(normalizeServerAddress('https://pos.example.com'), 'https://pos.example.com');
    });

    test('rejects empty, wrong scheme and bad ports', () {
      expect(normalizeServerAddress(''), isNull);
      expect(normalizeServerAddress('   '), isNull);
      expect(normalizeServerAddress('ftp://192.168.1.10'), isNull);
      expect(normalizeServerAddress('http://192.168.1.10:99999'), isNull);
      expect(normalizeServerAddress('http://'), isNull);
    });
  });
}
