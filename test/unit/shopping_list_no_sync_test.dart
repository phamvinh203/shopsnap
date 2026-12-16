import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shopsnap/core/network/api_client.dart';
import 'package:shopsnap/database/daos/shopping_list_dao.dart';
import 'package:shopsnap/database/daos/sync_queue_dao.dart';
import 'package:shopsnap/database/daos/item_dao.dart';
import 'package:shopsnap/models/item_model.dart';
import 'package:shopsnap/models/shopping_list_item_model.dart';
import 'package:shopsnap/models/sync_models.dart';
import 'package:shopsnap/services/sync_api_service.dart';
import 'package:shopsnap/services/sync_engine.dart';
import 'package:sqflite/sqflite.dart';

/// F-#6 Shopping list — SYNC ĐÃ MỞ KHOÁ theo contract `api-spec-v2.md` §3
/// (BE commit 2a0a794 thêm `'shopping_list'` vào whitelist `@IsIn` — trước
/// đây AC 6.17 khoá local-only vì push sẽ 400).
///
/// File này khoá 2 tầng DAO + push; tầng pull (LWW/DELETE/re-arm) ở
/// `sync_engine_recurring_shopping_test.dart`:
/// 1. DAO: user ops (insert/toggle/update/delete) enqueue `sync_queue` với
///    `entity_type = 'shopping_list_item'` → push đúng table BE
///    `'shopping_list'` (≠ bảng local `shopping_list_items`); machine-state
///    (markAlertFired/clearUnseenAlerts) và thao tác ĐỌC vẫn không enqueue.
/// 2. Engine push: queue chứa entity mới → request body mang table
///    `'shopping_list'` (thuộc whitelist BE mới — không 400 validation).
class MockDatabase extends Mock implements Database {}
class MockSyncQueueDao extends Mock implements SyncQueueDao {}
class MockItemDao extends Mock implements ItemDao {}

http.Response okJson(dynamic data, {int status = 200}) =>
    http.Response(jsonEncode({'success': true, 'data': data}), status,
        headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  setUpAll(() {
    // ApiClient đọc token qua TokenStorage (SharedPreferences) — cần mock env.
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

  group('ShoppingListItemDao — enqueue sync theo hợp đồng mới', () {
    late MockDatabase db;
    late ShoppingListItemDao dao;

    setUp(() {
      db = MockDatabase();
      dao = ShoppingListItemDao(db);

      when(() => db.insert(any(), any(),
          nullColumnHack: any(named: 'nullColumnHack'),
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
          offset: any(named: 'offset'))).thenAnswer((_) async => []);
      when(() => db.execute(any(), any())).thenAnswer((_) async {});
      when(() => db.update(any(), any(),
          where: any(named: 'where'),
          whereArgs: any(named: 'whereArgs'),
          conflictAlgorithm: any(named: 'conflictAlgorithm')))
          .thenAnswer((_) async => 1);
      when(() => db.delete(any(),
          where: any(named: 'where'),
          whereArgs: any(named: 'whereArgs')))
          .thenAnswer((_) async => 1);
      when(() => db.rawQuery(any(), any())).thenAnswer((_) async => [
            {'c': 0}
          ]);
    });

    Map<String, dynamic> sampleRow() => {
          'id': 'sl-1',
          'name': 'Sữa tươi',
          'barcode': null,
          'checked': 0,
          'watched': 1,
          'quantity': null,
          'expected_price': 30000,
          'category_id': null,
          'last_alert_price': null,
          'has_unseen_alert': 0,
          'created_at': 1000,
          'updated_at': 2000,
        };

    List<Map<String, dynamic>> capturedEnqueues() =>
        verify(() => db.insert('sync_queue', captureAny(),
                nullColumnHack: any(named: 'nullColumnHack'),
                conflictAlgorithm: any(named: 'conflictAlgorithm')))
            .captured
            .cast<Map<String, dynamic>>();

    void stubFindById(Map<String, dynamic> row) {
      when(() => db.query('shopping_list_items',
          distinct: any(named: 'distinct'),
          columns: any(named: 'columns'),
          where: any(named: 'where'),
          whereArgs: any(named: 'whereArgs'),
          groupBy: any(named: 'groupBy'),
          having: any(named: 'having'),
          orderBy: any(named: 'orderBy'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'))).thenAnswer((_) async => [row]);
    }

    test('insert → enqueue INSERT đúng entity_type, payload nguyên row, LWW mốc khớp',
        () async {
      final created = await dao.insert(const CreateShoppingListItemDto(name: 'Sữa tươi'));
      expect(created, isNotNull);
      verify(() => db.insert('shopping_list_items', any(),
          nullColumnHack: any(named: 'nullColumnHack'),
          conflictAlgorithm: any(named: 'conflictAlgorithm'))).called(1);

      final enqueues = capturedEnqueues();
      expect(enqueues, hasLength(1));
      final q = enqueues.single;
      expect(q['entity_type'], 'shopping_list_item');
      expect(q['operation'], 'INSERT');
      final payload = jsonDecode(q['payload'] as String) as Map<String, dynamic>;
      expect(payload['name'], 'Sữa tươi');
      expect(q['created_at'], payload['updated_at']);
    });

    test('toggle + update có stub row → enqueue UPDATE; payload nguyên row', () async {
      stubFindById(sampleRow());
      await dao.toggleChecked('sl-1');
      await dao.update('sl-1', quantity: 2);

      final enqueues = capturedEnqueues();
      expect(enqueues, hasLength(2));
      for (final q in enqueues) {
        expect(q['entity_type'], 'shopping_list_item');
        expect(q['operation'], 'UPDATE');
      }
    });

    test('delete (user) → enqueue DELETE TRƯỚC khi xóa cứng', () async {
      await dao.delete('sl-1');

      final enqueues = capturedEnqueues();
      expect(enqueues, hasLength(1));
      expect(enqueues.single['operation'], 'DELETE');
      expect(enqueues.single['entity_type'], 'shopping_list_item');
      verify(() => db.delete('shopping_list_items',
          where: any(named: 'where'), whereArgs: any(named: 'whereArgs')))
          .called(1);
    });

    test('machine-state (markAlertFired/clearUnseenAlerts) và ĐỌC → KHÔNG enqueue',
        () async {
      stubFindById(sampleRow());
      await dao.markAlertFired('sl-1', 28000);
      await dao.clearUnseenAlerts();
      await dao.getAll();
      await dao.getWatched();
      await dao.findById('sl-1');
      await dao.countUnseenAlerts();

      verifyNever(() => db.insert('sync_queue', any(),
          nullColumnHack: any(named: 'nullColumnHack'),
          conflictAlgorithm: any(named: 'conflictAlgorithm')));
    });

    test('insert tên rỗng → không tạo dòng (AC 6.3) và không enqueue', () async {
      final created = await dao.insert(const CreateShoppingListItemDto(name: '   '));
      expect(created, isNull);
      verifyNever(() => db.insert(any(), any(),
          nullColumnHack: any(named: 'nullColumnHack'),
          conflictAlgorithm: any(named: 'conflictAlgorithm')));
    });

    test('upsertSynced — ghi replace (pull/apply), KHÔNG enqueue lại', () async {
      const item = ShoppingListItem(
        id: 'srv-1',
        name: 'Trứng',
        createdAt: 1000,
        updatedAt: 5000,
      );
      await dao.upsertSynced(item);

      final captured = verify(() => db.insert('shopping_list_items', captureAny(),
              nullColumnHack: any(named: 'nullColumnHack'),
              conflictAlgorithm: captureAny(named: 'conflictAlgorithm')))
          .captured;
      expect((captured[0] as Map<String, dynamic>)['id'], 'srv-1');
      expect(captured[1], ConflictAlgorithm.replace);
      verifyNever(() => db.insert('sync_queue', any(),
          nullColumnHack: any(named: 'nullColumnHack'),
          conflictAlgorithm: any(named: 'conflictAlgorithm')));
    });

    test('deleteSynced — xóa cứng khi pull DELETE, KHÔNG enqueue lại', () async {
      await dao.deleteSynced('srv-1');
      verify(() => db.delete('shopping_list_items',
          where: any(named: 'where'), whereArgs: any(named: 'whereArgs')))
          .called(1);
      verifyNever(() => db.insert('sync_queue', any(),
          nullColumnHack: any(named: 'nullColumnHack'),
          conflictAlgorithm: any(named: 'conflictAlgorithm')));
    });
  });

  group('SyncEngine push — entity mới map đúng whitelist BE (api-spec-v2 §3)', () {
    test('shopping_list_item → shopping_list, recurring_expense → recurring_expenses',
        () async {
      final bodies = <String>[];
      final apiService = SyncApiService(ApiClient(
        client: MockClient((req) async {
          if (req.url.path.endsWith('/sync/pull')) {
            return okJson({
              'changes': [],
              'serverTimestamp': 1726000002000,
              'hasMore': false,
            });
          }
          bodies.add(req.body);
          return okJson({
            'applied': 6,
            'conflicts': [],
            'serverTimestamp': 1726000001000,
          });
        }),
      ));

      final db = MockDatabase();
      final queueDao = MockSyncQueueDao();
      final itemDao = MockItemDao();

      // Whitelist BE MỚI (api-spec-v2.md §3): 4 entity cũ + 2 entity mới.
      const beTables = [
        'items', 'categories', 'budgets', 'price_history',
        'recurring_expenses', 'shopping_list',
      ];
      final entityTypes = [
        'item', 'category', 'budget', 'price_history',
        'recurring_expense', 'shopping_list_item',
      ];
      final pending = List.generate(6, (i) {
        final rowMap = <String, dynamic>{
          'id': 'e$i',
          'name': 'x$i',
          'created_at': 1000 + i,
          'updated_at': 1000 + i,
        };
        return SyncQueueRecord(
          id: 'q-$i',
          entityType: entityTypes[i],
          entityId: 'e$i',
          operation: 'INSERT',
          payload: jsonEncode(rowMap),
          createdAt: 1000 + i,
        );
      });

      when(() => queueDao.getPending(limit: any(named: 'limit')))
          .thenAnswer((_) async => pending);
      when(() => queueDao.getLastSyncedAt()).thenAnswer((_) async => null);
      when(() => queueDao.markSynced(any(), any())).thenAnswer((_) async {});
      when(() => queueDao.cleanOldSynced()).thenAnswer((_) async => 0);
      when(() => db.update('items', any(),
          where: any(named: 'where'), whereArgs: any(named: 'whereArgs')))
          .thenAnswer((_) async => 1);
      when(() => queueDao.setLastSyncedAt(any())).thenAnswer((_) async {});

      final engine = SyncEngine(
        db: db,
        syncQueueDao: queueDao,
        itemDao: itemDao,
        apiService: apiService,
      );

      final result = await engine.sync();
      expect(result.isSuccess, isTrue);
      expect(result.pushedCount, 6);

      // Table gửi lên KHÔNG bao giờ là tên bảng local (`shopping_list_items`)
      // — phải là tên whitelist BE, nếu không sẽ 400 @IsIn.
      final pushBodies = bodies.where((b) => b.contains('"clientId"')).toList();
      expect(pushBodies, isNotEmpty);
      for (final body in pushBodies) {
        expect(body.contains('shopping_list_items'), isFalse,
            reason: 'Gửi tên bảng local là lỗi map — BE sẽ 400 @IsIn');
      }

      final pushedTables = pending.map((r) => r.toSyncItemDto().table).toSet();
      expect(pushedTables, beTables.toSet());
    });
  });
}
