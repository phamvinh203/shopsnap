import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/notification_api_service.dart';

/// Model cấu hình thông báo dùng chung giữa Presentation và Data layer.
class NotificationPreferencesData {
  final bool budgetAlerts;
  final bool priceAlerts;
  final bool recurringAlerts;

  const NotificationPreferencesData({
    required this.budgetAlerts,
    required this.priceAlerts,
    this.recurringAlerts = true,
  });

  static const allEnabled = NotificationPreferencesData(
    budgetAlerts: true,
    priceAlerts: true,
    recurringAlerts: true,
  );
}

/// Offline-first Repository điều phối `SharedPreferences` local + REST API
/// `GET/PATCH /notifications/preferences`.
class NotificationPreferencesRepository {
  static const prefKeyBudgetAlerts    = 'pref_notify_budget_alerts';
  static const prefKeyPriceAlerts     = 'pref_notify_price_alerts';
  static const prefKeyRecurringAlerts = 'pref_notify_recurring_alerts';

  final NotificationApiService? _api;

  NotificationPreferencesRepository({NotificationApiService? api}) : _api = api;

  Future<NotificationPreferencesData> readLocal() async {
    final prefs = await SharedPreferences.getInstance();
    return NotificationPreferencesData(
      budgetAlerts: prefs.getBool(prefKeyBudgetAlerts) ?? true,
      priceAlerts: prefs.getBool(prefKeyPriceAlerts) ?? true,
      recurringAlerts: prefs.getBool(prefKeyRecurringAlerts) ?? true,
    );
  }

  Future<void> writeLocal(NotificationPreferencesData data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefKeyBudgetAlerts, data.budgetAlerts);
    await prefs.setBool(prefKeyPriceAlerts, data.priceAlerts);
    await prefs.setBool(prefKeyRecurringAlerts, data.recurringAlerts);
  }

  /// Đọc local trước; nếu đã đăng nhập → đồng bộ từ BE rồi cập nhật local.
  /// Lỗi mạng / offline → trả dữ liệu local an toàn, không throw.
  Future<NotificationPreferencesData> load({required bool authenticated}) async {
    final local = await readLocal();
    if (!authenticated || _api == null) return local;
    try {
      final remote = await _api!.fetchPreferences();
      final merged = NotificationPreferencesData(
        budgetAlerts: remote.budgetAlerts,
        priceAlerts: remote.priceAlerts,
        recurringAlerts: remote.recurringAlerts,
      );
      await writeLocal(merged);
      return merged;
    } catch (_) {
      return local;
    }
  }

  /// Lưu local ngay lập tức, sau đó đẩy lên BE (best-effort khi đã đăng nhập).
  Future<void> save(
    NotificationPreferencesData next, {
    required bool authenticated,
    bool? budgetAlerts,
    bool? priceAlerts,
    bool? recurringAlerts,
  }) async {
    await writeLocal(next);
    if (!authenticated || _api == null) return;
    try {
      await _api!.updatePreferences(
        budgetAlerts: budgetAlerts,
        priceAlerts: priceAlerts,
        recurringAlerts: recurringAlerts,
      );
    } catch (_) {
      // Offline / network error → giữ lựa chọn local, không vỡ UI
    }
  }
}
