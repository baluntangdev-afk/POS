import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('v20 database upgrades to v21 with shift drawer columns', () async {
    final file = File('${Directory.systemTemp.path}/v21_upgrade_${DateTime.now().microsecondsSinceEpoch}.db');
    var db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();

    final raw = sqlite3.open(file.path);
    for (final t in ['x_readings', 'daily_reports']) {
      raw.execute('ALTER TABLE $t DROP COLUMN shift_cash_sales');
      raw.execute('ALTER TABLE $t DROP COLUMN cash_refunds');
    }
    raw.execute('PRAGMA user_version = 20');
    raw.dispose();

    db = AppDatabase(NativeDatabase(file));
    for (final t in ['x_readings', 'daily_reports']) {
      final cols = (await db.customSelect('PRAGMA table_info($t)').get())
          .map((r) => r.read<String>('name'))
          .toSet();
      expect(cols, containsAll(['starting_cash', 'shift_cash_sales', 'cash_refunds']));
    }
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), greaterThanOrEqualTo(21));
    await db.close();
    file.deleteSync();
  });
}
