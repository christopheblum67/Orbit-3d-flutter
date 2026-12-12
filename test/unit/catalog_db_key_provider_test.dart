import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/catalog_db_provider.dart';
import 'package:orbit_3d_flutter/providers/content_filter_provider.dart';
import 'package:orbit_3d_flutter/providers/core_providers.dart';
import 'package:orbit_3d_flutter/providers/subscription_provider.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:orbit_3d_flutter/services/catalog_db.dart';

class _Api implements ApiService {
  @override
  Future<String?> resolveSubscriptionCacheKey() async => 'panel|user';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Db implements CatalogDb {
  bool classified = false;
  bool data = true;

  @override
  bool get isAvailable => true;
  @override
  Future<bool> hasData(CatalogKind kind, String key) async => data;
  @override
  Future<bool> hasClassifiedData(CatalogKind kind, String key) async =>
      classified;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('restricted profile uses SQLite only after classified migration',
      () async {
    final db = _Db();
    var restricted = true;
    final sub = Subscription(
      id: 'one',
      name: 'one',
      type: SubscriptionType.xtream,
      createdAt: DateTime(2026),
    );
    final container = ProviderContainer(overrides: [
      activeSubscriptionProvider.overrideWith((ref) => sub),
      apiServiceProvider.overrideWith((ref) => _Api()),
      catalogDatabaseProvider.overrideWith((ref) => db),
      contentFilterProvider.overrideWith((ref) => restricted
          ? ContentFilter(
              hiddenContentIds: const {},
              hideAdultContent: true,
              hideViolentContent: false,
            )
          : const ContentFilter.none(),),
    ],);
    addTearDown(container.dispose);
    final provider = catalogDbKeyProvider(CatalogKind.vod);
    expect(await container.read(provider.future), isNull);
    db.classified = true;
    container.invalidate(provider);
    expect(await container.read(provider.future), 'panel|user');
    db.classified = false;
    restricted = false;
    container.invalidate(contentFilterProvider);
    expect(await container.read(provider.future), 'panel|user');
    restricted = true;
    container.invalidate(contentFilterProvider);
    expect(await container.read(provider.future), isNull);
  });
}
