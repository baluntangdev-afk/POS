import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('v21 database upgrades to v22 with the online orders column on X and Z readings', () async {
    final file = File('${Directory.systemTemp.path}/v22_upgrade_${DateTime.now().microsecondsSinceEpoch}.db');
    var db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();

    final raw = sqlite3.open(file.path);
    for (final t in ['x_readings', 'z_readings']) {
      raw.execute('ALTER TABLE $t DROP COLUMN online_orders_json');
    }
    raw.execute('PRAGMA user_version = 21');
    raw.dispose();

    db = AppDatabase(NativeDatabase(file));
    for (final t in ['x_readings', 'z_readings']) {
      final cols = (await db.customSelect('PRAGMA table_info($t)').get())
          .map((r) => r.read<String>('name'))
          .toSet();
      expect(cols, contains('online_orders_json'));
    }
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 22);
    await db.close();
    file.deleteSync();
  });
}
