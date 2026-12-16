import '../../../database/daos/budget_dao.dart';
import '../../../models/budget_model.dart';
import '../../../services/budget_api_service.dart';

/// Feature-first Budget Repository tách Data Access (SQLite + REST API).
class BudgetRepository {
  final BudgetDao _dao;
  final BudgetApiService _api;

  BudgetRepository({required BudgetDao dao, required BudgetApiService api})
      : _dao = dao,
        _api = api;

  Future<List<BudgetStatus>> getActiveBudgets({required bool authenticated}) async {
    final local = await _dao.getActiveBudgetsWithSpent();
    if (!authenticated) return local;
    try {
      final remote = await _api.current();
      for (final b in remote) {
        await _dao.upsertSynced(b);
      }
      return await _dao.getActiveBudgetsWithSpent();
    } catch (_) {
      return local;
    }
  }
}
