// SPDX-FileCopyrightText: 2026 Délia Cheminot <delia@cheminot.net>
// SPDX-FileContributor: Lesley Caramella "vani11agirl"
//
// SPDX-License-Identifier: AGPL-3.0-only AND LicenseRef-Proxy AND LicenseRef-Digital-storefront-exception-1.2

import 'package:flutter_test/flutter_test.dart';
import 'package:mona/data/model/date.dart';
import 'package:mona/services/db/historical_schemas.dart';
import 'package:mona/services/db/upgrade/v25.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest.dart' as tzdata;

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  tzdata.initializeTimeZones();

  group('DbUpgradeV25', () {
    late Database db;

    setUp(() async {
      db = await openDatabase(inMemoryDatabasePath, version: 24);
      for (final stmt in historicalSchemaFor(24)) {
        await db.execute(stmt);
      }
    });

    tearDown(() async {
      await db.close();
    });

    Future<int> insertIntake({
      String? scheduledTime,
      String? takenDateTime,
      String? takenTimeZone,
    }) async {
      return db.insert('medication_intakes', {
        'scheduledTime': scheduledTime,
        'takenDateTime': takenDateTime,
        'takenTimeZone': takenTimeZone,
        'takenDose': '{"value":"2","unit":"mg"}',
        'molecule': 'estradiol',
        'administrationRoute': 'oral',
        'consumableSupplyItemIds': '[]',
        'placements': '[]',
        'dosingBasis': 'mass',
      });
    }

    Future<Map<String, Object?>> readIntake(int id) async {
      final rows = await db.query(
        'medication_intakes',
        where: 'id = ?',
        whereArgs: [id],
      );
      return rows.single;
    }

    test('backfills scheduledDate with the correct timezone', () async {
      final id = await insertIntake(
        scheduledTime: '22:00',
        takenDateTime: '2025-09-14T06:30:00.000Z',
        takenTimeZone: 'America/New_York',
      );

      await DbUpgradeV25().upgrade(db, 24, 25);

      expect((await readIntake(id))['scheduledDate'],
          Date(year: 2025, month: 9, day: 13).toString());
    });

    test('leaves scheduledDate null when no slot was claimed', () async {
      final id = await insertIntake(
        takenDateTime: '2025-09-13T14:30:00.000Z',
        takenTimeZone: 'Etc/UTC',
      );

      await DbUpgradeV25().upgrade(db, 24, 25);

      expect((await readIntake(id))['scheduledDate'], isNull);
    });

    test('preserves the row id and other columns', () async {
      final id = await insertIntake(
        scheduledTime: '9:00',
        takenDateTime: '2025-09-13T14:30:00.000Z',
        takenTimeZone: 'Etc/UTC',
      );

      await DbUpgradeV25().upgrade(db, 24, 25);

      final row = await readIntake(id);
      expect(row['scheduledTime'], '9:00');
      expect(row['takenDateTime'], '2025-09-13T14:30:00.000Z');
      expect(row['takenTimeZone'], 'Etc/UTC');
      expect(row['takenDose'], '{"value":"2","unit":"mg"}');
    });
  });

  test('migrated table has the new shape (scheduledDate column added)',
      () async {
    final db = await openDatabase(inMemoryDatabasePath, version: 24);
    for (final stmt in historicalSchemaFor(24)) {
      await db.execute(stmt);
    }

    await DbUpgradeV25().upgrade(db, 24, 25);

    final columns = await db.rawQuery('PRAGMA table_info(medication_intakes)');
    final columnNames = columns.map((c) => c['name']).toList();
    expect(columnNames, contains('scheduledDate'));
  });
}
