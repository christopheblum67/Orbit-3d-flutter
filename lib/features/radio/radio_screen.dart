import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/providers/radio_favorites_provider.dart';
import 'package:orbit_3d_flutter/models/channel.dart';
import 'package:orbit_3d_flutter/core/utils/device_type.dart';
import 'package:orbit_3d_flutter/core/widgets/widgets.dart';
import 'package:orbit_3d_flutter/core/utils/xtream_taxonomy.dart';
import 'package:orbit_3d_flutter/features/radio/widgets/radio_station_card.dart';
import 'package:orbit_3d_flutter/services/user_friendly_error.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

class RadioScreen extends ConsumerStatefulWidget {
  const RadioScreen({super.key});

  @override
  ConsumerState<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends ConsumerState<RadioScreen> {
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final radiosAsync = ref.watch(radioChannelsProvider);
    final radioService = ref.watch(radioServiceProvider);
    final stationName = _currentStationName;
    final isPlaying = radioService.isPlaying;
    final isLoading = radioService.isLoading;
    final error = radioService.error;
    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => context.pop(),
              )
            : null,
        title: Text(l.radioTitle),
      ),
      body: radiosAsync.when(
        data: (radios) {
          if (radios.isEmpty) {
            return EmptyState(
              icon: Icons.radio,
              title: l.noStationsAvailable,
              message: l.radioEmptyHint,
            );
          }
          return Column(
            children: [
              if (isLoading)
                LinearProgressIndicator(
                  minHeight: 3,
                  color: Theme.of(context).colorScheme.primary,
                ),
              if (error != null && !isLoading)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            error,
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: Builder(
                  builder: (context) {
                    final countries = _countriesOf(radios);
                    final favorites = ref.watch(radioFavoritesProvider);
                    final onlyFavorites =
                        _onlyFavorites && favorites.isNotEmpty;
                    final selected =
                        countries.contains(_country) ? _country : null;
                    final shown = onlyFavorites
                        ? radios
                            .where((r) => favorites.contains(r.name))
                            .toList()
                        : selected == null
                            ? radios
                            : radios
                                .where((r) => _countryOf(r.name) == selected)
                                .toList();
                    final isTv = context.isTv;
                    return CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          sliver: SliverToBoxAdapter(
                            child: _Header(
                              shownCount: shown.length,
                              countries: countries,
                              favoritesCount: favorites.length,
                              onlyFavorites: onlyFavorites,
                              selected: selected,
                              onAll: () => setState(() {
                                _country = null;
                                _onlyFavorites = false;
                              }),
                              onFavorites: () =>
                                  setState(() => _onlyFavorites = true),
                              onCountry: (c) => setState(() {
                                _country = c;
                                _onlyFavorites = false;
                              }),
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.all(16),
                          sliver: SliverGrid(
                            gridDelegate:
                                radioGridDelegate(context, isTv: isTv),
                            delegate: SliverChildBuilderDelegate(
                              childCount: shown.length,
                              (context, index) {
                                final radio = shown[index];
                                return RadioStationCard(
                                  key: ValueKey(
                                    radio.id.isEmpty ? radio.name : radio.id,
                                  ),
                                  autofocus: index == 0,
                                  name: _displayName(radio.name),
                                  subtitle: radio.group,
                                  logoUrl: radio.logoUrl,
                                  isPlaying:
                                      stationName == radio.name && isPlaying,
                                  isFavorite: favorites.contains(radio.name),
                                  unavailable:
                                      _unavailable.contains(radio.name),
                                  onToggleStation: () => _toggleStation(radio),
                                  onToggleFavorite: () =>
                                      _toggleFavorite(radio),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
        loading: () => LoadingState(message: l.catalogLoading),
        error: (err, _) => ErrorState(
          icon: Icons.radio,
          title: l.stationsUnavailable,
          message: userFriendlyError(err),
          onRetry: () => ref.invalidate(radioChannelsProvider),
        ),
      ),
    );
  }

  String? _currentStationName;
  String? _country;
  bool _onlyFavorites = false;
  final Set<String> _unavailable = {};

  /// Pays lu dans le préfixe du nom (`|BE| Antipode`), sinon « Autres ».
  static String _countryOf(String name) => XtreamTaxonomy.countryOf(name);

  static List<String> _countriesOf(List<Channel> radios) =>
      XtreamTaxonomy.sortCountries(radios.map((r) => _countryOf(r.name)));

  /// Nom lisible : sans les pictogrammes et tirets décoratifs aux extrémités
  /// (`♣♦♣----|BE| BELGIUM |BE|----♣♦♣`) ni le préfixe pays déjà porté par les
  /// filtres (`|BE| Antipode` → `Antipode`), jamais vide.
  static String _displayName(String name) {
    var cleaned = name
        .replaceAll(
            RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true), '',)
        .trim();
    final withoutCountry =
        cleaned.replaceFirst(RegExp(r'^[A-Za-z]{2,3}\s*[|\]:]\s*'), '');
    if (withoutCountry.isNotEmpty && withoutCountry != cleaned) {
      cleaned = withoutCountry;
    }
    return cleaned.isEmpty ? name : cleaned;
  }

  Future<void> _toggleFavorite(Channel radio) async {
    final wasFavorite = ref.read(radioFavoritesProvider).contains(radio.name);
    await ref.read(radioFavoritesProvider.notifier).toggle(radio.name);
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(wasFavorite
              ? l.removedFromFavorites(radio.name)
              : l.addedToFavorites(radio.name),),
          duration: const Duration(milliseconds: 1200),
        ),
      );
  }

  Future<void> _toggleStation(Channel radio) async {
    final radioService = ref.read(radioServiceProvider);
    if (_currentStationName == radio.name && radioService.isPlaying) {
      await radioService.stop();
      if (!mounted) return;
      setState(() {
        _currentStationName = null;
        _unavailable.remove(radio.name);
      });
    } else {
      await radioService.play(radio.streamUrl);
      if (!mounted) return;
      setState(() {
        if (radioService.error != null) {
          _unavailable.add(radio.name);
          _currentStationName = null;
        } else {
          _unavailable.remove(radio.name);
          _currentStationName = radio.name;
        }
      });
    }
  }
}

/// En-tête de la grille : titre, nombre de stations et filtres (favoris,
/// tous, pays).
class _Header extends StatelessWidget {
  const _Header({
    required this.shownCount,
    required this.countries,
    required this.favoritesCount,
    required this.onlyFavorites,
    required this.selected,
    required this.onAll,
    required this.onFavorites,
    required this.onCountry,
  });

  final int shownCount;
  final List<String> countries;
  final int favoritesCount;
  final bool onlyFavorites;
  final String? selected;
  final VoidCallback onAll;
  final VoidCallback onFavorites;
  final ValueChanged<String> onCountry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          icon: Icons.graphic_eq,
          title: l.radioStations,
          subtitle: l.radioStationsCount(shownCount),
        ),
        if (countries.length > 1) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (favoritesCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      avatar: const Icon(Icons.favorite, size: 16),
                      label: Text('${l.favorites} ($favoritesCount)'),
                      selected: onlyFavorites,
                      onSelected: (_) => onFavorites(),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(l.searchAllCategories),
                    selected: selected == null && !onlyFavorites,
                    onSelected: (_) => onAll(),
                  ),
                ),
                for (final c in countries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(c),
                      selected: !onlyFavorites && selected == c,
                      onSelected: (_) => onCountry(c),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}
