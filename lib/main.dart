import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/date_symbol_data_local.dart';
// L'import ci-dessous (webview_flutter_android) charge et enregistre la
// plateforme Android WebView au démarrage (dartPluginClass), requis pour la
// vérification manuelle du fournisseur. Ne pas retirer l'import.
// ignore: unused_import
import 'package:webview_flutter/webview_flutter.dart';
// ignore: unused_import
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:orbit_3d_flutter/models/subscription.dart';
import 'package:orbit_3d_flutter/models/duration_adapter.dart';
import 'package:orbit_3d_flutter/models/user_profile.dart';
import 'package:orbit_3d_flutter/models/download.dart';
import 'package:orbit_3d_flutter/providers/providers.dart';
import 'package:orbit_3d_flutter/services/storage_service.dart';
import 'package:orbit_3d_flutter/services/favorites_service.dart';
import 'package:orbit_3d_flutter/services/metadata_cache_box.dart';
import 'package:orbit_3d_flutter/services/github_update_service.dart';
import 'package:orbit_3d_flutter/services/history_service.dart';
import 'package:orbit_3d_flutter/services/recently_watched_service.dart';
import 'package:orbit_3d_flutter/services/watched_episodes_service.dart';
import 'package:orbit_3d_flutter/services/playback_progress_service.dart';
import 'package:orbit_3d_flutter/services/cloud_sync/cloud_sync_mirror_store.dart';
import 'package:orbit_3d_flutter/core/services/media_library_manager.dart';
import 'package:orbit_3d_flutter/services/beta_config.dart';
import 'package:orbit_3d_flutter/drm/drm_provider.dart';
import 'package:orbit_3d_flutter/features/legal/legal_notice_screen.dart';

import 'package:orbit_3d_flutter/core/navigation/initial_route.dart';
import 'package:orbit_3d_flutter/core/utils/error_handler.dart';
import 'package:orbit_3d_flutter/core/utils/image_cache_config.dart';
import 'package:orbit_3d_flutter/core/utils/startup_trace.dart';
import 'package:orbit_3d_flutter/orbit_app.dart';

import 'package:orbit_3d_flutter/core/navigation/app_router.dart';
export 'package:orbit_3d_flutter/core/navigation/app_router.dart';
export 'package:orbit_3d_flutter/orbit_app.dart';

void main() {
  runZonedGuarded(
    _bootstrap,
    (error, stackTrace) {
      ErrorHandler.instance
          .handleError(error, stackTrace: stackTrace, context: 'Zone');
    },
  );
}

Future<void> _bootstrap() async {
  StartupTrace.mark('bootstrap');
  WidgetsFlutterBinding.ensureInitialized();
  configureOrbitImageCache(defaultTargetPlatform);

  // Capture globales installées le plus tôt possible (erreurs cadre + isolate).
  ErrorHandler.instance.setupGlobalErrorHandling();
  // Crashlytics init non bloquant (release/profil uniquement).
  unawaited(ErrorHandler.instance.initCrashlytics());
  // L'import de webview_flutter_android enregistre (dartPluginClass) la
  // plateforme Android WebView automatiquement, nécessaire au déblocage
  // Cloudflare. Ne pas supprimer cet import.
  // Le fichier de configuration local est ignoré par Git et facultatif.
  await safeAsync(
    () => dotenv.load(
      fileName: 'assets/config/runtime.env',
      isOptional: true,
    ),
    context: 'dotenv.load',
    fallbackValue: null,
  );
  StartupTrace.mark('dotenv');
  await Hive.initFlutter();
  StartupTrace.mark('hive_init');
  Hive.registerAdapter<Subscription>(SubscriptionAdapter());
  Hive.registerAdapter<SubscriptionType>(SubscriptionTypeAdapter());
  Hive.registerAdapter<TestResultStatus>(TestResultStatusAdapter());
  Hive.registerAdapter<DownloadStatus>(DownloadStatusAdapter());
  Hive.registerAdapter<DownloadProgress>(DownloadProgressAdapter());
  Hive.registerAdapter<DownloadTask>(DownloadTaskAdapter());
  // `DownloadTask.estimatedTimeRemaining` est un `Duration` : sans cet
  // adaptateur, Hive refuse la tâche à l'écriture (« Cannot write, unknown
  // type: Duration »). Constaté en écrivant une vraie tâche dans un test.
  Hive.registerAdapter<Duration>(DurationAdapter());
  // Le home formate l'heure et la date dans la langue de l'interface : les
  // symboles de chaque langue gérée doivent être initialisés, sinon format()
  // lève DateFormat/LocaleDataException et l'accueil ne rend rien.
  for (final locale in const ['fr_FR', 'en', 'es', 'de', 'it', 'ar']) {
    await safeAsync(
      () => initializeDateFormatting(locale),
      context: 'initializeDateFormatting($locale)',
      fallbackValue: null,
    );
  }
  final storageService = StorageService();
  StartupTrace.mark('date_formats');
  await storageService.init();
  StartupTrace.mark('storage');
  final favoritesService = FavoritesService();
  await favoritesService.init();
  final historyService = HistoryService();
  await historyService.init();
  final recentlyWatchedService = RecentlyWatchedService();
  await recentlyWatchedService.init();
  final watchedEpisodesService = WatchedEpisodesService();
  await watchedEpisodesService.init();
  final playbackProgressService = PlaybackProgressService();
  await playbackProgressService.init();
  final cloudSyncMirrorStore = CloudSyncMirrorStore();
  await cloudSyncMirrorStore.init();
  final mediaLibraryManager = MediaLibraryManager();
  await mediaLibraryManager.init([]);
  StartupTrace.mark('services');

  await BetaConfig.applyIfNeeded();
  // S'assure qu'un éventuel abonnement issu des préférences (source par défaut)
  // est présent en Hive avant de décider de la route de démarrage.
  await storageService.migrateFromSharedPreferences();
  final restoredProfile = await _restoreLastProfile(storageService);
  final onboardingDone = storageService.getSetting('onboarding_done') == true;
  final legalNoticeDone =
      storageService.getSetting(kLegalNoticeDoneKey) == true;
  routerInitialLocation = initialRouteFor(
    onboardingDone: onboardingDone,
    legalNoticeDone: legalNoticeDone,
  );

  final activeSubscriptionId = storageService.getActiveSubscriptionSync()?.id;
  // Réglage devenu commun à l'appareil : à défaut de valeur enregistrée, on
  // reprend celle de l'ancien réglage par profil.
  final quickStart = await loadStoredQuickStart() ??
      restoredProfile?.quickStartEnabled ??
      false;
  final lastRefresh =
      activeSubscriptionId == null || activeSubscriptionId.isEmpty
          ? null
          : await loadLastRefresh(subscriptionId: activeSubscriptionId);

  StartupTrace.mark('before_runApp');
  runApp(
    ProviderScope(
      observers: [StartupProviderObserver()],
      overrides: [
        storageServiceProvider.overrideWithValue(storageService),
        favoritesServiceProvider.overrideWithValue(favoritesService),
        historyServiceProvider.overrideWithValue(historyService),
        recentlyWatchedServiceProvider
            .overrideWithValue(recentlyWatchedService),
        watchedEpisodesServiceProvider
            .overrideWithValue(watchedEpisodesService),
        playbackProgressServiceProvider
            .overrideWith((ref) => playbackProgressService),
        mediaLibraryManagerProvider.overrideWithValue(mediaLibraryManager),
        currentProfileProvider
            .overrideWithBuild((ref, notifier) => restoredProfile),
        lastRefreshTimestampProvider
            .overrideWithBuild((ref, notifier) => lastRefresh),
        quickStartProvider.overrideWithBuild((ref, notifier) => quickStart),
        licenseManagerProvider.overrideWithValue(LicenseManager()),
        licenseCacheProvider.overrideWithValue(licenseCache),
        drmManagerProvider
            .overrideWithValue(DrmManager(licenseManager: LicenseManager())),
        widevineDelegateProvider.overrideWithValue(
          WidevineDelegate(licenseManager: LicenseManager()),
        ),
      ],
      child: const OrbitApp(),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    StartupTrace.mark('first_frame');
    StartupTrace.watchStalls();
    StartupTrace.watchFrames();
    // Le cache de métadonnées (TMDB, OMDb, TVmaze) met plusieurs secondes à
    // s'ouvrir sur une TV : on le fait ici, pendant que l'utilisateur choisit
    // son profil, plutôt qu'à l'ouverture de Films.
    Timer(const Duration(milliseconds: 1500), () {
      unawaited(MetadataCacheBox.open());
      unawaited(GithubUpdateService.deleteDownloadedApk());
    });
  });
}

Future<UserProfile?> _restoreLastProfile(StorageService storage) async {
  final lastId = storage.getSetting('last_profile_id') as String?;
  if (lastId == null || lastId.isEmpty) return null;
  final profiles = await storage.getProfiles();
  for (final profile in profiles) {
    if (profile.id == lastId) return profile.hasPin ? null : profile;
  }
  return null;
}
