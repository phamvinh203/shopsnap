import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shopsnap/core/network/api_client.dart';
import 'package:shopsnap/database/daos/item_dao.dart';
import 'package:shopsnap/database/daos/sync_queue_dao.dart';
import 'package:shopsnap/models/item_model.dart';
import 'package:shopsnap/models/sync_models.dart';
import 'package:shopsnap/services/sync_api_service.dart';
import 'package:shopsnap/services/sync_engine.dart';
import 'package:sqflite/sqflite.dart';

/// SyncEngine — tầng PULL & conflict cho 2 entity mới mở khoá sync theo
/// `api-spec-v2.md` §3: `recurring_expenses` (M-2) và `shopping_list` (F-#6).
///
/// Invariant:
/// 1. Pull INSERT/UPDATE → ghi local qua `upsertSynced` (ConflictAlgorithm
///    .replace), LWW theo `updated_at`: local mới hơn hoặc bằng → bỏ qua.
/// 2. Pull DELETE → hard delete local (idempotent khi row không có).
/// 3. Payload lỗi/không parse được → bỏ qua change đó, sync KHÔNG vỡ.
/// 4. Có thay đổi recurring → `onRecurringEntriesChanged` gọi đúng 1 lần
///    (wire rearmAll — AC 4.11); shopping list KHÔNG gọi callback này.
class MockDatabase extends Mock implements Database {}
class MockSyncQueueDao extends Mock implements SyncQueueDao {}
class MockItemDao extends Mock implements ItemDao {}

http.Response okJson(dynamic data, {int status = 200}) =>
    http.Response(jsonEncode({'success': true, 'data': data}), status,
        headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    registerFallbackValue(<String, Object?>{});
    registerFallbackValue(<Object?>[]);
    registerFallbackValue(<String>[]);
    registerFallbackValue(ConflictAlgorithm.replace);
    registerFallbackValue(const SyncPushDto(changes: []));
    registerFallbackValue(const ItemModel(
      id: 'fallback',
      name: 'fallback',
      price: 0,
      categoryId: 'cat_other',
      categoryName: 'Khác',
      categoryIcon: '📦',
      categoryColor: '#DDA0DD',
      createdAt: 0,
      updatedAt: 0,
    ));
  });

  Map<String, dynamic> recurringRow({int updatedAt = 1726000000000}) => {
        'id': 're-1',
        'name': 'Netflix',
        'match_key': 'netflix',
        'amount': 200000,
        'period': 'monthly',
        'due_day': 5,
        'is_active': 1,
        'remind_days_before': 1,
        'last_reminder_cycle': null,
        'server_id': null,
        'created_at': 1000,
        'updated_at': updatedAt,
      };

  Map<String, dynamic> shoppingRow({int updatedAt = 1726000000000}) => {
        'id': 'sl-1',
        'name': 'Sữa',
        'barcode': null,
        'checked': 0,
        'watched': 0,
        'quantity': null,
        'expected_price': null,
        'category_id': null,
        'last_alert_price': null,
        'has_unseen_alert': 0,
        'created_at': 1000,
        'updated_at': updatedAt,
      };

  group('Pull recurring_expenses', () {
    test('INSERT → upsertSynced replace + rearm callback đúng 1 lần', () async {
      final rearmCalls = <int>[];
      final (engine, db) = buildPullEngine(
        changes: [
          {
            'clientId': 're-1',
            'table': 'recurring_expenses',
            'operation': 'INSERT',
            'payload': jsonEncode(recurringRow()),
            'updatedAt': 1726000000000,
          },
        ],
        onRecurring: () async => rearmCalls.add(rearmCalls.length),
      );

      final result = await engine.sync();

      expect(result.isSuccess, isTrue);
      expect(result.pulledCount, 1);
      final captured = verify(() => db.insert('recurring_expenses', captureAny(),
              nullColumnHack: any(named: 'nullColumnHack'),
              conflictAlgorithm: captureAny(named: 'conflictAlgorithm')))
          .captured;
      expect((captured[0] as Map<String, dynamic>)['id'], 're-1');
      expect((captured[0] as Map<String, dynamic>)['amount'], 200000);
      expect(captured[1], ConflictAlgorithm.replace);
      expect(rearmCalls, [0]);
    });

    test('LWW: local updated_at mới hơn change → bỏ qua, không ghi, không rearm',
        () async {
      final rearmCalls = <int>[];
      final (engine, db) = buildPullEngine(
        changes: [
          {
            'clientId': 're-1',
            'table': 'recurring_expenses',
            'operation': 'UPDATE',
            'payload': jsonEncode(recurringRow(updatedAt: 1726000000000)),
            'updatedAt': 1726000000000,
          },
        ],
        localRows: [recurringRow(updatedAt: 9999999999999)],
        onRecurring: () async => rearmCalls.add(rearmCalls.length),
      );

      final result = await engine.sync();

      expect(result.isSuccess, isTrue);
      expect(result.pulledCount, 0);
      verifyNever(() => db.insert(any(), any(),
          nullColumnHack: any(named: 'nullColumnHack'),
          conflictAlgorithm: any(named: 'conflictAlgorithm')));
      expect(rearmCalls, isEmpty);
    });

    test('LWW: change mới hơn local → ghi đè', () async {
      final (engine, db) = buildPullEngine(
        changes: [
          {
            'clientId': 're-1',
            'table': 'recurring_expenses',
            'operation': 'UPDATE',
            'payload': jsonEncode(recurringRow(updatedAt: 9999999999999)),
            'updatedAt': 9999999999999,
          },
        ],
        localRows: [recurringRow(updatedAt: 1000)],
      );

      final result = await engine.sync();

      expect(result.pulledCount, 1);
      final captured = verify(() => db.insert('recurring_expenses', captureAny(),
              nullColumnHack: any(named: 'nullColumnHack'),
              conflictAlgorithm: captureAny(named: 'conflictAlgorithm')))
          .captured;
      expect((captured[0] as Map<String, dynamic>)['updated_at'], 9999999999999);
    });

    test('DELETE → hard delete local (row cũ cũng được, idempotent)', () async {
      final (engine, db) = buildPullEngine(
        changes: [
          {
            'clientId': 're-1',
            'table': 'recurring_expenses',
            'operation': 'DELETE',
            'payload': '{}',
            'updatedAt': 1726000000000,
          },
        ],
      );

      final result = await engine.sync();

      expect(result.pulledCount, 1);
      final args = verify(() => db.delete('recurring_expenses',
              where: captureAny(named: 'where'),
              whereArgs: captureAny(named: 'whereArgs')))
          .captured;
      expect(args[0], 'id = ?');
      expect(args[1], ['re-1']);
    });

    test('payload hỏng (thiếu field bắt buộc) → bỏ qua, sync vẫn thành công',
        () async {
      final (engine, db) = buildPullEngine(
        changes: [
          {
            'clientId': 're-bad',
            'table': 'recurring_expenses',
            'operation': 'INSERT',
            'payload': jsonEncode({'id': 're-bad', 'name': 'Gãy'}), // thiếu amount/due_day…
            'updatedAt': 1726000000000,
          },
        ],
      );

      final result = await engine.sync();

      expect(result.isSuccess, isTrue);
      expect(result.pulledCount, 0);
      verifyNever(() => db.insert(any(), any(),
          nullColumnHack: any(named: 'nullColumnHack'),
          conflictAlgorithm: any(named: 'conflictAlgorithm')));
    });
  });

  group('Pull shopping_list', () {
    test('INSERT → upsertSynced replace, KHÔNG rearm callback', () async {
      final rearmCalls = <int>[];
      final (engine, db) = buildPullEngine(
        changes: [
          {
            'clientId': 'sl-1',
            'table': 'shopping_list',
            'operation': 'INSERT',
            'payload': jsonEncode(shoppingRow()),
            'updatedAt': 1726000000000,
          },
        ],
        onRecurring: () async => rearmCalls.add(rearmCalls.length),
      );

      final result = await engine.sync();

      expect(result.isSuccess, isTrue);
      expect(result.pulledCount, 1);
      final captured = verify(() => db.insert('shopping_list_items', captureAny(),
              nullColumnHack: any(named: 'nullColumnHack'),
              conflictAlgorithm: captureAny(named: 'conflictAlgorithm')))
          .captured;
      expect((captured[0] as Map<String, dynamic>)['id'], 'sl-1');
      expect(captured[1], ConflictAlgorithm.replace);
      expect(rearmCalls, isEmpty); // shopping list không đụng recurring reminder
    });

    test('LWW: local mới hơn → bỏ qua; change DELETE → hard delete', () async {
      final (engine, db) = buildPullEngine(
        changes: [
          {
            'clientId': 'sl-1',
            'table': 'shopping_list',
            'operation': 'UPDATE',
            'payload': jsonEncode(shoppingRow(updatedAt: 1726000000000)),
            'updatedAt': 1726000000000,
          },
          {
            'clientId': 'sl-2',
            'table': 'shopping_list',
            'operation': 'DELETE',
            'payload': '{"id":"sl-2"}',
            'updatedAt': 1726000001000,
          },
        ],
        localRows: [shoppingRow(updatedAt: 9999999999999)],
      );

      final result = await engine.sync();

      // sl-1 bị local thắng → chỉ sl-2 (DELETE) được áp.
      expect(result.pulledCount, 1);
      verify(() => db.delete('shopping_list_items',
          where: any(named: 'where'), whereArgs: any(named: 'whereArgs')))
          .called(1);
      verifyNever(() => db.insert('shopping_list_items', any(),
          nullColumnHack: any(named: 'nullColumnHack'),
          conflictAlgorithm: any(named: 'conflictAlgorithm')));
    });
  });
}

/// Dựng SyncEngine pull-only: queue rỗng, pull trả [changes]; stub query trả
/// [localRows] (tìmById cho LWW), db.insert/delete là Mock để verify.
(SyncEngine, MockDatabase) buildPullEngine({
  required List<Map<String, dynamic>> changes,
  List<Map<String, dynamic>> localRows = const [],
  Future<void> Function()? onRecurring,
}) {
  final db = MockDatabase();
  final queueDao = MockSyncQueueDao();
  final itemDao = MockItemDao();
  final rearmCalls = <int>[];

  when(() => queueDao.getPending(limit: any(named: 'limit')))
      .thenAnswer((_) async => []);
  when(() => queueDao.getLastSyncedAt()).thenAnswer((_) async => 1000);
  when(() => queueDao.cleanOldSynced()).thenAnswer((_) async => 0);
  when(() => queueDao.setLastSyncedAt(any())).thenAnswer((_) async {});
  when(() => itemDao.upsertSynced(any())).thenAnswer((_) async {});
  when(() => db.insert(any(), any(),
      nullColumnHack: any(named: 'nullColumnHack'),
      conflictAlgorithm: any(named: 'conflictAlgorithm')))
      .thenAnswer((_) async => 1);
  when(() => db.delete(any(),
      where: any(named: 'where'),
      whereArgs: any(named: 'whereArgs'))).thenAnswer((_) async => 1);
  when(() => db.update(any(), any(),
      where: any(named: 'where'),
      whereArgs: any(named: 'whereArgs'),
      conflictAlgorithm: any(named: 'conflictAlgorithm')))
      .thenAnswer((_) async => 1);
  when(() => db.query(any(),
      distinct: any(named: 'distinct'),
      columns: any(named: 'columns'),
      where: any(named: 'where'),
      whereArgs: any(named: 'whereArgs'),
      groupBy: any(named: 'groupBy'),
      having: any(named: 'having'),
      orderBy: any(named: 'orderBy'),
      limit: any(named: 'limit'),
      offset: any(named: 'offset'))).thenAnswer((inv) {
    // Mô phỏng tìmById: chỉ trả row nào khớp whereArgs id — để test LWW
    // phân biệt đúng bản ghi local của từng change.
    final where = inv.namedArguments[#where] as String?;
    final args = inv.namedArguments[#whereArgs] as List?;
    if (where == null || !where.contains('id = ?') || args == null || args.isEmpty) {
      return Future.value(localRows);
    }
    final id = args.first;
    return Future.value(
        localRows.where((r) => r['id'] == id).toList());
  });

  final apiService = SyncApiService(ApiClient(
    client: MockClient((req) async {
      if (req.url.path.endsWith('/sync/pull')) {
        return okJson({
          'changes': changes,
          'serverTimestamp': 1726000003000,
          'hasMore': false,
        });
      }
      return okJson({
        'applied': 0,
        'conflicts': [],
        'serverTimestamp': 1726000001000,
      });
    }),
  ));

  final engine = SyncEngine(
    db: db,
    syncQueueDao: queueDao,
    itemDao: itemDao,
    apiService: apiService,
  );
  engine.onRecurringEntriesChanged =
      onRecurring ?? () async => rearmCalls.add(rearmCalls.length);
  return (engine, db);
}
