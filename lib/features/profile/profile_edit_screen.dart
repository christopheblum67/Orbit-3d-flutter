import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import 'package:orbit_3d_flutter/core/constants/app_constants.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';
import 'package:orbit_3d_flutter/core/widgets/app_card.dart';
import 'package:orbit_3d_flutter/core/widgets/orbit_loading_cinematic.dart';
import 'package:orbit_3d_flutter/core/widgets/avatar_catalog.dart';
import 'package:orbit_3d_flutter/core/widgets/avatar_picker_grid.dart';
import 'package:orbit_3d_flutter/core/widgets/profile_avatar.dart';
import 'package:orbit_3d_flutter/core/widgets/dpad_scope.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_focus.dart';
import 'package:orbit_3d_flutter/core/widgets/tv_primary_button.dart';
import 'package:orbit_3d_flutter/features/profile/pin_pad_screen.dart';
import 'package:orbit_3d_flutter/features/settings/widgets/settings_widgets.dart';
import 'package:orbit_3d_flutter/models/user_profile.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/profile_pin.dart';
import 'package:orbit_3d_flutter/services/profile_pin_guard.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';

/// Sprint 3 — Création / Édition de profil :
/// - nom (formatté), préférences personnelles,
/// - avatar DiceBear par catégorie,
/// - protection par code PIN (pavé TV) pour Enfant/Expert.
///
/// Sprint 5 — abandon du masquage automatique : aucun contenu n'est masqué
/// par l'UI. Les booléens `hideAdultContent`/`hideViolentContent` du modèle
/// restent (compat données) mais ne sont plus édités ici.
class ProfileEditScreen extends ConsumerStatefulWidget {
  const ProfileEditScreen({
    super.key,
    this.profileId,
    this.returnToSettings = false,
  });

  /// Identifiant du profil à modifier (`null` = création).
  final String? profileId;

  /// Ouvert depuis Configuration : Enregistrer/Annuler y retournent.
  final bool returnToSettings;

  @override
  ConsumerState<ProfileEditScreen> createState() => ProfileEditScreenState();
}

class ProfileEditScreenState extends ConsumerState<ProfileEditScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _scrollController = ScrollController();
  late final FocusNode _nameFocus;
  final _firstGenreFocus = FocusNode(debugLabel: 'profile.firstGenre');
  final _saveFocus = FocusNode(debugLabel: 'profile.save');
  final _identityCardKey = GlobalKey();
  ProfileType _type = ProfileType.adult;
  String _selectedDiceBearCategory = 'characters';
  String? _remoteAvatarUrl;
  String? _pinHash;
  DateTime? _dateOfBirth;
  final List<String> _favoriteGenres = [];
  bool _saving = false;
  bool _hashingPin = false;
  bool _submitted = false;
  UserProfile? _loadedTarget;
  String? _pendingProfileId;

  /// Valeurs initiales du formulaire (pour la détection de modifications).
  String _baseName = '';
  ProfileType _baseType = ProfileType.adult;
  String _baseSelectedDiceBearCategory = 'characters';
  String? _baseRemoteAvatarUrl;
  String? _basePinHash;
  DateTime? _baseDateOfBirth;
  final List<String> _baseFavoriteGenres = [];

  /// `true` si le formulaire contient des modifications non sauvegardées
  /// (utilisé par la garde de retour « quitter sans sauvegarder ? »).
  bool get isDirty {
    if (_isEdit && _loadedTarget == null) return false;
    return _nameController.text.trim() != _baseName ||
        _type != _baseType ||
        _selectedDiceBearCategory != _baseSelectedDiceBearCategory ||
        _remoteAvatarUrl != _baseRemoteAvatarUrl ||
        _pinHash != _basePinHash ||
        _dateOfBirth != _baseDateOfBirth ||
        !_listEquals(_favoriteGenres, _baseFavoriteGenres);
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Propose la garde « quitter sans sauvegarder ? » si le formulaire est sale,
  /// puis quitte via [router.pop] si confirmé.
  Future<void> handleBack() async {
    if (!await confirmLeave() || !mounted) return;
    if (widget.returnToSettings) {
      context.go('/settings');
      return;
    }
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    }
  }

  void _exitAfterSave() {
    if (widget.returnToSettings) {
      context.go('/settings');
    } else {
      context.pop();
    }
  }

  Future<bool> _confirmDiscard() async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const _DiscardProfileDialog(),
    );
    return result ?? false;
  }

  /// Montre la boîte de dialogue « quitter sans sauvegarder ? » si le
  /// formulaire est sale et retourne si l'utilisateur confirme le départ.
  Future<bool> confirmLeave() async {
    if (!isDirty) return true;
    return _confirmDiscard();
  }

  static const _genreOptions = [
    'Action',
    'Aventure',
    'Animation',
    'Comédie',
    'Comédie romantique',
    'Drame',
    'Horreur',
    'Thriller',
    'Policier',
    'Crime',
    'Guerre',
    'Historique',
    'Western',
    'Sci-Fi',
    'Fantasy',
    'Super-héros',
    'Mystère',
    'Romance',
    'Musical',
    'Musique',
    'Biopic',
    'Documentaire',
    'Tournoi',
    'Enfants',
    'Famille',
    'Suspense',
    'Noir & Blanc',
    'Classique',
  ];

  String _genreLabel(AppLocalizations l, String genre) => switch (genre) {
        'Action' => l.genreAction,
        'Aventure' => l.genreAdventure,
        'Animation' => l.genreAnimation,
        'Comédie' => l.genreComedy,
        'Comédie romantique' => l.genreRomanticComedy,
        'Drame' => l.genreDrama,
        'Horreur' => l.genreHorror,
        'Thriller' => l.genreThriller,
        'Policier' => l.genreDetective,
        'Crime' => l.genreCrime,
        'Guerre' => l.genreWar,
        'Historique' => l.genreHistorical,
        'Western' => l.genreWestern,
        'Sci-Fi' => l.genreSciFi,
        'Fantasy' => l.genreFantasy,
        'Super-héros' => l.genreSuperheroes,
        'Mystère' => l.genreMystery,
        'Romance' => l.genreRomance,
        'Musical' => l.genreMusical,
        'Musique' => l.genreMusic,
        'Biopic' => l.genreBiopic,
        'Documentaire' => l.genreDocumentary,
        'Tournoi' => l.genreTournament,
        'Enfants' => l.genreChildren,
        'Famille' => l.genreFamily,
        'Suspense' => l.genreSuspense,
        'Noir & Blanc' => l.genreBlackWhite,
        'Classique' => l.genreClassic,
        _ => genre,
      };

  DateTime _defaultDateOfBirth() {
    final now = DateTime.now();
    return DateTime(now.year - 24, now.month, now.day);
  }

  bool get _isEdit => widget.profileId != null;

  bool _nameEditing = false;

  bool get _dpadMode => ref.read(tvModeNotifierProvider).enabled;

  @override
  void initState() {
    super.initState();
    _nameFocus = FocusNode(
      debugLabel: 'profile.name',
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        final isSelect = key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.select ||
            key == LogicalKeyboardKey.gameButtonA;
        // Au D-pad, le champ reste en lecture seule tant que l'utilisateur n'a
        // pas validé dessus : sinon le clavier à l'écran s'ouvre dès l'arrivée
        // du focus et capte les flèches, ce qui bloque l'accès aux avatars.
        if (_dpadMode && !_nameEditing && isSelect) {
          setState(() => _nameEditing = true);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp && (_dpadMode || !_nameEditing)) {
          if (node.focusInDirection(TraversalDirection.up)) {
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }
        final forward = Directionality.of(context) == TextDirection.rtl
            ? LogicalKeyboardKey.arrowLeft
            : LogicalKeyboardKey.arrowRight;
        if (_dpadMode && !_nameEditing && key == forward) {
          _scrollToNextSection();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowDown || isSelect) {
          setState(() => _nameEditing = false);
          _scrollToNextSection();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    )..addListener(() {
        if (!_nameFocus.hasFocus && _nameEditing && mounted) {
          setState(() => _nameEditing = false);
        }
      });
  }

  void _focusName() {
    _nameFocus.requestFocus();
    final target = _nameFocus.context;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 180),
      );
    }
  }

  void _scrollToNextSection() {
    if (_nameController.text.trim().isEmpty) {
      setState(() => _submitted = true);
      _nameFocus.requestFocus();
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!_scrollController.hasClients || !mounted) return;
      final cardContext = _identityCardKey.currentContext;
      final renderObject = cardContext?.findRenderObject();
      if (renderObject is! RenderBox) return;
      final cardBottom =
          renderObject.localToGlobal(Offset(0, renderObject.size.height)).dy;
      final targetOffset = (_scrollController.offset + cardBottom - 100)
          .clamp(0.0, _scrollController.position.maxScrollExtent)
          .toDouble();
      await _scrollController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
      if (mounted) _firstGenreFocus.requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _scrollController.dispose();
    _nameFocus.dispose();
    _firstGenreFocus.dispose();
    _saveFocus.dispose();
    super.dispose();
  }

  void _fillFromProfile(UserProfile profile) {
    if (_loadedTarget?.id == profile.id) return;
    _loadedTarget = profile;
    _nameController.text = profile.firstName;
    _type = profile.profileType;
    _dateOfBirth = profile.dateOfBirth;
    _favoriteGenres
      ..clear()
      ..addAll(profile.favoriteGenres);
    final raw = profile.avatarUrl.trim();
    _remoteAvatarUrl = raw.isNotEmpty &&
            !raw.startsWith(ProfileAvatar.legacyOrbitGradientPrefix)
        ? raw
        : null;
    final selectedAvatar = orbit3DAvatars.where(
      (avatar) => avatar.imageUrl == _remoteAvatarUrl,
    );
    if (selectedAvatar.isNotEmpty) {
      _selectedDiceBearCategory = selectedAvatar.first.category;
    }
    _pinHash = profile.hasPin ? profile.pinHash : null;
    _captureBaseline();
  }

  void _captureBaseline() {
    _baseName = _nameController.text.trim();
    _baseType = _type;
    _baseSelectedDiceBearCategory = _selectedDiceBearCategory;
    _baseRemoteAvatarUrl = _remoteAvatarUrl;
    _basePinHash = _pinHash;
    _baseDateOfBirth = _dateOfBirth;
    _baseFavoriteGenres
      ..clear()
      ..addAll(_favoriteGenres);
  }

  UserProfile _avatarPreviewProfile() {
    return UserProfile(
      id: 'preview',
      firstName: _nameController.text.trim().isEmpty
          ? '?'
          : _nameController.text.trim(),
      dateOfBirth: DateTime(2000),
      gender: 'Non spécifié',
      favoriteGenres: const [],
      avatarUrl: _remoteAvatarUrl ?? '',
    );
  }

  Future<void> _openPinPad() async {
    if (_hashingPin || _saving) return;
    final pin = await context.push<String>(
      '/profile/pin',
      extra: const PinPadArgs.set(),
    );
    if (pin == null || !mounted) return;
    final confirmation = await context.push<String>(
      '/profile/pin',
      extra: const PinPadArgs.set(confirmation: true),
    );
    if (confirmation == null || !mounted) return;
    if (pin != confirmation) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).profilePinMismatch),
        ),
      );
      return;
    }
    setState(() => _hashingPin = true);
    try {
      final hash = await ProfilePin.create(pin);
      if (mounted) {
        setState(() => _pinHash = hash);
      }
    } catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(
        exception: error,
        stack: stack,
        context: ErrorDescription('création du code PIN de profil'),
      ),);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).profilePinCreateFailed),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _hashingPin = false);
      }
    }
  }

  Future<void> _onPinSwitch(bool enable) async {
    if (_hashingPin || _saving) return;
    if (enable) {
      await _openPinPad();
    } else {
      setState(() => _pinHash = null);
    }
  }

  Future<void> _save() async {
    if (_hashingPin || _saving) return;
    final l = AppLocalizations.of(context);
    if (_formKey.currentState == null || !_formKey.currentState!.validate()) {
      setState(() => _submitted = true);
      _nameFocus.requestFocus();
      final focusContext = _nameFocus.context;
      if (focusContext != null) Scrollable.ensureVisible(focusContext);
      return;
    }
    setState(() => _saving = true);
    final result = await safeAsync(
      () async {
        final name = _nameController.text.trim();
        final avatarUrl = _remoteAvatarUrl ?? '';
        final now = DateTime.now();
        if (_isEdit) {
          final target = _loadedTarget;
          if (target == null) {
            setState(() => _saving = false);
            return;
          }
          final updated = target.copyWith(
            firstName: name,
            profileType: _type,
            avatarUrl: avatarUrl,
            dateOfBirth: _dateOfBirth ?? _defaultDateOfBirth(),
            favoriteGenres: List.of(_favoriteGenres),
            pinHash: _pinHash,
            clearPin: _pinHash == null,
            updatedAt: now,
          );
          final storage = ref.read(storageServiceProvider);
          if (target.pinHash != updated.pinHash) {
            try {
              await ref.read(profilePinGuardProvider).withUnlockedProfiles(
                    () async => [target.id],
                    () => storage.saveProfile(updated),
                  );
            } on ProfilePinLockedException {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l.profilePinsLocked)),
                );
                setState(() => _saving = false);
              }
              return;
            }
          } else {
            await storage.saveProfile(updated);
          }
          // Écriture disque : la garde arrive ligne 369, soit APRÈS les trois
          // lectures de `ref` qui suivent. Sur TV, quitter avec la télécommande
          // pendant l'écriture suffisait à le déclencher.
          if (!mounted) return;
          final current = ref.read(currentProfileProvider);
          if (current?.id == updated.id) {
            ref.read(currentProfileProvider.notifier).setUserProfile(updated);
            ref.read(profileTypeProvider.notifier).loadFromProfile(updated);
          }
          ref.invalidate(profilesProvider);
          _exitAfterSave();
          return;
        }

        final profiles =
            ref.read(profilesProvider).value ?? const <UserProfile>[];
        final maxAllowed =
            profiles.isEmpty ? 5 : profiles.first.maxProfilesAllowed;
        if (profiles.length >= maxAllowed) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(l.maxProfilesReached(maxAllowed)),
              ),
            );
          }
          setState(() => _saving = false);
          return;
        }

        final profile = UserProfile(
          id: const Uuid().v4(),
          firstName: name,
          dateOfBirth: _dateOfBirth ?? _defaultDateOfBirth(),
          gender: 'Non spécifié',
          favoriteGenres: List.of(_favoriteGenres),
          avatarUrl: avatarUrl,
          profileType: _type,
          pinHash: _pinHash,
          maxProfilesAllowed: maxAllowed,
        );
        await ref.read(storageServiceProvider).saveProfile(profile);
        if (!mounted) return;
        ref.invalidate(profilesProvider);
        _exitAfterSave();
      },
      context: '_save profile',
    );

    if (result.isFailure && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l.errorSaving)),
      );
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    // `showPin` vit dans `_buildBody` : c'est là que la section PIN est
    // insérée. Il existait aussi ici, en doublon, sans être lu — l'avertissement
    // d'analyse signalait cette copie morte, pas une fonctionnalité manquante.

    if (!_isEdit) return _scaffold(_buildBody());

    return _scaffold(
      ref.watch(profilesProvider).when(
            loading: () => const Center(child: OrbitDelayedLoadingIndicator()),
            error: (err, _) => Center(child: Text(l.errorGeneric(err))),
            data: (profiles) {
              UserProfile? target;
              for (final p in profiles) {
                if (p.id == widget.profileId) {
                  target = p;
                  break;
                }
              }
              if (target == null) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l.profileNotFound,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 12),
                      TvFocus(
                        autofocus: true,
                        onActivate: () => context.go('/profiles'),
                        child: FilledButton(
                          onPressed: () => context.go('/profiles'),
                          child: Text(l.chooseProfile),
                        ),
                      ),
                    ],
                  ),
                );
              }
              if (_loadedTarget?.id != target.id) {
                if (_pendingProfileId != target.id) {
                  final profile = target;
                  _pendingProfileId = profile.id;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted || widget.profileId != profile.id) return;
                    setState(() {
                      _pendingProfileId = null;
                      _fillFromProfile(profile);
                    });
                  });
                }
                return const Center(child: CircularProgressIndicator());
              }
              return _buildBody();
            },
          ),
    );
  }

  Widget _buildBody() {
    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
      children: [
        _buildAvatarSection(),
        const SizedBox(height: 16),
        _buildAvatarPickerCard(),
        const SizedBox(height: 8),
        _buildIdentityCard(),
        const SizedBox(height: 16),
        _buildPersonalAndTypeCard(),
        const SizedBox(height: 16),
        _buildPinSection(),
        const SizedBox(height: 8),
        _buildActions(),
      ],
    );
  }

  Widget _scaffold(Widget body) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? l.profileEditTitle : l.createProfile),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: l.profileBack,
          onPressed: handleBack,
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: DpadScope(child: Form(key: _formKey, child: body)),
          ),
        ),
      ),
    );
  }

  Widget _buildAvatarSection() {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return AppCard(
      padding: const EdgeInsets.all(20),
      color: Colors.transparent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final avatar = ValueListenableBuilder<TextEditingValue>(
            valueListenable: _nameController,
            builder: (context, value, _) => ProfileAvatar(
              profile: _avatarPreviewProfile(),
              size: 104,
            ),
          );
          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.profileAvatarTheme,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              Text(
                l.profileAvatarThemeHelp,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),
              _buildThemeSelector(),
            ],
          );
          if (constraints.maxWidth < 480) {
            return Column(children: [
              avatar,
              const SizedBox(height: 16),
              details,
            ],);
          }
          return Row(children: [
            avatar,
            const SizedBox(width: 20),
            Expanded(child: details),
          ],);
        },
      ),
    );
  }

  Widget _buildAvatarPickerCard() {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    return AppCard(
      padding: const EdgeInsets.all(20),
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.profileAvatars,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            l.profileCurrentTheme(
              avatarCategoryLabel(l, _selectedDiceBearCategory),
            ),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 16),
          AvatarPickerGrid(
            selectedImageUrl: _remoteAvatarUrl ?? '',
            onAvatarSelected: (url) => setState(() {
              _remoteAvatarUrl = url;
            }),
            categoryId: _selectedDiceBearCategory,
          ),
        ],
      ),
    );
  }

  Widget _buildThemeSelector() {
    final l = AppLocalizations.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final category in avatarCategoryIds.skip(1))
          _ProfileChoiceChip(
            label: avatarCategoryLabel(l, category),
            selected: _selectedDiceBearCategory == category,
            onTap: () => setState(() {
              _selectedDiceBearCategory = category;
            }),
          ),
      ],
    );
  }

  Widget _buildIdentityCard() {
    final l = AppLocalizations.of(context);
    final wideLayout = MediaQuery.sizeOf(context).width >= 900;
    return AppCard(
      key: _identityCardKey,
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListenableBuilder(
            listenable: ref.read(tvModeNotifierProvider),
            builder: (context, _) => TextFormField(
              controller: _nameController,
              focusNode: _nameFocus,
              maxLength: AppConstants.maxNameLength,
              autofocus: !_isEdit && !wideLayout,
              readOnly: _dpadMode && !_nameEditing,
              onTap: () {
                if (!_nameEditing) setState(() => _nameEditing = true);
              },
              textCapitalization: TextCapitalization.words,
              inputFormatters: [
                FilteringTextInputFormatter.allow(
                  RegExp(r"[\p{L}\p{N}\p{M}'’\-\s]", unicode: true),
                ),
                LengthLimitingTextInputFormatter(AppConstants.maxNameLength),
              ],
              decoration: InputDecoration(
                labelText: l.nameOrNickname,
                prefixIcon: const Icon(Icons.badge_outlined),
                border: const OutlineInputBorder(),
                errorText: _submitted && _nameController.text.trim().isEmpty
                    ? l.profileRequired
                    : null,
              ),
              onChanged: (_) {
                if (_submitted) setState(() {});
              },
              onEditingComplete: () {
                setState(() => _nameEditing = false);
                _scrollToNextSection();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonalAndTypeCard({Key? key}) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      key: key,
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.profileFavoriteMovieGenres,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            l.profileGenresHelp,
            style:
                textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (index, genre) in _genreOptions.indexed)
                _ProfileChoiceChip(
                  label: _genreLabel(l, genre),
                  compact: true,
                  distinctFocusColor: true,
                  focusNode: index == 0 ? _firstGenreFocus : null,
                  onUp: index == 0 ? _focusName : null,
                  selected: _favoriteGenres.contains(genre),
                  onTap: () => setState(() {
                    if (_favoriteGenres.contains(genre)) {
                      _favoriteGenres.remove(genre);
                    } else {
                      _favoriteGenres.add(genre);
                    }
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPinSection() {
    final l = AppLocalizations.of(context);
    return AppCard(
      color: Colors.transparent,
      child: Column(
        children: [
          SettingsSwitchTile(
            icon: Icons.pin_outlined,
            title: l.protectWithPin,
            subtitle: _pinHash != null
                ? (_pinHash == _basePinHash
                    ? l.profilePinActive
                    : l.profilePinPending)
                : l.profilePinRequest,
            value: _pinHash != null,
            onChanged: _onPinSwitch,
          ),
          if (_pinHash != null)
            SettingsActionTile(
              icon: Icons.pin,
              title: l.changePinCode,
              subtitle: l.enterNew4DigitPin,
              onTap: _openPinPad,
            ),
          if (_hashingPin)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(l.profilePinCreating),
            ),
        ],
      ),
    );
  }

  Widget _buildActions() {
    final l = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _saving || _hashingPin ? null : handleBack,
              icon: const Icon(Icons.close_rounded),
              label: Text(l.cancel),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: FilledButton.icon(
              focusNode: _saveFocus,
              onPressed: _saving || _hashingPin ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(
                _pinHash != null && _pinHash != _basePinHash
                    ? _isEdit
                        ? l.profileSaveActivate
                        : l.profileCreateActivate
                    : _isEdit
                        ? l.profileSaveAction
                        : l.profileCreateAction,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiscardProfileDialog extends StatefulWidget {
  const _DiscardProfileDialog();

  @override
  State<_DiscardProfileDialog> createState() => _DiscardProfileDialogState();
}

class _DiscardProfileDialogState extends State<_DiscardProfileDialog> {
  final _cancelFocus = FocusNode();
  final _confirmFocus = FocusNode();

  @override
  void dispose() {
    _cancelFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  Widget _directionalButton({
    required FocusNode target,
    required Widget child,
  }) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if ((event is KeyDownEvent || event is KeyRepeatEvent) &&
            (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
          target.requestFocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.exitWithoutSaving),
      content: Text(l.profileDiscardHelp),
      actions: [
        _directionalButton(
          target: _confirmFocus,
          child: TextButton(
            focusNode: _cancelFocus,
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
        ),
        _directionalButton(
          target: _cancelFocus,
          child: FilledButton(
            focusNode: _confirmFocus,
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(l.profileLeave),
          ),
        ),
      ],
    );
  }
}

/// Puces focales du pad, sélectionnables
/// et navigables au d-pad avec retour haptique.
class _ProfileChoiceChip extends StatefulWidget {
  const _ProfileChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.focusNode,
    this.onUp,
    this.compact = false,
    this.distinctFocusColor = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final VoidCallback? onUp;
  final bool compact;
  final bool distinctFocusColor;

  @override
  State<_ProfileChoiceChip> createState() => _ProfileChoiceChipState();
}

class _ProfileChoiceChipState extends State<_ProfileChoiceChip> {
  bool _focused = false;

  void _activate() {
    HapticFeedback.selectionClick();
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final distinctFocus = _focused && widget.distinctFocusColor;
    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (hasFocus) {
        if (hasFocus) HapticFeedback.selectionClick();
        setState(() => _focused = hasFocus);
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowUp &&
            widget.onUp != null) {
          widget.onUp!();
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA ||
                event.logicalKey == LogicalKeyboardKey.space)) {
          _activate();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: _activate,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: widget.compact
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
              : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: distinctFocus
                ? TvPrimaryButton.amber
                : widget.selected || _focused
                    ? scheme.primaryContainer
                    : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: distinctFocus
                  ? Colors.white
                  : widget.selected
                      ? scheme.primary
                      : _focused
                          ? scheme.tertiary
                          : scheme.outlineVariant,
              width: widget.selected ? 2 : (_focused ? 2 : 1),
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: (distinctFocus
                              ? TvPrimaryButton.amber
                              : scheme.tertiary)
                          .withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 5),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.selected) ...[
                Icon(
                  Icons.check_circle,
                  size: 17,
                  color: distinctFocus
                      ? Colors.black
                      : scheme.primary,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: widget.compact ? 13 : 13.5,
                    fontWeight: FontWeight.w700,
                    color: distinctFocus
                        ? Colors.black
                        : widget.selected || _focused
                            ? scheme.onPrimaryContainer
                            : scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
