import '../../../database/daos/item_dao.dart';
import '../../../models/item_model.dart';
import '../../../services/item_api_service.dart';

/// Feature-first Repository tách biệt Data Access (local SQLite + remote REST API)
/// khỏi Riverpod Presentation layer (`ItemsNotifier`).
class ItemRepository {
  final ItemDao _dao;
  final ItemApiService _api;

  ItemRepository({required ItemDao dao, required ItemApiService api})
      : _dao = dao,
        _api = api;

  /// Đọc items theo ngày — offline-first:
  /// 1. Đọc local SQLite trước.
  /// 2. Khi đã đăng nhập, kéo toàn bộ trang từ `GET /items` trong ngày → upsert
  ///    về SQLite → đọc lại danh sách đã merge (server + local-only).
  /// 3. Mất mạng / timeout → fallback trả dữ liệu local.
  Future<List<ItemModel>> getItemsByDay(
    DateTime date, {
    required bool authenticated,
    Future<void> Function()? ensureCategoriesSynced,
  }) async {
    final local = await _dao.findByDay(date);
    if (!authenticated) return local;

    try {
      if (ensureCategoriesSynced != null) {
        await ensureCategoriesSynced();
      }

      final start = DateTime(date.year, date.month, date.day);
      final end   = DateTime(date.year, date.month, date.day, 23, 59, 59, 999);

      var page = await _api.fetchItems(
        dateFrom: start,
        dateTo: end,
        sort: 'purchase_date',
        order: 'desc',
        limit: 100,
      );
      var all = page.items;
      while (page.meta.hasNext && page.meta.page < 10) {
        page = await _api.fetchItems(
          page: page.meta.page + 1,
          dateFrom: start,
          dateTo: end,
          sort: 'purchase_date',
          order: 'desc',
          limit: 100,
        );
        all = [...all, ...page.items];
      }

      for (final item in all) {
        await _dao.upsertSynced(item);
      }
      return await _dao.findByDay(date);
    } catch (_) {
      return local;
    }
  }

  Future<List<String>> getStoreSuggestions() => _dao.getStoreSuggestions();
}
