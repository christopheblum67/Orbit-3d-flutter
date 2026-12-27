import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:orbit_3d_flutter/core/utils/safe_async.dart';

/// Profil de lecture appliqué selon la capacité de l'appareil.
enum DeviceProfile {
  eco,
  standard,
  ultra;

  String get label => switch (this) {
        DeviceProfile.eco => 'Économique',
        DeviceProfile.standard => 'Standard',
        DeviceProfile.ultra => 'Ultra',
      };

  /// Les grilles 3D (EPG, effervescences) sont désactivées en Eco.
  bool get disable3D => this == DeviceProfile.eco;

  DeviceProfile? fromStoredName(String? name) {
    for (final p in DeviceProfile.values) {
      if (p.name == name) return p;
    }
    return null;
  }
}

/// Moteur de rendu de Flutter sur Android, choisi au diagnostic (premier
/// démarrage ou Réglages › Profil appareil & Diagnostic) et appliqué au
/// démarrage suivant de l'application.
enum RenderEngine {
  skia,
  impeller;

  /// Skia sur les appareils modestes (profil Eco), Impeller ailleurs.
  ///
  /// Mesuré sur une TV de 2 Go (profil Eco), défilement des Films :
  /// ≈ 30 fps en Skia contre ≈ 25 fps en Impeller, 1re image 0,7 s contre
  /// 1,8 s, pour ≈ +60 à 80 Mo de mémoire. Le démarrage natif applique la
  /// même règle (RAM < 3 Go) tant qu'aucun choix n'est enregistré.
  static RenderEngine forProfile(DeviceProfile profile) =>
      profile == DeviceProfile.eco ? RenderEngine.skia : RenderEngine.impeller;

  static RenderEngine? fromStoredName(String? name) {
    for (final e in RenderEngine.values) {
      if (e.name == name) return e;
    }
    return null;
  }

  String get label => switch (this) {
        RenderEngine.skia => 'Skia',
        RenderEngine.impeller => 'Impeller',
      };
}

/// Nature de la connexion réseau au moment du diagnostic.
enum ConnectionKind { ethernet, wifi, mobile, other, none }

/// Bilan matériel collecté par [HardwareDetectorService].
class HardwareSpecs {
  const HardwareSpecs({
    required this.deviceName,
    required this.brand,
    required this.isTv,
    required this.isPhysicalDevice,
    required this.totalRamMb,
    required this.lowRam,
    required this.sdkInt,
    required this.connection,
    required this.recommendedProfile,
    this.chipset = '',
    this.activeRenderer,
  });

  final String deviceName;
  final String brand;
  final bool isTv;
  final bool isPhysicalDevice;
  final int totalRamMb;
  final bool lowRam;
  final int sdkInt;
  final ConnectionKind connection;
  final DeviceProfile recommendedProfile;
  final String chipset;

  /// Moteur de rendu avec lequel l'application tourne actuellement (`null` si
  /// le canal natif est indisponible).
  final RenderEngine? activeRenderer;

  RenderEngine get recommendedRenderer =>
      RenderEngine.forProfile(recommendedProfile);

  String get memoryLabel => totalRamMb > 0
      ? (totalRamMb >= 1024
          ? '${(totalRamMb / 1024).toStringAsFixed(1)} Go'
          : '$totalRamMb Mo')
      : 'Inconnue';

  String get connectionLabel => switch (connection) {
        ConnectionKind.ethernet => 'Ethernet',
        ConnectionKind.wifi => 'Wi-Fi',
        ConnectionKind.mobile => 'Réseau mobile',
        ConnectionKind.other => 'Autre',
        ConnectionKind.none => 'Hors ligne',
      };
}

/// Détecte la configuration matérielle de l'appareil et recommande un
/// profil de lecture parmi Eco / Standard / Ultra.
///
/// La mémoire totale provient du canal natif « orbit/hardware »
/// (ActivityManager.MemoryInfo) : device_info_plus n'expose pas la RAM totale.
class HardwareDetectorService {
  HardwareDetectorService._();

  static const MethodChannel _memoryChannel = MethodChannel('orbit/hardware');

  static bool _isTv(AndroidDeviceInfo info) =>
      info.systemFeatures.contains('android.software.leanback');

  static Future<bool> isTv() async =>
      _isTv(await DeviceInfoPlugin().androidInfo);

  /// Enregistre le moteur de rendu à utiliser au prochain démarrage (lu par
  /// `MainActivity` avant la création du moteur Flutter). N'attend pas plus de
  /// 2 s : un canal muet ne doit pas bloquer la validation du diagnostic.
  static Future<void> setRenderEngine(RenderEngine engine) async {
    await safeAsync<Object?>(
      () => _memoryChannel.invokeMethod<Object?>(
        'setRenderer',
        {'engine': engine.name},
      ).timeout(const Duration(seconds: 2)),
      context: 'HardwareDetectorService.setRenderEngine',
    );
  }

  static Future<HardwareSpecs> analyze() async {
    final android = DeviceInfoPlugin().androidInfo;
    String deviceName = 'Appareil Android';
    String brand = '';
    var isTv = false;
    var isPhysical = true;
    var sdkInt = 0;
    var totalRamMb = 0;
    var lowRam = false;
    var chipset = '';

    final info = (await safeAsync<AndroidDeviceInfo>(
      () => android,
      context: 'HardwareDetectorService.analyze.deviceInfo',
    ))
        .valueOrNull;
    if (info != null) {
      deviceName = '${info.brand} ${info.model}'.trim();
      brand = info.brand;
      isTv = _isTv(info);
      isPhysical = info.isPhysicalDevice;
      sdkInt = info.version.sdkInt;
      chipset = '${info.hardware} ${info.board}';
    }
    // Diagnostic non bloquant : valeurs par défaut conservées.

    final memory = (await safeAsync<Map<Object?, Object?>?>(
      () async =>
          await _memoryChannel.invokeMethod<Map<Object?, Object?>>('getMemory'),
      context: 'HardwareDetectorService.analyze.memory',
    ))
        .valueOrNull;
    if (memory != null) {
      totalRamMb = (memory['totalMb'] as num?)?.toInt() ?? 0;
      lowRam = memory['lowRam'] as bool? ?? false;
    }
    // Canal natif indisponible (émulateur/tests) : on gère sans.

    final renderer = (await safeAsync<Map<Object?, Object?>?>(
      () async =>
          await _memoryChannel.invokeMethod<Map<Object?, Object?>>('getRenderer'),
      context: 'HardwareDetectorService.analyze.renderer',
    ))
        .valueOrNull;
    final activeRenderer =
        RenderEngine.fromStoredName(renderer?['active'] as String?);
    var connection = ConnectionKind.none;
    final results = (await safeAsync<List<ConnectivityResult>>(
      () => Connectivity().checkConnectivity(),
      context: 'HardwareDetectorService.analyze.connectivity',
    ))
        .valueOrNull;
    if (results != null && results.isNotEmpty) {
      connection = switch (results.first) {
        ConnectivityResult.ethernet => ConnectionKind.ethernet,
        ConnectivityResult.wifi => ConnectionKind.wifi,
        ConnectivityResult.mobile => ConnectionKind.mobile,
        _ => ConnectionKind.other,
      };
    }
    // Pas de connexion mesurable : type « none » conservé.

    return HardwareSpecs(
      deviceName: deviceName,
      brand: brand,
      isTv: isTv,
      isPhysicalDevice: isPhysical,
      totalRamMb: totalRamMb,
      lowRam: lowRam,
      sdkInt: sdkInt,
      connection: connection,
      chipset: chipset,
      activeRenderer: activeRenderer,
      recommendedProfile: _recommend(
        totalRamMb: totalRamMb,
        lowRam: lowRam,
        isTv: isTv,
        connection: connection,
      ),
    );
  }

  /// Règle de recommandation :
  /// - RAM < 3 Go ou appareil « low RAM » -> Eco ;
  /// - RAM >= 6 Go + connexion filaire/formidable (Wi-Fi) -> Ultra ;
  /// - sinon -> Standard.
  static DeviceProfile _recommend({
    required int totalRamMb,
    required bool lowRam,
    required bool isTv,
    required ConnectionKind connection,
  }) {
    if (lowRam || (totalRamMb > 0 && totalRamMb < 3072)) {
      return DeviceProfile.eco;
    }
    if (totalRamMb >= 6144 &&
        (connection == ConnectionKind.ethernet ||
            connection == ConnectionKind.wifi)) {
      return DeviceProfile.ultra;
    }
    return DeviceProfile.standard;
  }
}
