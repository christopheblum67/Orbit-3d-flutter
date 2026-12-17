/// Clés de stockage locales du matchmaking, propres à chaque profil.
///
/// Centralisées pour que l'écriture, la lecture et la purge d'un profil
/// supprimé partagent exactement le même format.
const String kDismissedRecosFlag = 'dismissed_recos';
const String kSeenRecosFlag = 'seen_recos';

/// Clé (boîte `settings`) des recommandations retirées / déjà vues.
String recoFlagSettingKey(String flag, String profileId) =>
    '${flag}_$profileId';

const List<String> kMatchmakingSnapshotKinds = ['movies', 'series'];

/// Clé (SharedPreferences) du dernier classement affiché pour un profil.
String matchmakingSnapshotPrefsKey(String profileId, String kind) =>
    'mm_snap_${profileId}_$kind';
