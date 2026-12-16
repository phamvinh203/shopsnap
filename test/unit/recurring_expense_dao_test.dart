import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shopsnap/database/daos/recurring_expense_dao.dart';
import 'package:shopsnap/models/recurring_expense_model.dart';
import 'package:sqflite/sqflite.dart';

/// M-2 — DAO `recurring_expenses` SYNC ĐÃ MỞ KHOÁ theo contract
/// `api-spec-v2.md` §3 (BE commit 2a0a794 thêm `'recurring_expenses'` vào
/// whitelist `@IsIn` — trước đây AC 4.15 [CONTRACT-PENDING] khoá local-only).
///
/// Invariant mới:
/// 1. User-facing ops (insert/updateFields/setActive) enqueue `sync_queue` với
///    `entity_type = 'recurring_expense'`, payload = nguyên row local
///    (mirror schema v6), `created_at` = `updated_at` của row (mốc LWW).
/// 2. Trạng thái máy nhắc cục bộ (`setLastReminderCycle`) và thao tác ĐỌC
///    vẫn KHÔNG enqueue (không churn LWW giữa các thiết bị).
/// 3. Sync-apply ops (`upsertSynced`/`deleteSynced` — pull & conflict
///    server_wins) ghi DB KHÔNG enqueue lại (tránh vòng lặp sync).
class MockDatabase extends Mock implements Database {}

void main() {
  setUpAll(() {
    registerFallbackValue(<String, Object?>{});
    registerFallbackValue(ConflictAlgorithm.replace);
  });

  late MockDatabase db;
  late RecurringExpenseDao dao;

  setUp(() {
    db = MockDatabase();
    dao = RecurringExpenseDao(db);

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
    when(() => db.update(any(), any(),
        where: any(named: 'where'),
        whereArgs: any(named: 'whereArgs'),
        conflictAlgorithm: any(named: 'conflictAlgorithm')))
        .thenAnswer((_) async => 1);
    when(() => db.execute(any(), any())).thenAnswer((_) async {});
    when(() => db.delete(any(),
        where: any(named: 'where'),
        whereArgs: any(named: 'whereArgs'))).thenAnswer((_) async => 1);
  });

  /// Row mẫu đủ schema v6 — dùng cho stub findById sau update/toggle.
  Map<String, dynamic> sampleRow({
    String id = 'e1',
    int updatedAt = 2000,
    int isActive = 1,
  }) =>
      {
        'id': id,
        'name': 'Netflix',
        'match_key': 'netflix',
        'amount': 200000,
        'period': 'monthly',
        'due_day': 5,
        'is_active': isActive,
        'remind_days_before': 1,
        'last_reminder_cycle': null,
        'server_id': null,
        'created_at': 1000,
        'updated_at': updatedAt,
      };

  /// Capture các enqueue `sync_queue` đã xảy ra.
  List<Map<String, dynamic>> capturedEnqueues() =>
      verify(() => db.insert('sync_queue', captureAny(),
              nullColumnHack: any(named: 'nullColumnHack'),
              conflictAlgorithm: any(named: 'conflictAlgorithm')))
          .captured
          .cast<Map<String, dynamic>>();

  void verifyNeverEnqueuedSync() {
    verifyNever(() => db.insert('sync_queue', any(),
        nullColumnHack: any(named: 'nullColumnHack'),
        conflictAlgorithm: any(named: 'conflictAlgorithm')));
    // Không thao tác DAO nào ghi ra bảng ngoài recurring_expenses.
    verifyNever(() => db.insert('items', any(),
        nullColumnHack: any(named: 'nullColumnHack'),
        conflictAlgorithm: any(named: 'conflictAlgorithm')));
  }

  group('insert (AC 4.3 + sync mở khoá)', () {
    test('hợp lệ → ghi đúng bảng, match_key tự normalize, mặc định monthly/active',
        () async {
      final created = await dao.insert(const CreateRecurringExpenseDto(
        name: '  Tiền Mạng  ',
        amount: 200000,
        dueDay: 5,
      ));

      expect(created, isNotNull);
      expect(created!.name, 'Tiền Mạng'); // đã trim
      expect(created.matchKey, 'tiền mạng'); // normalizeMatchKey
      expect(created.period, 'monthly');
      expect(created.isActive, isTrue);
      expect(created.remindDaysBefore, 1); // mặc định AC 4.3
      expect(created.serverId, isNull); // chưa có REST mapping
      expect(created.dueDay, 5);

      final row = verify(() => db.insert('recurring_expenses', captureAny(),
              nullColumnHack: any(named: 'nullColumnHack'),
              conflictAlgorithm: any(named: 'conflictAlgorithm')))
          .captured
          .cast<Map<String, dynamic>>()
          .single;
      expect(row['amount'], 200000);
      expect(row['is_active'], 1);
      expect(row['last_reminder_cycle'], isNull);
    });

    test('hợp lệ → enqueue INSERT đúng entity_type + payload nguyên row (LWW)',
        () async {
      await dao.insert(const CreateRecurringExpenseDto(
        name: 'Netflix',
        amount: 200000,
        dueDay: 5,
      ));

      final enqueues = capturedEnqueues();
      expect(enqueues, hasLength(1));
      final q = enqueues.single;
      expect(q['entity_type'], 'recurring_expense');
      expect(q['entity_id'], isNotEmpty);
      expect(q['operation'], 'INSERT');
      final payload = jsonDecode(q['payload'] as String) as Map<String, dynamic>;
      expect(payload['name'], 'Netflix');
      expect(payload['amount'], 200000);
      expect(payload['match_key'], 'netflix');
      expect(payload['due_day'], 5);
      // Mốc LWW: created_at của queue == updated_at của row.
      expect(q['created_at'], payload['updated_at']);
    });

    test('vi phạm validation → trả null, KHÔNG ghi gì (tên rỗng / tiền ≤ 0 / ngày ngoài 1..28)',
        () async {
      expect(
          await dao.insert(const CreateRecurringExpenseDto(
              name: '   ', amount: 100, dueDay: 5)),
          isNull);
      expect(
          await dao.insert(const CreateRecurringExpenseDto(
              name: 'Netflix', amount: 0, dueDay: 5)),
          isNull);
      expect(
          await dao.insert(const CreateRecurringExpenseDto(
              name: 'Netflix', amount: -1, dueDay: 5)),
          isNull);
      expect(
          await dao.insert(const CreateRecurringExpenseDto(
              name: 'Netflix', amount: 200000, dueDay: 0)),
          isNull);
      expect(
          await dao.insert(const CreateRecurringExpenseDto(
              name: 'Netflix', amount: 200000, dueDay: 29)),
          isNull);
      expect(
          await dao.insert(const CreateRecurringExpenseDto(
              name: 'Netflix', amount: 200000, dueDay: 5, remindDaysBefore: 4)),
          isNull);

      verifyNever(() => db.insert(any(), any(),
          nullColumnHack: any(named: 'nullColumnHack'),
          conflictAlgorithm: any(named: 'conflictAlgorithm')));
    });
  });

  group('updateFields (AC 4.4 + sync mở khoá)', () {
    test('đổi tên → name + match_key + updated_at đổi, id giữ nguyên, enqueue UPDATE',
        () async {
      when(() => db.query('recurring_expenses',
          distinct: any(named: 'distinct'),
          columns: any(named: 'columns'),
          where: any(named: 'where'),
          whereArgs: any(named: 'whereArgs'),
          groupBy: any(named: 'groupBy'),
          having: any(named: 'having'),
          orderBy: any(named: 'orderBy'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'))).thenAnswer((_) async => [sampleRow()]);

      await dao.updateFields('e1', name: 'Netflix Premium', amount: 260000);

      final changes = verify(() => db.update('recurring_expenses', captureAny(),
              where: captureAny(named: 'where'),
              whereArgs: captureAny(named: 'whereArgs')))
          .captured;
      final row = changes[0] as Map<String, dynamic>;
      expect(row['name'], 'Netflix Premium');
      expect(row['amount'], 260000);
      expect(changes[1] as String, 'id = ?');
      expect(changes[2] as List, ['e1']);

      final enqueues = capturedEnqueues();
      expect(enqueues, hasLength(1));
      final q = enqueues.single;
      expect(q['entity_type'], 'recurring_expense');
      expect(q['operation'], 'UPDATE');
      final payload = jsonDecode(q['payload'] as String) as Map<String, dynamic>;
      expect(payload['id'], 'e1');
      expect(q['created_at'], payload['updated_at']);
    });

    test('row không tồn tại sau update → KHÔNG enqueue (không có gì để đẩy)',
        () async {
      await dao.updateFields('e1', name: 'Netflix Premium');
      verifyNeverEnqueuedSync();
    });

    test('không có gì đổi → không phát sinh UPDATE lẫn enqueue', () async {
      await dao.updateFields('e1', name: '   ');
      verifyNever(() => db.update(any(), any(),
          where: any(named: 'where'), whereArgs: any(named: 'whereArgs')));
      verifyNeverEnqueuedSync();
    });

    test('giá trị ngoài miền bị bỏ qua hết (due_day 29, remind 4, amount 0) → '
        'chỉ còn updated_at → KHÔNG phát sinh UPDATE', () async {
      await dao.updateFields('e1', dueDay: 29, remindDaysBefore: 4, amount: 0);
      verifyNever(() => db.update(any(), any(),
          where: any(named: 'where'), whereArgs: any(named: 'whereArgs')));
      verifyNeverEnqueuedSync();
    });
  });

  group('setActive (AC 4.5/4.6 + sync mở khoá)', () {
    test('ghi is_active + updated_at, trả trạng thái mới, enqueue UPDATE',
        () async {
      when(() => db.query('recurring_expenses',
          distinct: any(named: 'distinct'),
          columns: any(named: 'columns'),
          where: any(named: 'where'),
          whereArgs: any(named: 'whereArgs'),
          groupBy: any(named: 'groupBy'),
          having: any(named: 'having'),
          orderBy: any(named: 'orderBy'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'))).thenAnswer((_) async =>
          [sampleRow(isActive: 0)]);

      final newState = await dao.setActive('e1', false);

      expect(newState, isFalse);
      final changes = verify(() => db.update('recurring_expenses', captureAny(),
              where: captureAny(named: 'where'),
              whereArgs: captureAny(named: 'whereArgs')))
          .captured;
      final row = changes[0] as Map<String, dynamic>;
      expect(row['is_active'], 0); // tắt KHÔNG xóa dữ liệu (AC 4.5)
      expect(changes[2] as List, ['e1']);

      final enqueues = capturedEnqueues();
      expect(enqueues, hasLength(1));
      expect(enqueues.single['operation'], 'UPDATE');
      expect(enqueues.single['entity_type'], 'recurring_expense');
    });
  });

  test('setLastReminderCycle — ghi chu kỳ dedup (AC 4.12), KHÔNG enqueue '
      '(trạng thái máy nhắc cục bộ)', () async {
    await dao.setLastReminderCycle('e1', '2026-09');
    final changes = verify(() => db.update('recurring_expenses', captureAny(),
            where: captureAny(named: 'where'),
            whereArgs: captureAny(named: 'whereArgs')))
        .captured;
    expect((changes[0] as Map<String, dynamic>)['last_reminder_cycle'],
        '2026-09');
    verifyNeverEnqueuedSync();
  });

  test('upsertSynced — ghi replace (pull/apply), KHÔNG enqueue lại', () async {
    const entry = RecurringExpense(
      id: 'srv-1',
      name: 'Internet',
      matchKey: 'internet',
      amount: 220000,
      dueDay: 5,
      createdAt: 1000,
      updatedAt: 5000,
    );
    await dao.upsertSynced(entry);

    final row = verify(() => db.insert('recurring_expenses', captureAny(),
            nullColumnHack: any(named: 'nullColumnHack'),
            conflictAlgorithm: captureAny(named: 'conflictAlgorithm')))
        .captured;
    expect((row[0] as Map<String, dynamic>)['id'], 'srv-1');
    expect(row[1], ConflictAlgorithm.replace);
    verifyNeverEnqueuedSync();
  });

  test('deleteSynced — xóa cứng khi pull DELETE từ thiết bị khác, KHÔNG enqueue',
      () async {
    await dao.deleteSynced('srv-1');
    final args = verify(() => db.delete('recurring_expenses',
            where: captureAny(named: 'where'),
            whereArgs: captureAny(named: 'whereArgs')))
        .captured;
    expect(args[0], 'id = ?');
    expect(args[1], ['srv-1']);
    verifyNeverEnqueuedSync();
  });

  test('activeMatchKeys — tập match_key của entry đang bật (AC 4.9)', () async {
    when(() => db.query('recurring_expenses',
        distinct: any(named: 'distinct'),
        columns: any(named: 'columns'),
        where: any(named: 'where'),
        whereArgs: any(named: 'whereArgs'),
        groupBy: any(named: 'groupBy'),
        having: any(named: 'having'),
        orderBy: any(named: 'orderBy'),
        limit: any(named: 'limit'),
        offset: any(named: 'offset'))).thenAnswer((_) async => [
          {'match_key': 'netflix'},
          {'match_key': 'tiền mạng'},
        ]);

    final keys = await dao.activeMatchKeys();

    expect(keys, {'netflix', 'tiền mạng'});
    final args = verify(() => db.query('recurring_expenses',
            distinct: any(named: 'distinct'),
            columns: captureAny(named: 'columns'),
            where: captureAny(named: 'where'),
            whereArgs: any(named: 'whereArgs'),
            groupBy: any(named: 'groupBy'),
            having: any(named: 'having'),
            orderBy: any(named: 'orderBy'),
            limit: any(named: 'limit'),
            offset: any(named: 'offset')))
        .captured;
    expect(args[0], ['match_key']);
    expect(args[1], 'is_active = 1');
  });

  test('getAll / getActive — chỉ đọc recurring_expenses, không enqueue (AC 4.7)',
      () async {
    await dao.getAll();
    await dao.getActive();
    verifyNeverEnqueuedSync();
  });
}
