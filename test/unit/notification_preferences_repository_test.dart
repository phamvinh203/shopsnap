import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shopsnap/features/notifications/data/notification_preferences_repository.dart';
import 'package:shopsnap/services/notification_api_service.dart';

class _MockNotificationApiService extends Mock implements NotificationApiService {}

void main() {
  late _MockNotificationApiService mockApi;
  late NotificationPreferencesRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockApi = _MockNotificationApiService();
    repo = NotificationPreferencesRepository(api: mockApi);
  });

  test('guest/offline: load đọc SharedPreferences mà không gọi API', () async {
    SharedPreferences.setMockInitialValues({
      NotificationPreferencesRepository.prefKeyBudgetAlerts: false,
      NotificationPreferencesRepository.prefKeyPriceAlerts: true,
    });

    final data = await repo.load(authenticated: false);
    expect(data.budgetAlerts, isFalse);
    expect(data.priceAlerts, isTrue);
    expect(data.recurringAlerts, isTrue);
    verifyNever(() => mockApi.fetchPreferences());
  });

  test('authenticated: load kéo từ BE và cập nhật local cache', () async {
    when(() => mockApi.fetchPreferences()).thenAnswer(
      (_) async => (budgetAlerts: false, priceAlerts: false, recurringAlerts: true),
    );

    final data = await repo.load(authenticated: true);
    expect(data.budgetAlerts, isFalse);
    expect(data.priceAlerts, isFalse);
    expect(data.recurringAlerts, isTrue);

    final local = await repo.readLocal();
    expect(local.budgetAlerts, isFalse);
    expect(local.priceAlerts, isFalse);
  });

  test('authenticated nhưng mất mạng: load fallback local an toàn', () async {
    SharedPreferences.setMockInitialValues({
      NotificationPreferencesRepository.prefKeyPriceAlerts: false,
    });
    when(() => mockApi.fetchPreferences()).thenThrow(Exception('offline'));

    final data = await repo.load(authenticated: true);
    expect(data.budgetAlerts, isTrue);
    expect(data.priceAlerts, isFalse);
  });

  test('save persist local ngay lập tức và đồng bộ PATCH lên BE khi đã đăng nhập', () async {
    when(
      () => mockApi.updatePreferences(
        budgetAlerts: any(named: 'budgetAlerts'),
        priceAlerts: any(named: 'priceAlerts'),
        recurringAlerts: any(named: 'recurringAlerts'),
      ),
    ).thenAnswer(
      (_) async => (budgetAlerts: false, priceAlerts: true, recurringAlerts: true),
    );

    await repo.save(
      const NotificationPreferencesData(
        budgetAlerts: false,
        priceAlerts: true,
        recurringAlerts: true,
      ),
      authenticated: true,
      budgetAlerts: false,
    );

    final local = await repo.readLocal();
    expect(local.budgetAlerts, isFalse);
    verify(() => mockApi.updatePreferences(budgetAlerts: false)).called(1);
  });
}
