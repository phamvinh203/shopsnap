/// F-#12 (AC 12.7) — toggle "Budget alerts" / "Price alerts" (+ recurringAlerts)
/// trong /profile.
///
/// Offline-first:
/// - Luôn đọc/ghi `SharedPreferences` local ngay lập tức để gate local notification
///   và hoạt động không cần mạng.
/// - Khi đã đăng nhập, đồng bộ 2 chiều qua `GET/PATCH /api/v1/notifications/preferences`
///   thông qua [NotificationPreferencesRepository] (lỗi mạng fallback local).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/notifications/data/notification_preferences_repository.dart';
import 'auth_provider.dart';
import 'notification_provider.dart';

class NotificationPreferences {
  /// Local notification khi chạm ngưỡng 80%/100% budget (AC 12.1/12.2).
  final bool budgetAlerts;

  /// Local notification khi món watched đạt mức giá tốt (AC 12.6).
  final bool priceAlerts;

  /// Nhắc khoản chi định kỳ trước hạn (Phase 4 BE preference).
  final bool recurringAlerts;

  const NotificationPreferences({
    required this.budgetAlerts,
    required this.priceAlerts,
    this.recurringAlerts = true,
  });

  static const allEnabled = NotificationPreferences(
    budgetAlerts: true,
    priceAlerts: true,
    recurringAlerts: true,
  );
}

final notificationPreferencesRepositoryProvider =
    Provider<NotificationPreferencesRepository>((ref) {
  return NotificationPreferencesRepository(
    api: ref.watch(notificationApiServiceProvider),
  );
});

final notificationPreferencesProvider =
    AsyncNotifierProvider<NotificationPreferencesController, NotificationPreferences>(
  NotificationPreferencesController.new,
);

class NotificationPreferencesController
    extends AsyncNotifier<NotificationPreferences> {
  /// Key cố định — giữ lựa chọn của user giữa các phiên bản.
  static const prefKeyBudgetAlerts =
      NotificationPreferencesRepository.prefKeyBudgetAlerts;
  static const prefKeyPriceAlerts =
      NotificationPreferencesRepository.prefKeyPriceAlerts;
  static const prefKeyRecurringAlerts =
      NotificationPreferencesRepository.prefKeyRecurringAlerts;

  @override
  Future<NotificationPreferences> build() async {
    final repo = ref.watch(notificationPreferencesRepositoryProvider);
    final authenticated =
        ref.watch(authStateProvider).valueOrNull?.isAuthenticated == true;
    final data = await repo.load(authenticated: authenticated);
    return NotificationPreferences(
      budgetAlerts: data.budgetAlerts,
      priceAlerts: data.priceAlerts,
      recurringAlerts: data.recurringAlerts,
    );
  }

  Future<void> setBudgetAlerts(bool enabled) async {
    final cur = state.valueOrNull ?? NotificationPreferences.allEnabled;
    final next = NotificationPreferences(
      budgetAlerts: enabled,
      priceAlerts: cur.priceAlerts,
      recurringAlerts: cur.recurringAlerts,
    );
    state = AsyncData(next);
    final authenticated =
        ref.read(authStateProvider).valueOrNull?.isAuthenticated == true;
    await ref.read(notificationPreferencesRepositoryProvider).save(
          NotificationPreferencesData(
            budgetAlerts: next.budgetAlerts,
            priceAlerts: next.priceAlerts,
            recurringAlerts: next.recurringAlerts,
          ),
          authenticated: authenticated,
          budgetAlerts: enabled,
        );
  }

  Future<void> setPriceAlerts(bool enabled) async {
    final cur = state.valueOrNull ?? NotificationPreferences.allEnabled;
    final next = NotificationPreferences(
      budgetAlerts: cur.budgetAlerts,
      priceAlerts: enabled,
      recurringAlerts: cur.recurringAlerts,
    );
    state = AsyncData(next);
    final authenticated =
        ref.read(authStateProvider).valueOrNull?.isAuthenticated == true;
    await ref.read(notificationPreferencesRepositoryProvider).save(
          NotificationPreferencesData(
            budgetAlerts: next.budgetAlerts,
            priceAlerts: next.priceAlerts,
            recurringAlerts: next.recurringAlerts,
          ),
          authenticated: authenticated,
          priceAlerts: enabled,
        );
  }

  Future<void> setRecurringAlerts(bool enabled) async {
    final cur = state.valueOrNull ?? NotificationPreferences.allEnabled;
    final next = NotificationPreferences(
      budgetAlerts: cur.budgetAlerts,
      priceAlerts: cur.priceAlerts,
      recurringAlerts: enabled,
    );
    state = AsyncData(next);
    final authenticated =
        ref.read(authStateProvider).valueOrNull?.isAuthenticated == true;
    await ref.read(notificationPreferencesRepositoryProvider).save(
          NotificationPreferencesData(
            budgetAlerts: next.budgetAlerts,
            priceAlerts: next.priceAlerts,
            recurringAlerts: next.recurringAlerts,
          ),
          authenticated: authenticated,
          recurringAlerts: enabled,
        );
  }
}

/// Đọc preferences ĐÃ LOAD xong (await .future) — dùng tại các điểm gate
/// notification để tránh race. Lỗi đọc prefs → null → caller fail-open (BẬT).
Future<NotificationPreferences?> loadNotificationPreferences(Ref ref) async {
  try {
    return await ref.read(notificationPreferencesProvider.future);
  } catch (_) {
    return null;
  }
}
