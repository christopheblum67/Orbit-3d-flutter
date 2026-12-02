# Orbit 1.0.27 (build 28) — version fiable de référence

Version installée et validée sur la TV « BeyondTV » (TCL, Android 11, 1920x1080, ABI `armeabi-v7a`), publiée le 2026-12-01 sur GitHub.

## Source de vérité

- Release GitHub : `v1.0.27+28` (asset `orbit-3d-universal.apk`).
- Code source exact : tag Git `v1.0.27+28` = commit `85d5455be5e8326780026f957db550df6f8a7b31` (`pubspec.yaml` en `1.0.27+28`, 1548 fichiers). Récupérer avec `git fetch origin --tags` puis `git checkout v1.0.27+28`.
- Ce commit n'est PAS dans l'historique de `main` ; ne pas partir de `main` pour toute modification destinée à la TV.
- L'APK de la release **est** la référence. Pour revenir à cette version :
  `adb -s <ip>:5555 install -r -d orbit-3d-universal.apk` (téléchargée depuis la release `v1.0.27+28`).

## Intégrité

| Élément | Valeur |
|---|---|
| Fichier | `orbit-3d-universal.apk` |
| Taille | 110 042 193 octets |
| SHA-256 | `b27a8cbe24c8f1986ee462d98d98b4f4a3ff57081394a3a7ea59f87874ecf3a0` |
| Identique à l'APK extraite de la TV | oui (hash identique) |
| Signataire | `CN=Orbit3D, OU=Mobile, O=Orbit, C=FR` |
| Certificat SHA-256 | `856837ba79570f2bc2658766880e8fceb112439418b9c96554abe2428446fb2a` |
| Certificat SHA-1 | `c49556435b43eb016c984c2e98b329b6723c8a17` |

Toute mise à jour doit être signée avec ce certificat, sinon Android refuse l'installation.

## Paquet

- `applicationId` : `orbit.app` (namespace Kotlin : `com.example.orbit_3d_flutter`).
- `versionName` 1.0.27, `versionCode` 28, minSdk 24, targetSdk 36, compileSdk 36.
- Libellé : « Orbit IPTV ». Activité : `com.example.orbit_3d_flutter.MainActivity` (lanceur mobile + Leanback/TV, widget d'application).
- ABI : `arm64-v8a`, `armeabi-v7a`, `x86_64` (7 bibliothèques natives chacune : `libapp.so`, `libflutter.so`, `libdartjni.so`, `libbarhopper_v3.so`, `libdatastore_shared_counter.so`, `libimage_processing_util_jni.so`, `libsurface_util_jni.so`). La règle « jamais retirer une ABI » s'applique.
- 875 entrées dans l'APK ; `classes.dex` ≈ 10,06 Mo, `classes2.dex` ≈ 0,19 Mo.
- Assets Flutter : 26 icônes, 345 images (dont la collection d'avatars), polices Material, shaders `ink_sparkle` et `stretch_effect`, `assets/config/default.env` (161 octets).

## Permissions

INTERNET, REQUEST_INSTALL_PACKAGES (mise à jour intégrée), CAMERA (facultative, non accordée sur la TV), FOREGROUND_SERVICE, FOREGROUND_SERVICE_MEDIA_PLAYBACK, WAKE_LOCK, CHANGE_WIFI_MULTICAST_STATE, ACCESS_NETWORK_STATE, USE_BIOMETRIC, USE_FINGERPRINT, RECEIVE_BOOT_COMPLETED, ainsi que les permissions des services Google (AD_ID, ADSERVICES, C2DM, GSF, install referrer).

Fonctionnalités matérielles déclarées (non requises) : caméra, autofocus, manette, écran tactile, Leanback, PiP. Requise : Wi-Fi.

## Installation sur la TV (2026-12-02)

- Première installation : 2026-11-03 ; mise à jour vers 1.0.27 le 2026-12-01.
- Paquet : `splits=[base]`, flags `HAS_CODE ALLOW_CLEAR_USER_DATA ALLOW_BACKUP LARGE_HEAP`.

## Mise à jour intégrée (contrat à respecter)

Le code de l'updater (historique git, `lib/services/github_update_service.dart`) impose :

- Interroge `releases/latest` du dépôt `christopheblum67/Orbit-3d-flutter`.
- Tag **strictement** de la forme `vX.Y.Z+N` (par ex. `v1.0.28+29`). Un tag comme `v1.0.27b+29` est refusé (`invalid_version`).
- Une version est proposée si `X.Y.Z` est supérieur, ou égal avec un build `N` supérieur au `versionCode` installé.
- Exactement un asset nommé `orbit-3d-universal.apk`, avec un digest `sha256:` fourni par GitHub, hébergé sur `github.com/christopheblum67/Orbit-3d-flutter/releases/download/`.
- La taille et le SHA-256 du fichier téléchargé sont vérifiés.

## Historique des essais du 2026-12-02 (à ne pas reprendre comme référence)

- Une construction depuis `main` (grilles style XCIPTV) a été publiée en `v1.0.28+29`. Elle ne repose pas sur la source de la 1.0.27 et a présenté des données incorrectes ; elle n'est pas une référence.
- Retour sur la TV à la 1.0.27 (`install -r -d`), vérifié : `versionName=1.0.27`, `versionCode=28`.
