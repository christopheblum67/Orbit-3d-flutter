import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/models/category.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/vod_category_filter_provider.dart';
import 'package:orbit_3d_flutter/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Api implements ApiService {
  @override
  Future<List<MediaCategory>> fetchVodCategories() async =>
      const [MediaCategory(id: 'a', name: 'A')];

  @override
  Future<List<MediaCategory>> fetchSeriesCategories() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('rescan right after a switch keeps the saved hidden categories',
      () async {
    SharedPreferences.setMockInitialValues({
      'vodCategoryPrefs.sub.hiddenVod': ['a'],
      'vodCategoryPrefs.sub.hiddenSeries': ['s1'],
    });
    final sub = Subscription(
      id: 'sub',
      name: 'Test',
      type: SubscriptionType.m3u,
      createdAt: DateTime(2020),
    );
    final container = ProviderContainer(
      overrides: [activeSubscriptionProvider.overrideWithValue(sub)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(vodCategoryFilterProvider.notifier);
    await notifier.rescan(api: _Api(), force: true);

    final state = container.read(vodCategoryFilterProvider);
    expect(state.hiddenVodCategoryIds, {'a'});
    expect(state.hiddenSeriesCategoryIds, {'s1'});
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('vodCategoryPrefs.sub.hiddenVod'), ['a']);
  });

  test('corrupt cached categories do not break loading', () async {
    SharedPreferences.setMockInitialValues({
      'vodCategoryPrefs.sub.vod': '{not json',
      'vodCategoryPrefs.sub.hiddenVod': ['a'],
    });
    final sub = Subscription(
      id: 'sub',
      name: 'Test',
      type: SubscriptionType.m3u,
      createdAt: DateTime(2020),
    );
    final container = ProviderContainer(
      overrides: [activeSubscriptionProvider.overrideWithValue(sub)],
    );
    addTearDown(container.dispose);

    container.read(vodCategoryFilterProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final state = container.read(vodCategoryFilterProvider);
    expect(state.knownVodCategories, isEmpty);
    expect(state.hiddenVodCategoryIds, {'a'});
  });
}