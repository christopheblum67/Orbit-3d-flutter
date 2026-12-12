part of 'series_detail_screen.dart';

class _SeriesTrackPreferences extends ConsumerWidget {
  const _SeriesTrackPreferences({required this.seriesId});

  final String seriesId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final external =
        ref.watch(advancedSettingsProvider).playerSeries.primary.isExternal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (external)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    l.seriesExternalTracksHint,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final audio = SeriesAudioLanguageSelector(seriesId: seriesId);
                  final subtitles =
                      SeriesSubtitleLanguageSelector(seriesId: seriesId);
                  final scale = MediaQuery.textScalerOf(context).scale(1);
                  if (constraints.maxWidth < 640 * scale) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [audio, const SizedBox(height: 16), subtitles],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: audio),
                      const SizedBox(width: 24),
                      Expanded(child: subtitles),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sélecteur de langue audio par défaut pour une série.
/// Permet de choisir une langue (ex: FR) et de l'appliquer à tous les épisodes.
class SeriesAudioLanguageSelector extends ConsumerStatefulWidget {
  const SeriesAudioLanguageSelector({
    super.key,
    required this.seriesId,
    this.fetchTracks,
  });
  final String seriesId;
  final Future<List<(String, String)>> Function()? fetchTracks;

  @override
  ConsumerState<SeriesAudioLanguageSelector> createState() =>
      _SeriesAudioLanguageSelectorState();
}

class _SeriesAudioLanguageSelectorState
    extends ConsumerState<SeriesAudioLanguageSelector> {
  String? _selectedLanguage;
  bool _forced = false;
  bool _loading = true;
  bool _preferencesLoaded = false;
  List<(String, String)> _availableLanguages = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // 1. Charger préférences sauvegardées
    final lang = await PlayerTrackPrefs.seriesAudioLanguageFor(widget.seriesId);
    final forced = await PlayerTrackPrefs.isSeriesAudioForced(widget.seriesId);
    if (!mounted) return;
    setState(() {
      _selectedLanguage = lang;
      _forced = forced;
      _preferencesLoaded = true;
    });

    // 2. Récupérer les langues réelles depuis le premier épisode jouable
    final languages =
        await (widget.fetchTracks?.call() ?? _fetchRealAudioLanguages());

    if (mounted) {
      setState(() {
        _availableLanguages = languages;
        _loading = false;
      });
    }
  }

  /// Récupère les langues audio réelles depuis le premier épisode jouable de la série.
  Future<List<(String, String)>> _fetchRealAudioLanguages() async {
    // On a besoin de la série de base pour accéder aux épisodes
    // Le widget parent a déjà chargé la série via baseSeriesAsync
    // On utilise le provider seriesInfoProvider
    final seriesAsync = ref.read(seriesInfoProvider(widget.seriesId));
    final series = seriesAsync.value;
    if (series == null) return const [];

    // Trouver le premier épisode avec une URL de stream valide
    Episode? firstPlayableEpisode;
    for (final ep in series.episodes) {
      if (ep.streamUrl.isNotEmpty) {
        firstPlayableEpisode = ep;
        break;
      }
    }
    if (firstPlayableEpisode == null) return const [];

    // Récupérer les tracks audio réels depuis le flux
    return StreamAudioTracksService.fetchAudioTracks(
      firstPlayableEpisode.streamUrl,
    );
  }

  Future<void> _onLanguageChanged(String? lang) async {
    if (lang == null) return;
    await PlayerTrackPrefs.setSeriesAudioLanguage(widget.seriesId, lang);
    if (mounted) {
      setState(() => _selectedLanguage = lang);
    }
  }

  Future<void> _onForcedChanged(bool value) async {
    await PlayerTrackPrefs.setSeriesAudioForced(widget.seriesId, value);
    if (mounted) setState(() => _forced = value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.audiotrack_outlined, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                l.seriesDefaultAudioLanguage,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _SeriesTrackPreferenceRow(
          dropdown: DropdownButtonFormField<String>(
            key: ValueKey(_selectedLanguage),
            initialValue: _selectedLanguage,
            isExpanded: true,
            style: textTheme.titleMedium?.copyWith(fontSize: 12),
            decoration: InputDecoration(
              labelText: l.language,
              labelStyle: const TextStyle(fontSize: 12),
              hintText: l.seriesSelectLanguage,
              hintStyle: const TextStyle(fontSize: 12),
              prefixIcon: const Icon(Icons.language_outlined),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              DropdownMenuItem<String>(
                value: '',
                child: Text(l.seriesStreamDefault),
              ),
              ..._availableLanguages.map(
                (l) => DropdownMenuItem<String>(
                  value: l.$1,
                  child: Text(l.$2),
                ),
              ),
              if (_selectedLanguage != null &&
                  _selectedLanguage!.isNotEmpty &&
                  !_availableLanguages.any((l) => l.$1 == _selectedLanguage))
                DropdownMenuItem<String>(
                  value: _selectedLanguage,
                  child: Text(_selectedLanguage!),
                ),
            ],
            onChanged: _preferencesLoaded ? _onLanguageChanged : null,
          ),
          forced: _forced,
          onForcedChanged: _selectedLanguage == null ? null : _onForcedChanged,
          description: _selectedLanguage == null
              ? l.seriesChooseLanguageFirst
              : _selectedLanguage!.isEmpty
                  ? (_forced
                      ? l.seriesDefaultAllEpisodes
                      : l.seriesDefaultUnlessEpisodeChoice)
                  : _forced
                      ? l.seriesForceLanguageAllEpisodes
                      : l.seriesApplyIfAvailable,
        ),
        if (_loading) Text(l.seriesSearchingAudio),
      ],
    );
  }
}

/// Sélecteur de langue de sous-titres par défaut pour une série.
/// Permet de choisir une langue (ex: FR) et de l'appliquer à tous les épisodes.
///
/// Même principe que [SeriesAudioLanguageSelector] : la préférence est
/// mémorisée par série ([PlayerTrackPrefs]) et le lecteur la ré-applique à
/// chaque épisode. Les entrées reproduisent les pistes **intégrées** réellement
/// présentes dans le premier épisode jouable — **une par piste**, comme la
/// feuille du lecteur, variantes `(CC)`/`(SDH)` comprises. Dédupliquer par
/// langue faisait disparaître ces variantes et n'affichait que deux entrées là
/// où le lecteur en offrait cinq.
class SeriesSubtitleLanguageSelector extends ConsumerStatefulWidget {
  const SeriesSubtitleLanguageSelector({
    super.key,
    required this.seriesId,
    this.fetchTracks,
  });
  final String seriesId;
  final Future<List<(String, String)>> Function()? fetchTracks;

  @override
  ConsumerState<SeriesSubtitleLanguageSelector> createState() =>
      _SeriesSubtitleLanguageSelectorState();
}

class _SeriesSubtitleLanguageSelectorState
    extends ConsumerState<SeriesSubtitleLanguageSelector> {
  String? _selectedLanguage;
  bool _forced = false;
  bool _loading = true;
  bool _preferencesLoaded = false;
  List<(String, String)> _availableLanguages = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // 1. Charger préférences sauvegardées
    final lang = await PlayerTrackPrefs.seriesSubtitleLanguageFor(
      widget.seriesId,
    );
    final forced = await PlayerTrackPrefs.isSeriesSubtitleForced(
      widget.seriesId,
    );
    if (!mounted) return;
    setState(() {
      _selectedLanguage = lang;
      _forced = forced;
      _preferencesLoaded = true;
    });

    // 2. Récupérer les langues réelles depuis le premier épisode jouable
    final languages =
        await (widget.fetchTracks?.call() ?? _fetchRealSubtitleLanguages());

    if (mounted) {
      setState(() {
        _availableLanguages = languages;
        _loading = false;
      });
    }
  }

  /// Récupère les langues de sous-titres intégrées du premier épisode jouable.
  Future<List<(String, String)>> _fetchRealSubtitleLanguages() async {
    final seriesAsync = ref.read(seriesInfoProvider(widget.seriesId));
    final series = seriesAsync.value;
    if (series == null) return const [];

    Episode? firstPlayableEpisode;
    for (final ep in series.episodes) {
      if (ep.streamUrl.isNotEmpty) {
        firstPlayableEpisode = ep;
        break;
      }
    }
    if (firstPlayableEpisode == null) return const [];

    return StreamSubtitleTracksService.fetchSubtitleTracks(
      firstPlayableEpisode.streamUrl,
    );
  }

  Future<void> _onLanguageChanged(String? lang) async {
    if (lang == null) return;
    await PlayerTrackPrefs.setSeriesSubtitleLanguage(widget.seriesId, lang);
    if (mounted) {
      setState(() => _selectedLanguage = lang);
    }
  }

  Future<void> _onForcedChanged(bool value) async {
    await PlayerTrackPrefs.setSeriesSubtitleForced(widget.seriesId, value);
    if (mounted) setState(() => _forced = value);
  }

  /// Items du menu (hors « (Désactivés) », ajouté en tête).
  ///
  /// La préférence mémorisée peut ne pas figurer dans la sonde courante
  /// (l'épisode sondé n'a pas exactement les mêmes pistes, ou media3 n'a pas
  /// encore publié toutes les variantes) : on l'ajoute alors telle quelle.
  /// Sans ça, `DropdownButtonFormField` lèverait une assertion — « value » doit
  /// exister parmi les items — et l'écran série planterait à l'ouverture.
  List<DropdownMenuItem<String>> _dropdownItems(AppLocalizations l) {
    final fallbackLanguages = <(String, String)>[
      ('fr', l.seriesLanguageFrench),
      ('en', l.seriesLanguageEnglish),
      ('es', l.seriesLanguageSpanish),
      ('de', l.seriesLanguageGerman),
      ('it', l.seriesLanguageItalian),
      ('ar', l.seriesLanguageArabic),
    ];
    final languages =
        _availableLanguages.isEmpty ? fallbackLanguages : _availableLanguages;
    final items = <DropdownMenuItem<String>>[
      DropdownMenuItem<String>(
        value: '',
        child: Text(l.seriesSubtitlesDisabled),
      ),
      ...languages.map(
        (l) => DropdownMenuItem<String>(
          value: l.$1,
          child: Text(l.$2),
        ),
      ),
    ];
    final saved = _selectedLanguage;
    if (saved != null &&
        saved.isNotEmpty &&
        !items.any((item) => item.value == saved)) {
      items.add(DropdownMenuItem<String>(value: saved, child: Text(saved)));
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.subtitles_outlined, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                l.seriesDefaultSubtitleLanguage,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _SeriesTrackPreferenceRow(
          dropdown: DropdownButtonFormField<String>(
            key: ValueKey(_selectedLanguage),
            initialValue: _selectedLanguage,
            isExpanded: true,
            style: textTheme.titleMedium?.copyWith(fontSize: 12),
            decoration: InputDecoration(
              labelText: l.language,
              labelStyle: const TextStyle(fontSize: 12),
              hintText: l.seriesSelectLanguage,
              hintStyle: const TextStyle(fontSize: 12),
              prefixIcon: const Icon(Icons.subtitles_outlined),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            items: _dropdownItems(l),
            onChanged: _preferencesLoaded ? _onLanguageChanged : null,
          ),
          forced: _forced,
          onForcedChanged: _selectedLanguage == null ? null : _onForcedChanged,
          description: _selectedLanguage == null
              ? l.seriesChooseLanguageFirst
              : _selectedLanguage!.isEmpty
                  ? (_forced
                      ? l.seriesDisableSubtitlesAll
                      : l.seriesDisableSubtitlesDefault)
                  : _forced
                      ? l.seriesForceLanguageAllEpisodes
                      : l.seriesApplyIfAvailable,
        ),
        if (_loading) Text(l.seriesSearchingSubtitles),
        if (!_loading && _availableLanguages.isEmpty)
          Text(l.seriesNoSubtitleTracks),
      ],
    );
  }
}

class _SeriesTrackPreferenceRow extends StatelessWidget {
  const _SeriesTrackPreferenceRow({
    required this.dropdown,
    required this.forced,
    required this.onForcedChanged,
    required this.description,
  });

  final Widget dropdown;
  final bool forced;
  final ValueChanged<bool>? onForcedChanged;
  final String description;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final checkbox = Row(
      children: [
        Checkbox(
          value: forced,
          onChanged: onForcedChanged == null
              ? null
              : (value) => onForcedChanged!(value ?? false),
        ),
        Expanded(
          child: Text(
            description,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: forced && onForcedChanged != null
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                  fontWeight: forced ? FontWeight.w600 : FontWeight.w400,
                ),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 320) {
          return Column(children: [dropdown, checkbox]);
        }
        return Row(
          children: [
            Expanded(child: dropdown),
            const SizedBox(width: 12),
            Expanded(child: checkbox),
          ],
        );
      },
    );
  }
}
