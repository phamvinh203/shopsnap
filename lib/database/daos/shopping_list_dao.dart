import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../models/shopping_list_item_model.dart';

const _uuid = Uuid();

/// DTO tạo dòng mới từ quick-add / edit sheet. [name] ĐÃ trim ở tầng gọi;
/// DAO vẫn tự trim + chặn rỗng để list không bao giờ chứa dòng rỗng (AC 6.3).
class CreateShoppingListItemDto {
  final String name;
  final String? barcode;

  const CreateShoppingListItemDto({required this.name, this.barcode});
}

/// DAO bảng `shopping_list_items` (F-#6).
///
/// Sync ĐÃ MỞ KHOÁ theo contract `api-spec-v2.md` §3 (BE commit 2a0a794 thêm
/// `'shopping_list'` vào whitelist `@IsIn` của SyncItemDto — trước đây push
/// sẽ 400; tên bảng BE ≠ bảng local): insert/toggle/update/delete enqueue
/// `sync_queue` với payload = nguyên row local, LWW theo `updated_at`.
///
/// `markAlertFired` / `clearUnseenAlerts` là trạng thái alert CỤC BỘ của
/// thiết bị (dedup AC 6.15, badge AC 6.13) — cố ý KHÔNG enqueue để không
/// churn LWW và không bật/tắt badge lẫn nhau giữa các thiết bị.
class ShoppingListItemDao {
  final Database db;

  ShoppingListItemDao(this.db);

  /// 1 list duy nhất per user (AC 6.7) — không có khái niệm listId.
  ///
  /// Thứ tự hiển thị: món chưa mua lên trước, mới thêm lên trước;
  /// món đã mua rơi xuống đáy (giữ thứ tự mua gần nhất).
  Future<List<ShoppingListItem>> getAll() async {
    final rows = await db.query(
      'shopping_list_items',
      orderBy: 'checked ASC, created_at DESC',
    );
    return rows.map(ShoppingListItem.fromMap).toList();
  }

  Future<List<ShoppingListItem>> getWatched() async {
    final rows = await db.query(
      'shopping_list_items',
      where: 'watched = 1',
      orderBy: 'created_at DESC',
    );
    return rows.map(ShoppingListItem.fromMap).toList();
  }

  Future<ShoppingListItem?> findById(String id) async {
    final rows = await db.query(
      'shopping_list_items',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : ShoppingListItem.fromMap(rows.first);
  }

  /// Thêm món. Tên trim; rỗng (hoặc toàn space) → trả `null`, KHÔNG tạo dòng
  /// (AC 6.3 — list không bao giờ chứa dòng rỗng).
  Future<ShoppingListItem?> insert(CreateShoppingListItemDto dto) async {
    final name = dto.name.trim();
    if (name.isEmpty) return null;

    final now = DateTime.now().millisecondsSinceEpoch;
    final item = ShoppingListItem(
      id: _uuid.v4(),
      name: name,
      barcode: dto.barcode?.trim().isEmpty == true ? null : dto.barcode?.trim(),
      createdAt: now,
      updatedAt: now,
    );
    await db.insert('shopping_list_items', item.toMap());
    await _enqueue(item.id, 'INSERT', item.toMap(), item.updatedAt);
    return item;
  }

  /// Tick/bỏ tick mua xong — AC 6.4. Trả về trạng thái `checked` mới.
  Future<bool> toggleChecked(String id) async {
    return _toggleBool(id, 'checked');
  }

  /// Bật/tắt Price Watch — AC 6.12. Trả về trạng thái `watched` mới.
  Future<bool> toggleWatched(String id) async {
    return _toggleBool(id, 'watched');
  }

  Future<bool> _toggleBool(String id, String column) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.execute(
      'UPDATE shopping_list_items SET $column = 1 - $column, updated_at = ? '
      'WHERE id = ?',
      [now, id],
    );
    final item = await findById(id);
    if (item != null) {
      await _enqueue(id, 'UPDATE', item.toMap(), item.updatedAt);
    }
    return item == null ? false : (column == 'checked' ? item.checked : item.watched);
  }

  /// Sửa số lượng / giá dự kiến / danh mục — tất cả tuỳ chọn, bỏ trống được
  /// (AC 6.6). Truyền `clear*` = true để xoá giá trị hiện có.
  Future<void> update(
    String id, {
    int? quantity,
    int? expectedPrice,
    String? categoryId,
    bool clearQuantity = false,
    bool clearExpectedPrice = false,
    bool clearCategoryId = false,
  }) async {
    final changes = <String, dynamic>{
      if (clearQuantity) 'quantity': null else if (quantity != null) 'quantity': quantity,
      if (clearExpectedPrice) 'expected_price': null
      else if (expectedPrice != null) 'expected_price': expectedPrice,
      if (clearCategoryId) 'category_id': null
      else if (categoryId != null) 'category_id': categoryId,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    };
    if (changes.length == 1) return; // chỉ có updated_at → không có gì đổi
    await db.update(
      'shopping_list_items',
      changes,
      where: 'id = ?',
      whereArgs: [id],
    );
    final updated = await findById(id);
    if (updated != null) {
      await _enqueue(id, 'UPDATE', updated.toMap(), updated.updatedAt);
    }
  }

  /// Xoá dòng — xoá cứng, KHÔNG dialog xác nhận, KHÔNG soft delete (AC 6.5).
  /// Enqueue DELETE TRƯỚC khi xoá (row không còn để đọc sau) — thiết bị khác
  /// biết qua sync (`api-spec-v2.md` §3, server chỉ lưu SyncRecord).
  Future<int> delete(String id) async {
    await _enqueue(id, 'DELETE', {'id': id},
        DateTime.now().millisecondsSinceEpoch);
    return db.delete(
      'shopping_list_items',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Ghi nhận đã alert ở mức giá [price] cho lần giảm này (AC 6.15) + bật cờ
  /// badge chưa xem (AC 6.13).
  Future<void> markAlertFired(String id, int price) async {
    await db.update(
      'shopping_list_items',
      {
        'last_alert_price': price,
        'has_unseen_alert': 1,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// User mở Shopping List → badge được coi là đã xem.
  Future<int> clearUnseenAlerts() => db.update(
        'shopping_list_items',
        {'has_unseen_alert': 0},
        where: 'has_unseen_alert = 1',
      );

  /// Số món có alert chưa xem — nguồn cho badge trên entry (AC 6.13).
  Future<int> countUnseenAlerts() async {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM shopping_list_items WHERE has_unseen_alert = 1',
    );
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  /// Ghi dòng nhận từ sync (pull / conflict server_wins) — KHÔNG enqueue lại
  /// (tránh vòng lặp sync), không đụng `updated_at` (LWW đã quyết ở tầng
  /// SyncEngine). Caller chịu trách nhiệm so LWW theo `updatedAt`.
  Future<void> upsertSynced(ShoppingListItem item) async {
    await db.insert(
      'shopping_list_items',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Xóa cứng khi pull/apply DELETE từ thiết bị khác — KHÔNG enqueue lại
  /// (khác [delete] của user, có enqueue).
  Future<int> deleteSynced(String id) => db.delete(
        'shopping_list_items',
        where: 'id = ?',
        whereArgs: [id],
      );

  /// Đẩy thay đổi vào sync queue — `updatedAt` = `updated_at` của row để
  /// server LWW so đúng mốc.
  Future<void> _enqueue(
    String entityId,
    String operation,
    Map<String, dynamic> payload,
    int updatedAt,
  ) async {
    await db.insert('sync_queue', {
      'id': _uuid.v4(),
      'entity_type': 'shopping_list_item',
      'entity_id': entityId,
      'operation': operation,
      'payload': jsonEncode(payload),
      'created_at': updatedAt,
      'retry_count': 0,
    });
  }
}
