import '../../../database/daos/category_dao.dart';
import '../../../models/category_model.dart';
import '../../../services/category_api_service.dart';

/// Feature-first Category Repository tách Data Access (SQLite + REST API).
class CategoryRepository {
  final CategoryDao _dao;
  final CategoryApiService _api;

  CategoryRepository({required CategoryDao dao, required CategoryApiService api})
      : _dao = dao,
        _api = api;

  Future<List<CategoryModel>> getAll({required bool authenticated}) async {
    final local = await _dao.findAll();
    if (!authenticated) return local;
    try {
      final remote = await _api.fetchCategories();
      await _dao.upsertAll(remote);
      return await _dao.findAll();
    } catch (_) {
      return local;
    }
  }
}
