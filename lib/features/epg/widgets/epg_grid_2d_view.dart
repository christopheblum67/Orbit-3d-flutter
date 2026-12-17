import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerScaleEvent;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/epg_program.dart';
import 'package:orbit_3d_flutter/core/utils/epg_day_window.dart';
import 'package:orbit_3d_flutter/core/utils/logger_service.dart';
import 'package:orbit_3d_flutter/features/epg/replay_utils.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_timeline.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_timeline_controller.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_row_diagnostics.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_mini_program_bar.dart';
import 'package:orbit_3d_flutter/features/epg/widgets/epg_scroll_gesture.dart';

part 'epg_grid_2d_painters.dart';

/// Grille EPG haute performance avec CustomPainter (canvas unique).
///
/// Règle anti-ANR / anti-crash :
/// - **Aucun `setState` pendant les gestes** : hover, ligne "maintenant" et
///   défilement horizontal repaintent via des `ValueNotifier` écoutés par le
///   painter (`repaint:`), pas via un rebuild du widget (l'ancien code
///   rebuildait grille + en-têtes + cache à CHAQUE `onPointerMove`, saturant
///   le thread UI des box TV → freeze/ANR).
/// - **Cache de rendu recalculé uniquement si les données changent**
///   (signature channels + nombre de programmes + zoom), pas à chaque build.
/// - **Culling** : seules les barres visibles dans le viewport sont dessinées
///   (pas de `TextPainter` pour les programmes hors écran).
/// - Les programmes terminés des chaînes DVR affichent un badge « REPLAY »,
///   et un **appui court** sur une barre émet `onProgramTap(program, channel)`.
/// - Un **appui long** sur le nom de la chaîne émet `onChannelLongPress(channel)`.
class EpgGrid2DView extends StatefulWidget {
  final List<String> channels;
  final Map<String, List<EPGProgram>> epgData;
  final DateTime? gridStartTime;
  final double pixelsPerMinute;
  final Function(EPGProgram, String)? onProgramTap;
  final Function(String)? onChannelTap;
  final Function(String)? onChannelLongPress;
  final EpgTimelineController? timelineController;
  final bool isTv;

  /// Noms des chaînes supportant le replay/DVR : leurs programmes terminés
  /// affichent un badge « REPLAY » dans la grille.
  final Set<String> replayChannels;

  /// Noms des chaînes en cours de chargement EPG : affichent un indicateur
  /// de chargement dans la colonne des noms.
  final Set<String> loadingChannels;

  /// Vrai pendant le premier chargement : les lignes sans données s'affichent
  /// en squelette (blocs fantômes) plutôt qu'en « aucune donnée ».
  final bool loading;

  const EpgGrid2DView({
    super.key,
    required this.channels,
    required this.epgData,
    this.gridStartTime,
    this.pixelsPerMinute = 4.0,
    this.onProgramTap,
    this.onChannelTap,
    this.onChannelLongPress,
    this.timelineController,
    this.isTv = false,
    this.replayChannels = const {},
    this.loadingChannels = const {},
    this.loading = false,
  });

  @override
  State<EpgGrid2DView> createState() => EpgGrid2DViewState();
}

/// Cellule désignée au D-pad dans la grille EPG.
///
/// Identité STABLE (`channelIndex`, `start`) plutôt qu'une référence à un
/// `_RenderProgram` : le cache de rendu est reconstruit (zoom, nouvelles
/// données) et les objets qu'il contient sont alors remplacés, alors que le
/// couple (chaîne, début de programme) reste vrai. L'égalité structurelle des
/// records fait le reste : le `ValueNotifier` ne notifie que sur changement
/// réel, donc le painter ne repeint pas pour rien.
typedef _GridFocusCell = ({int channelIndex, DateTime? start});

class EpgGrid2DViewState extends State<EpgGrid2DView> {
  late Timer _timer;
  final ScrollController _verticalController = ScrollController();

  /// Défilement vertical de la colonne des noms de chaînes.
  ///
  /// Suit [_verticalController] par recopie d'offset : les deux colonnes
  /// doivent rester alignées, mais un `ScrollController` ne peut servir qu'à
  /// une seule vue. [_syncingVertical] empêche la recopie de se reboucle.
  final ScrollController _namesVerticalController = ScrollController();
  bool _syncingVertical = false;
  late EpgTimelineController _timelineController;
  bool _ownsTimelineController = false;

  // Repaints ciblés (pas de rebuild du widget) :
  final ValueNotifier<Offset?> _hoverPosition = ValueNotifier<Offset?>(null);
  final ValueNotifier<double> _horizontalOffset = ValueNotifier<double>(0);
  Offset? _tapDownPos;
  DateTime? _tapDownTime;

  /// Cellule désignée au D-pad (télécommande TV) — voir [_onGridKey].
  ///
  /// Ce n'est PAS un `FocusNode` par cellule : la grille est virtualisée
  /// (628 chaînes × N programmes) et peinte au canvas, donc plusieurs milliers
  /// de nœuds de focus tueraient la mémoire et le layout — exactement le
  /// chemin qui menait aux ANR. On ne garde qu'une cellule LOGIQUE, désignée
  /// par son identité (chaîne + début de programme), que le painter met en
  /// évidence. La navigation repeint via ce `ValueNotifier`, sans rebuild.
  final ValueNotifier<_GridFocusCell?> _focusCell =
      ValueNotifier<_GridFocusCell?>(null);
  DateTime? _focusAnchorTime;

  /// Le focus clavier est porté par la grille ENTIÈRE (un seul nœud).
  final FocusNode _gridFocusNode = FocusNode(debugLabel: 'EpgGrid2D');

  late DateTime _gridStartTime;
  late double _pixelsPerMinute;

  // Cache des programmes rendus (index par channel -> liste de _RenderProgram)
  Map<String, List<_RenderProgram>> _renderCache = {};
  int _dataSignature = -1;

  /// Incrémenté à chaque reconstruction du cache de rendu, et écouté par les
  /// painters pour se repeindre.
  ///
  /// C'est le seul canal qui atteint une ligne déjà construite : `setState`
  /// reconstruirait le `ListView` entier, et le painter seul n'a pas accès au
  /// cycle de vie du widget.
  final ValueNotifier<int> _dataRevision = ValueNotifier<int>(0);

  /// Révision du cache de rendu, exposée pour les tests.
  ///
  /// C'est le mécanisme qui a été corrigé : sans cet incrément, les lignes déjà
  /// construites ne se repeignaient pas et la grille restait vide malgré les
  /// données chargées. Un test qui vérifie qu'il change quand [epgData] change
  /// protège exactement cette correction.
  @visibleForTesting
  int get debugDataRevision => _dataRevision.value;

  /// Nombre de programmes effectivement remis au painter, par chaîne.
  ///
  /// Exposé pour les tests parce que c'est le point de rupture historique :
  /// les données arrivaient bien (les logs le confirmaient) et la révision
  /// changeait, mais le cache handed au painter restait vide — donc aucun bloc.
  /// Vérifier seulement la révision ne prouve pas que les programmes
  /// atteignent l'écran.
  @visibleForTesting
  int debugProgramCount(String channelName) =>
      _renderCache[channelName]?.length ?? 0;

  /// Chaînes pour lesquelles aucun programme n'a été rendu.
  @visibleForTesting
  List<String> get debugChannelsWithoutPrograms => [
        for (final ch in widget.channels)
          if ((_renderCache[ch]?.length ?? 0) == 0) ch,
      ];

  @override
  void initState() {
    super.initState();
    _gridStartTime = widget.gridStartTime ??
        // Repli sur minuit, et plus sur « maintenant moins 1 h » : l'axe doit
        // correspondre à la fenêtre de données servie par `EpgDayWindow`, sinon
        // un programme est placé à deux heures différentes selon l'écran. La grille se
        // replace sur l'heure courante juste après (`_scrollToCurrentTime`).
        EpgDayWindow.ofNow().start;
    _pixelsPerMinute = widget.pixelsPerMinute;

    if (widget.timelineController != null) {
      _timelineController = widget.timelineController!;
      // La grille fait autorite sur l'ORIGINE temporelle et l'ecrit dans le
      // controleur : les programmes sont poses avec `_gridStartTime`, donc la
      // ligne « maintenant » doit lire la meme origine.
      //
      // Le ZOOM n'est en revanche PAS ecrit ici. Le controleur peut porter un
      // zoom deja choisi par l'utilisateur, et le remettre a
      // `widget.pixelsPerMinute` (une constante 4,0 cote ecran EPG) annulerait
      // ce choix des le premier build.
      _timelineController.gridStartTime = _gridStartTime;
      _pixelsPerMinute = _timelineController.pixelsPerMinuteValue;
    } else {
      _timelineController = EpgTimelineController(
        gridStartTime: _gridStartTime,
        pixelsPerMinute: _pixelsPerMinute,
      );
      _ownsTimelineController = true;
    }
    _timelineController.scheduledJump.addListener(_consumeJump);
    // Listener nommé, retiré en symétrie dans `dispose()`.
    //
    // La closure anonyme était irrattrapable : impossible de la retirer, donc
    // elle retenait ce State — donc `_renderCache`, le cache de rendu de
    // TOUTES les chaînes × TOUS les programmes, l'objet le plus lourd de
    // l'écran. Et comme `EpgScreen` recrée la grille à chaque changement de
    // catégorie, la fuite se cumulait à chaque navigation.
    _timelineController.targetedChannel.addListener(_onTargetedChannel);

    // La colonne des noms suit le défilement vertical de la grille. Recopie
    // d'offset, pas partage de controller : Flutter n'autorise qu'une position
    // de défilement par controller, et le partage faisait désynchroniser les
    // deux colonnes.
    _verticalController.addListener(_syncNamesColumn);

    // Mise à jour de la ligne "maintenant" sans rebuild du widget.
    _timer = Timer.periodic(const Duration(minutes: 1), (timer) {
      _timelineController.now.value = DateTime.now();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Une position mémorisée (retour d'une autre catégorie) prime sur le
      // recentrage : l'utilisateur revient où il était, au lieu de sauter sur
      // l'heure courante à chaque changement de catégorie.
      if (_timelineController.hasSavedScroll) {
        _restoreScrollOffsets();
      } else {
        _scrollToCurrentTime();
      }
    });
  }

  @override
  void didUpdateWidget(covariant EpgGrid2DView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.gridStartTime != null &&
        widget.gridStartTime != oldWidget.gridStartTime) {
      _gridStartTime = widget.gridStartTime!;
      _timelineController.gridStartTime = _gridStartTime;
    }
    // `widget.pixelsPerMinute` n'est PAS relu ici : c'est une valeur
    // INITIALE, pas une source de verite. L'ecran EPG le passe en dur a
    // `defaultPixelsPerMinute`, donc le relire a chaque reconstruction
    // ecrasait le zoom de l'utilisateur : le cache repartait a 4,0 px/min
    // pendant que l'axe et la ligne rouge gardaient l'autre echelle, et le
    // contenu glissait sous le repere horaire.
    //
    // Le controleur est l'unique proprietaire du zoom : `_zoomBy` y ecrit, la
    // grille s'y lit.
    _pixelsPerMinute = _timelineController.pixelsPerMinuteValue;
    _rebuildRenderCache();
    if (_gridFocusNode.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _gridFocusNode.hasFocus) _ensureFocusCell();
      });
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    // Mémorise la position AVANT de libérer `_horizontalOffset`/le contrôleur
    // vertical : c'est ici que le défilement survit au changement de catégorie
    // (la grille est détruite puis recréée).
    _timelineController.saveScrollOffsets(
      horizontal: _horizontalOffset.value,
      vertical:
          _verticalController.hasClients ? _verticalController.offset : 0.0,
    );
    _timelineController.scheduledJump.removeListener(_consumeJump);
    // Symétrique de l'abonnement. Sans cette ligne, chaque changement de
    // catégorie de chaîne empilait un State et son cache de rendu.
    //
    // Le contrôleur, lui, n'est PAS disposé : `EpgScreen` le crée et le
    // partage, donc il survit à cette grille — c'est bien ce qui rendait la
    // fuite silencieuse.
    _timelineController.targetedChannel.removeListener(_onTargetedChannel);
    if (_ownsTimelineController) {
      _timelineController.dispose();
    }
    _hoverPosition.dispose();
    _horizontalOffset.dispose();
    _dataRevision.dispose();
    _focusCell.dispose();
    _gridFocusNode.dispose();
    _verticalController.removeListener(_syncNamesColumn);
    _verticalController.dispose();
    _namesVerticalController.dispose();
    super.dispose();
  }

  /// Recopie l'offset vertical de la grille sur la colonne des noms.
  ///
  /// Le drapeau [_syncingVertical] est indispensable : sans lui, chaque
  /// notification de la colonne déclencherait la recopie inverse, et les deux
  /// colonnes se vérifieraient l'une l'autre indéfiniment.
  void _syncNamesColumn() {
    if (_syncingVertical) return;
    if (!_verticalController.hasClients ||
        !_namesVerticalController.hasClients) {
      return;
    }
    final target = _verticalController.offset;
    if ((_namesVerticalController.offset - target).abs() < 0.5) return;
    _syncingVertical = true;
    _namesVerticalController.jumpTo(target);
    _syncingVertical = false;
  }

  void _consumeJump() {
    final target = _timelineController.scheduledJump.value;
    if (target == null) return;
    _timelineController.clearJump();
    _scrollToTime(target);
  }

  /// Cible demandée par la headbar ou la frise (télécommande).
  ///
  /// Nommé pour pouvoir être retiré dans [dispose] : voir l'abonnement.
  void _onTargetedChannel() {
    final name = _timelineController.targetedChannel.value;
    if (name == null || name.isEmpty) return;
    _revealChannel(name);
  }

  /// Amène la ligne de [channelName] dans la vue si elle est hors écran.
  ///
  /// La grille compte plusieurs centaines de chaînes : sélectionner une chaîne
  /// depuis la headbar ou la frise ne faisait rien à l'écran, la ligne restait
  /// hors du viewport et l'utilisateur ne voyait pas ce qu'il venait
  /// choisir. Le centrage n'a lieu que si la ligne est réellement absente ou
  /// tronquée — sinon un changement de chaîne ferait sauter la liste, ce qui
  /// est pire.
  void _revealChannel(String channelName) {
    if (!_verticalController.hasClients) return;
    final index = widget.channels.indexOf(channelName);
    if (index < 0) return;

    final viewport = _verticalController.position.viewportDimension;
    final top = index * kRowStride;
    final bottom = top + kRowHeight;
    final current = _verticalController.offset;

    if (top >= current && bottom <= current + viewport) return;

    _syncingVertical = true;
    try {
      // Centré quand la ligne est entièrement hors écran, aligné en haut
      // quand elle est seulement tronquée : dans ce cas, la centrer ferait
      // passer le contexte uselessement.
      final target = top < current || bottom > current + viewport
          ? (top - (viewport - kRowHeight) / 2).clamp(0.0, _maxVerticalOffset)
          : top;
      _verticalController.jumpTo(target);
      _namesVerticalController.jumpTo(target);
    } finally {
      _syncingVertical = false;
    }
  }

  /// Hauteur d'une ligne de grille, en px logiques.
  ///
  /// SOURCE UNIQUE de la géométrie verticale. Les deux `ListView` (noms de
  /// chaînes et programmes), le centrage d'une ligne au défilement et l'étendue
  /// de défilement doivent tous en dépendre.
  ///
  /// Le `(60.0 + 2)` en dur de `_maxVerticalOffset` était resté après le
  /// passage des trois autres sites à 48 : l'étendue de défilement était donc
  /// 31 % trop grande, la colonne des noms glissait par rapport aux
  /// programmes, et chaque programme sortait de la case de sa chaîne.
  static const double kRowHeight = 48.0;

  /// Gouttière entre deux lignes.
  static const double kRowGap = 2.0;

  /// Pas vertical réel entre deux lignes (`itemExtent` du `ListView`).
  static const double kRowStride = kRowHeight + kRowGap;

  double get _maxVerticalOffset {
    final content = widget.channels.length * kRowStride;
    final viewport = _verticalController.hasClients
        ? _verticalController.position.viewportDimension
        : 0.0;
    final span = content - viewport;
    return span > 0 ? span : 0.0;
  }

  /// Largeur visible de la zone grille, mesurée par le `LayoutBuilder`.
  ///
  /// Elle dimensionne désormais chaque ligne : c'est ce qui remplace les
  /// 5760 px de largeur totale comme taille de canvas.
  double _viewportWidth = 0;

  /// Dernier X connu du pointeur, pour le défilement par glissement.
  double _pointerX = 0;

  double get _maxHorizontalOffset {
    final span = 24 * 60 * _pixelsPerMinute - _viewportWidth;
    return span > 0 ? span : 0.0;
  }

  /// Positionne la grille sur [value] px, bornée à la journée.
  ///
  /// Le décalage est un simple `ValueNotifier` partagé par toutes les lignes :
  /// il n'y a plus de contrôleur horizontal, donc plus de controller attaché à
  /// plusieurs vues — ce qui était la cause du désynchronisme entre la
  /// colonne des noms et la grille.
  void _setHorizontalOffset(double value) {
    final clamped = value.clamp(0.0, _maxHorizontalOffset);
    if ((_horizontalOffset.value - clamped).abs() < 0.5) return;
    _horizontalOffset.value = clamped;
    _timelineController.onGridScroll(clamped);
  }

  void _scrollToTime(DateTime time) {
    _setHorizontalOffset(_getOffsetForTime(time) - 120);
  }

  void _scrollToCurrentTime() {
    _setHorizontalOffset(_getOffsetForTime(DateTime.now()) - 120);
  }

  /// Restaure le défilement mémorisé par une précédente instance de la grille.
  ///
  /// Les deux offsets sont re-bornés : entre-temps la fenêtre a pu rétrécir
  /// (rotation, clavier), et `jumpTo` hors bornes lève. On teste aussi
  /// `hasClients` avant de toucher à la colonne verticale — le rappel de
  /// `postFrame` s'exécute parfois avant que les `ListView` soient attachés.
  void _restoreScrollOffsets() {
    final c = _timelineController;
    _setHorizontalOffset(c.lastHorizontalOffset);
    if (!_verticalController.hasClients) return;
    final target = c.lastVerticalOffset.clamp(0.0, _maxVerticalOffset);
    if ((_verticalController.offset - target).abs() > 0.5) {
      _verticalController.jumpTo(target);
    }
  }

  /// Bornes du zoom, en px/min.
  ///
  /// Mesuré sur le S20 (1080x2400 en 420 dpi, donc 411 dp) : la grille utile
  /// fait `411 - 140` = 271 dp, et les heures visibles valent `271 / pxParMin`.
  ///
  /// | px/min  | 1,0 | 1,15 | 1,5 | 2,2 | 4,0 (defaut) | 14,0 |
  /// |----------|-----|------|-----|-----|---------------|------|
  /// | visibles | 4 h | 3 h  | 3 h | 2 h | 1 h 07        | 19 m |
  ///
  /// Le defaut de 4,0 px/min ne montrait donc que 1 h 07 au premier
  /// affichage, ce qui correspond a la plainte « il n'y a qu'une heure ». Les
  /// paliers descendent jusqu'a 1,0 px/min, soit 4 h 30 atteignables en trois
  /// clics sur `-` et toujours reversibles.
  static const double minPixelsPerMinute = 1.0;
  static const double maxPixelsPerMinute = 14.0;

  /// Paliers du zoom, pour que `−` et `+` restent réversibles.
  ///
  /// Invariant verrouille par `test/unit/epg_zoom_range_test.dart` : chaque
  /// palier reste dans `[minPixelsPerMinute, maxPixelsPerMinute]`. Un palier
  /// hors bornes serait propose par `_nextZoomStep` puis ecrete par `_zoomBy`,
  /// et le bouton deviendrait un no-op sans aucun signe visible.
  static const List<double> zoomSteps = [
    1.0,
    1.15,
    1.5,
    2.2,
    3.0,
    4.0,
    5.0,
    6.5,
    8.5,
    11.0,
    14.0,
  ];

  double get _zoomFactor => _pixelsPerMinute / minPixelsPerMinute;

  /// Applique un facteur de zoom en gardant l'heure CIBLE immobile.
  ///
  /// [anchorX] est la position écran à conserver : sans cette correction, un
  /// zoom recentrait simplement sur le bord gauche, et la minute que l'on
  /// regardait disparaissait de l'écran. On reprojette donc le décalage pour
  /// que l'heure sous [anchorX] y reste.
  void _zoomBy(double factor, double anchorX) {
    final target = (_pixelsPerMinute * factor).clamp(
      minPixelsPerMinute,
      maxPixelsPerMinute,
    );
    if (target == _pixelsPerMinute) return;

    // Heure actuellement sous le point d'ancrage, avant le changement.
    final anchoredMinutes =
        (_horizontalOffset.value + anchorX) / _pixelsPerMinute;
    _pixelsPerMinute = target;
    // Le contrôleur est la source de vérité partagée avec la frise.
    _timelineController.pixelsPerMinute = target;
    _setHorizontalOffset(anchoredMinutes * target - anchorX);
    _rebuildRenderCache();
    setState(() {});
  }

  void _zoomIn() => _zoomBy(_nextZoomStep(_pixelsPerMinute, up: true), 140);

  void _zoomOut() => _zoomBy(_nextZoomStep(_pixelsPerMinute, up: false), 140);

  /// Facteur pour passer au palier suivant (ou précédent).
  static double _nextZoomStep(double current, {required bool up}) {
    for (final step in zoomSteps) {
      if (up && step > current + 0.01) return step / current;
      if (!up && step < current - 0.01) return step / current;
    }
    return 1.0;
  }

  double _getOffsetForTime(DateTime time) =>
      programLeftPx(time, _gridStartTime, _pixelsPerMinute);

  /// Signature légère (O(channels)) pour détecter un changement de données
  /// sans comparer des listes entières : suffixée par le zoom et l'origine
  /// temporelle car ils affectent le rendu.
  int _computeSignature() {
    var hash = _gridStartTime.millisecondsSinceEpoch & 0x7fffffff;
    hash = (hash * 31 + (_pixelsPerMinute * 1000).round()) & 0x7fffffff;
    hash = (hash * 31 + widget.channels.length) & 0x7fffffff;
    for (final ch in widget.channels) {
      hash = (hash * 31 + ch.hashCode) & 0x7fffffff;
      final programs = widget.epgData[ch];
      if (programs == null || programs.isEmpty) {
        hash = (hash * 31) & 0x7fffffff;
        continue;
      }
      // L'effectif seul ne suffit pas : un rafraîchissement de l'EPG peut
      // remplacer N programmes par N autres. On inclut donc le premier et le
      // dernier debut, ce qui change des que le contenu change, et on les
      // combine sans allouer (une somme suffit a detecter un changement).
      hash = (hash * 31 + programs.length) & 0x7fffffff;
      var fingerprint = programs.first.start.millisecondsSinceEpoch;
      fingerprint += programs.last.start.millisecondsSinceEpoch;
      fingerprint +=
          programs[programs.length ~/ 2].start.millisecondsSinceEpoch;
      hash = (hash * 31 + fingerprint) & 0x7fffffff;
    }
    for (final ch in widget.replayChannels) {
      hash = (hash * 31 + ch.hashCode) & 0x7fffffff;
    }
    return hash;
  }

  /// Reconstruit le cache uniquement quand les données changent (pas à chaque
  /// build/geste). Les positions sont fiables : les barres débutant AVANT
  /// l'origine de la grille gardent une `left` négative (rendues via le
  /// culling du viewport).
  void _rebuildRenderCache() {
    final signature = _computeSignature();
    if (signature == _dataSignature) return;
    _dataSignature = signature;
    // Notifie les painters déjà à l'écran.
    //
    // Un `ListView.builder` ne rappelle `itemBuilder` que lorsqu'il RECYCLE
    // une ligne. Les lignes déjà affichées — donc presque toutes, la grille
    // étant virtualisée — conservaient le painter construit au premier rendu,
    // avec une `renderCache` encore vide. Les programmes se chargeaient bien
    // (les logs le confirment) mais aucun bloc n'apparaissait : le repeint
    // passait par un état que rien ne signalait.
    _dataRevision.value++;

    final cache = <String, List<_RenderProgram>>{};
    final now = DateTime.now();
    // Échelle lue UNE fois. Les positions et largeurs sont précalculées ici,
    // puis seulement multipliées pendant le `paint` : sur une box Android
    // ancienne, un `DateTime.difference` par programme et par trame saturait
    // le thread UI (le guide saccadait dès qu'on faisait défiler).
    final ppm = _pixelsPerMinute;
    for (final ch in widget.channels) {
      final programs = widget.epgData[ch] ?? const <EPGProgram>[];
      final channelHasReplay = widget.replayChannels.contains(ch);
      cache[ch] = [
        for (final p in programs)
          _RenderProgram(
            program: p,
            left: programLeftPx(p.startTime, _gridStartTime, ppm),
            width: programWidthPx(p.durationMinutes, ppm),
            isLive: p.isLive,
            replayable: isReplayableProgram(
              p,
              now: now,
              channelSupportsReplay: channelHasReplay,
            ),
          ),
      ];
    }
    _renderCache = cache;

    // Mesure de rendu : distingue trois causes pourtant très différentes d'une
    // grille vide.
    //
    // 1. `withPrograms == 0` → les programmes n'arrivent pas jusqu'ici, le
    //    problème est en amont (chargement ou signature).
    // 2. `withPrograms > 0` mais `maxLeft > largeur visible` → les programmes
    //    sont calculés hors du viewport, donc Cullés : le problème est un
    //    décalage horaire, pas une absence de données.
    //
    // Cette mesure n'existait pas, et sans elle les deux cas se ressemblent
    // exactement à l'écran : des lignes vides.
    if (cache.isNotEmpty) {
      var minLeft = double.infinity;
      var maxLeft = double.negativeInfinity;
      for (final rp in cache.values) {
        if (rp.isEmpty) continue;
        for (final p in rp) {
          if (p.left < minLeft) minLeft = p.left;
          if (p.left + p.width > maxLeft) maxLeft = p.left + p.width;
        }
      }
      // Les trois états sont comptés séparément : « comblées seules » et
      // « vides » se ressemblent à l'écran mais n'ont rien à voir comme causes,
      // et l'ancien compteur les confondait avec les lignes ayant de vrais
      // programmes — rendant le bilan incomparable à celui du chargeur.
      final diag = diagnoseEpgRows(widget.epgData);
      // Mesure de rendu : le cache se reconstruit à chaque lot de chaînes
      // chargées, donc en `info` ce bilan partait vers logcat des dizaines de
      // fois par ouverture d'écran. `debug` le conserve au build de dev et
      // l'efface du logcat de release.
      LoggerService.instance.debug(
        'EPG rendu: $diag, étendue $minLeft..'
        '${maxLeft == double.negativeInfinity ? 0 : maxLeft} '
        'px, origine ${_gridStartTime.toIso8601String()}, '
        'début 1re ligne = ${_firstProgramStart(cache)}',
      );
    }
  }

  /// Heure du premier programme de la première ligne ayant des données.
  ///
  /// Comparée à `_gridStartTime`, elle révèle un décalage de fuseau horaire :
  /// un programme annoncé à 06:00 alors que la grille démarre à 00:00 se
  /// retrouve à 6 h × zoom pixels, donc hors écran.
  String _firstProgramStart(Map<String, List<_RenderProgram>> cache) {
    for (final ch in widget.channels) {
      final rp = cache[ch];
      if (rp == null || rp.isEmpty) continue;
      final earliest = rp.reduce((a, b) => a.left < b.left ? a : b);
      return earliest.program.startTime.toIso8601String();
    }
    return 'aucune';
  }

  /// Appui court (peu de déplacement, < 400 ms) sur la grille : ouvre le
  /// programme sous le doigt. Un appui hors programme sélectionne la chaîne
  /// de la ligne (comme un appui sur la colonne des noms).
  void _consumeGridTap(
    Offset pos,
    Offset down,
    DateTime? downTime,
  ) {
    if (downTime == null) return;
    if ((pos - down).distance > 12) return; // c'est un scroll, pas un tap
    if (DateTime.now().difference(downTime).inMilliseconds >= 400) return;

    final verticalOffset =
        _verticalController.hasClients ? _verticalController.offset : 0.0;
    final channelIndex = ((pos.dy + verticalOffset) / kRowStride).floor();
    if (channelIndex < 0 || channelIndex >= widget.channels.length) return;
    final ch = widget.channels[channelIndex];
    _timelineController.setTargetedChannel(ch);

    final rp = _programAt(pos.dx, ch);
    if (rp != null) {
      widget.onProgramTap?.call(rp.program, ch);
    } else {
      widget.onChannelTap?.call(ch);
    }
  }

  // ---------------------------------------------------------------------------
  // Navigation à la télécommande (D-pad)
  //
  // La grille n'a pas de widget par cellule : tout est peint par un
  // `CustomPainter`. Le focus est donc modélisé comme une CELLULE LOGIQUE
  // (`_focusCell`) que le painter surligne, et la navigation à flèches est
  // traitée par le seul nœud de focus de la grille. Aucun rebuild du widget n'a
  // lieu pendant les déplacements : seul le `ValueNotifier` de focus est
  // notifié, ce que les painters écoutent via `repaint`.
  // ---------------------------------------------------------------------------

  /// Programmes d'une ligne, dans l'ordre du cache de rendu (croissant).
  List<_RenderProgram> _programsOf(int channelIndex) {
    if (channelIndex < 0 || channelIndex >= widget.channels.length) {
      return const <_RenderProgram>[];
    }
    return _renderCache[widget.channels[channelIndex]] ??
        const <_RenderProgram>[];
  }

  /// Programme actuellement désigné, résolu depuis l'identité mémorisée.
  ///
  /// Retourne null si le cache a été reconstruit sans ce programme (données
  /// rafraîchies) : la navigation suivante réinitialisera le focus.
  _RenderProgram? _focusedProgram() {
    final cell = _focusCell.value;
    if (cell == null) return null;
    for (final rp in _programsOf(cell.channelIndex)) {
      if (rp.program.start == cell.start) return rp;
    }
    return null;
  }

  /// Positionne la cellule de focus sur [channelIndex].
  ///
  /// [anchorTime] conserve l'heure visée pendant les déplacements verticaux ;
  /// sinon on prend le programme en cours ou à venir à [preferNow], puis le
  /// dernier. Les blocs de trou ne sont pas sélectionnables.
  bool _focusOnRow(
    int channelIndex, {
    DateTime? preferNow,
    DateTime? anchorTime,
    bool allowEmpty = false,
  }) {
    final programs = _programsOf(channelIndex);
    _RenderProgram? target;

    if (anchorTime != null) {
      int? best;
      for (final rp in programs) {
        if (rp.program.isDummy) continue;
        if (!rp.program.start.isAfter(anchorTime) &&
            rp.program.end.isAfter(anchorTime)) {
          target = rp;
          break;
        }
        final distance =
            rp.program.start.difference(anchorTime).inMicroseconds.abs();
        if (best == null || distance < best) {
          best = distance;
          target = rp;
        }
      }
    } else {
      final now = preferNow ?? DateTime.now();
      for (final rp in programs) {
        if (rp.program.isDummy) continue;
        target = rp;
        if (rp.program.end.isAfter(now)) break;
      }
    }

    if (target == null) {
      if (!allowEmpty) return false;
      _focusCell.value = (channelIndex: channelIndex, start: null);
      return true;
    }
    if (anchorTime == null) _focusAnchorTime = target.program.start;
    _focusCell.value = (
      channelIndex: channelIndex,
      start: target.program.start,
    );
    return true;
  }

  /// Première cellule proposée : le programme en cours de la chaîne ciblée.
  ///
  /// Appelée à la prise de focus ; sans cela la première flèche partirait d'une
  /// cellule nulle et ne ferait rien.
  void _ensureFocusCell() {
    if (widget.channels.isEmpty) {
      _focusCell.value = null;
      _focusAnchorTime = null;
      return;
    }
    final existing = _focusCell.value;
    if (existing != null && existing.channelIndex < widget.channels.length) {
      if (existing.start != null && _focusedProgram() != null) return;
      if (_focusOnRow(
        existing.channelIndex,
        allowEmpty: existing.start == null,
      )) {
        return;
      }
    }
    final targeted = _timelineController.targetedChannel.value;
    var index = (targeted == null || targeted.isEmpty)
        ? 0
        : widget.channels.indexOf(targeted);
    if (index < 0) index = 0;

    _focusOnRow(index, allowEmpty: true);
  }

  /// Flèche gauche/droite : programme précédent/suivant de la MÊME chaîne.
  ///
  /// Retourne true si la cellule a effectivement bougé — sinon la touche est
  /// rendue au gestionnaire de focus, pour que la flèche puisse sortir de la
  /// grille (remonter vers la barre d'outils) au lieu d'y rester piégée.
  bool _moveFocusHorizontal(int step) {
    _ensureFocusCell();
    final cell = _focusCell.value;
    if (cell == null) return false;
    final programs = _programsOf(cell.channelIndex);
    final current = _focusedProgram();
    if (current == null) return false;

    final index = programs.indexOf(current);
    for (var i = index + step; i >= 0 && i < programs.length; i += step) {
      final rp = programs[i];
      if (rp.program.isDummy) continue;
      _focusCell.value = (
        channelIndex: cell.channelIndex,
        start: rp.program.start,
      );
      _focusAnchorTime = rp.program.start;
      _revealFocused();
      return true;
    }
    return false;
  }

  /// Flèche haut/bas : chaîne voisine, en conservant la colonne horaire.
  ///
  /// Les chaînes sans EPG restent activables. Retourne true si la cellule a
  /// bougé (cf.
  /// [_moveFocusHorizontal] pour l'échappement du focus).
  bool _moveFocusVertical(int step) {
    _ensureFocusCell();
    final cell = _focusCell.value;
    if (cell == null || widget.channels.isEmpty) return false;
    final anchorTime = _focusAnchorTime ?? _focusedProgram()?.program.start;

    final next = cell.channelIndex + step;
    if (next < 0 || next >= widget.channels.length) return false;
    _focusOnRow(next, anchorTime: anchorTime, allowEmpty: true);
    _revealFocused();
    return true;
  }

  /// Amène la cellule focalisée dans la vue (horizontal ET vertical).
  ///
  /// `jumpTo` et non animation : la télécommande envoie des répétitions
  /// rapprochées, et des animations qui se recouvrent rendraient la grille
  /// illisible. Une marge de respiration de 24 px évite que la cellule collée
  /// au bord passe sous l'overscan de la TV.
  void _revealFocused() {
    final rp = _focusedProgram();
    final cell = _focusCell.value;
    if (cell == null) return;

    const margin = 24.0;
    if (rp != null && _viewportWidth > 0) {
      final offset = _horizontalOffset.value;
      final viewport = _viewportWidth;
      if (rp.left < offset + margin) {
        _setHorizontalOffset(rp.left - margin);
      } else if (rp.left + rp.width > offset + viewport - margin) {
        _setHorizontalOffset(rp.left + rp.width - viewport + margin);
      }
    }

    if (!_verticalController.hasClients) return;
    final viewport = _verticalController.position.viewportDimension;
    final top = cell.channelIndex * kRowStride;
    final bottom = top + kRowHeight;
    final current = _verticalController.offset;
    if (top >= current && bottom <= current + viewport) return;

    // Centrée quand la ligne est entièrement hors écran, alignée en haut quand
    // elle n'est que tronquée : même règle que `_revealChannel`. La colonne des
    // noms suit via son écouteur d'offset.
    final target = (top < current || bottom > current + viewport)
        ? (top - (viewport - kRowHeight) / 2).clamp(0.0, _maxVerticalOffset)
        : top;
    _verticalController.jumpTo(target);
  }

  /// Valide la cellule focalisée : ouvre le programme (comme un appui court).
  bool _openFocused() {
    _ensureFocusCell();
    final cell = _focusCell.value;
    final rp = _focusedProgram();
    if (cell == null ||
        cell.channelIndex < 0 ||
        cell.channelIndex >= widget.channels.length) {
      return false;
    }
    final ch = widget.channels[cell.channelIndex];
    _timelineController.setTargetedChannel(ch);
    if (rp == null) {
      widget.onChannelTap?.call(ch);
    } else {
      widget.onProgramTap?.call(rp.program, ch);
    }
    return true;
  }

  /// Touches de la télécommande : flèches pour se déplacer, OK pour ouvrir.
  ///
  /// La cellule est initialisée paresseusement : sur une grille fraîche, la
  /// première flèche part du programme en cours de la chaîne ciblée.
  ///
  /// Une flèche qui ne déplace PAS la cellule est « ignorée » et non
  /// « traitée » : elle est alors rendue au gestionnaire de focus, qui peut
  /// sortir de la grille (remonter vers la barre d'outils par exemple). Sinon
  /// le focus resterait prisonnier des programmes.
  KeyEventResult _onGridKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      return _moveFocusHorizontal(-1)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      return _moveFocusHorizontal(1)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      return _moveFocusVertical(-1)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      return _moveFocusVertical(1)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.gameButtonA) {
      return _openFocused() ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  /// Contrôleur partagé — pour les tests.
  @visibleForTesting
  EpgTimelineController get debugTimelineControllerForTest =>
      _timelineController;

  /// Positionne la grille à [value] px — pour les tests.
  @visibleForTesting
  void debugSetHorizontalOffsetForTest(double value) =>
      _setHorizontalOffset(value);

  /// Décalage horizontal courant, en px — pour les tests.
  @visibleForTesting
  double get debugHorizontalOffsetForTest => _horizontalOffset.value;

  /// Nœud de focus de la grille — pour les tests D-pad.
  @visibleForTesting
  FocusNode get debugGridFocusNodeForTest => _gridFocusNode;

  /// Chaîne désignée au D-pad, ou null — pour les tests.
  @visibleForTesting
  String? get debugFocusedChannelForTest {
    final cell = _focusCell.value;
    if (cell == null) return null;
    return widget.channels[cell.channelIndex];
  }

  /// Début du programme désigné au D-pad, ou null — pour les tests.
  @visibleForTesting
  DateTime? get debugFocusedProgramStartForTest => _focusCell.value?.start;

  /// Titre du programme sous l'abscisse ÉCRAN [screenDx] — pour les tests.
  ///
  /// Expose la conversion screen → position absolue, qui est le cœur du
  /// défaut : sans elle, un tap à mi-journée ouvre un programme décalé de
  /// plusieurs heures.
  @visibleForTesting
  String? debugProgramTitleAt(double screenDx, String channelName) =>
      _programAt(screenDx, channelName)?.program.title;

  /// Programme sous l'abscisse écran [dx] de la grille, pour [channelName].
  ///
  /// [dx] vient de `PointerEvent.localPosition`, donc il est relatif au canvas
  /// de la grille, qui affiche la tranche `[offset, offset + largeur]` de la
  /// journée. Or `rp.left` est une position ABSOLUE depuis minuit : il faut
  /// rendre à [dx] son rang absolu avant de comparer, sans quoi le programme
  /// retourné est décalé de tout le défilement — à mi-journée, l'erreur vaut
  /// la moitié de la largeur visible.
  _RenderProgram? _programAt(double dx, String channelName) {
    final absolute = dx + _horizontalOffset.value;
    for (final rp in _renderCache[channelName] ?? const <_RenderProgram>[]) {
      if (absolute >= rp.left && absolute < rp.left + rp.width) return rp;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    _rebuildRenderCache();
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final gridBackground = isDark ? const Color(0xFF0D0E12) : scheme.surface;

    // Largeur de la journée = 24 h × échelle. Elle doit valoir EXACTEMENT ce que
    // valent les positions des programmes (`minutes × pixelsPerMinute`), sinon
    // la fin de journée est peinte hors de la boîte et devient invisible.
    //
    // Le clamp à 2880 px qui était ici tronquait la grille à 12 h : à 4 px/min
    // les programmes allaient jusqu'à 5760 px, et tout ce qui dépassait la
    // demi-journée n'était jamais dessiné. Le défilement horizontal existe
    // précisément pour cela.
    const rowHeight = kRowHeight;

    /// Largeur de la colonne des noms de chaînes.
    ///
    /// C'est aussi l'abscisse de départ de l'axe du temps : la bande de l'axe
    /// et la grille partagent le même `Row` (colonne puis `Expanded`), donc les
    /// deux commencent au MÊME pixel, sans gouttière entre elles.
    ///
    /// La gouttière de 4 px qui figurait ici (`channelWidth + 4`) n'a jamais
    /// existé dans le layout, et était pourtant appliquée à l'axe ET à la
    /// ligne « maintenant ». Résultat : ces deux repères étaient décalés de
    /// 4 px vers la droite par rapport aux programmes qu'ils désignent, soit
    /// 1 min à 4 px/min et 4 min à 1 px/min. L'erreur étant en pixels, elle
    /// grandissait à chaque dézoom.
    const channelWidth = kChannelWidth;

    return Container(
      color: gridBackground,
      child: Column(
        children: [
          // Frise temporelle + barre de navigation
          //
          // L'axe doit COMMENCER AU MÊME X QUE LA GRILLE. Les boutons de
          // navigation étaient entre la colonne des noms et la frise : la
          // frise démarrait donc ~150 px plus loin, et chaque libellé d'heure
          // se lisait à ce décalage. La ligne « maintenant », correctement
          // posée sur la grille, tombait alors vers 7 h 35 quand l'axe
          // annonçait l'heure réelle.
          //
          // Les boutons occupent désormais la bande gauche — celle des noms
          // de chaînes, large de `channelWidth` — et l'axe s'ouvre juste
          // après, aligné sur la grille.
          Container(
            height: 44,
            color: gridBackground,
            child: Row(
              children: [
                SizedBox(
                  width: channelWidth,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _AxisButton(
                        icon: Icons.zoom_out,
                        color:
                            isDark ? Colors.white70 : scheme.onSurfaceVariant,
                        tooltip: '${l.epgZoomOut} '
                            '(${_zoomFactor.toStringAsFixed(1)}×)',
                        onPressed: _zoomOut,
                      ),
                      _AxisButton(
                        icon: Icons.access_time,
                        tooltip: l.epgNow,
                        color: const Color(0xFF8B5CF6),
                        onPressed: () =>
                            _timelineController.jumpTo(DateTime.now()),
                      ),
                      _AxisButton(
                        icon: Icons.zoom_in,
                        color:
                            isDark ? Colors.white70 : scheme.onSurfaceVariant,
                        tooltip: '${l.epgZoomIn} '
                            '(${_zoomFactor.toStringAsFixed(1)}×)',
                        onPressed: _zoomIn,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: EpgTimeline(
                      controller: _timelineController,
                      nowLabel: l.epgNow,
                      onScrub: (time) {
                        _timelineController.jumpTo(time);
                      },
                      onTimeSelected: (time) {
                        _timelineController.jumpTo(time);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Mini-lecteur programme de la chaîne ciblée
          EpgMiniProgramBar(
            controller: _timelineController,
            epgData: widget.epgData,
          ),

          // Grille EPG avec CustomPainter
          //
          // Le `Stack` permet de poser la ligne « maintenant » AU-DESSUS des
          // deux colonnes (noms + programmes) : c'est un repère temporel unique,
          // il doit traverser toute la grille d'un seul trait. Elle est
          // ignorée au toucher pour ne pas voler les appuis sur les programmes.
          Expanded(
            child: Stack(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Colonne fixe noms chaînes
                    SizedBox(
                      width: channelWidth,
                      // Virtualisée comme la grille.
                      //
                      // Un `Column` de 628 `Container` dans un
                      // `SingleChildScrollView` construit TOUS les widgets, même
                      // invisibles : plusieurs secondes de layout à chaque
                      // ouverture, et l'écran paraissait figé. `ListView.builder`
                      // ne construit que les lignes visibles.
                      child: ListView.builder(
                        controller: _namesVerticalController,
                        // Même pas que la grille : c'est la condition pour
                        // que chaque programme reste dans la case de SA chaîne.
                        itemExtent: kRowStride,
                        itemCount: widget.channels.length,
                        padding: EdgeInsets.zero,
                        itemBuilder: (context, index) {
                          final ch = widget.channels[index];
                          final isLoading = widget.loadingChannels.contains(ch);
                          final hasPrograms =
                              (widget.epgData[ch]?.isNotEmpty ?? false);
                          final isEmpty = !hasPrograms && !isLoading;
                          return Container(
                            height: rowHeight,
                            color: isDark
                                ? (isLoading
                                    ? const Color(0xFF1A1D26)
                                    : isEmpty
                                        ? const Color(0xFF1A1518)
                                        : const Color(0xFF12141C))
                                : (isLoading
                                    ? scheme.surfaceContainerHigh
                                    : isEmpty
                                        ? scheme.surfaceContainerLow
                                        : scheme.surfaceContainer),
                            margin: const EdgeInsets.only(bottom: kRowGap),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            alignment: Alignment.centerLeft,
                            child: GestureDetector(
                              onTap: () {
                                _timelineController.setTargetedChannel(ch);
                                widget.onChannelTap?.call(ch);
                              },
                              onLongPress: () =>
                                  widget.onChannelLongPress?.call(ch),
                              child: Row(
                                children: [
                                  if (isLoading) ...[
                                    const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          Color(0xFF8B5CF6),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Expanded(
                                    child: Text(
                                      ch,
                                      style: TextStyle(
                                        color: isDark
                                            ? (isLoading
                                                ? Colors.white70
                                                : isEmpty
                                                    ? Colors.white30
                                                    : Colors.white)
                                            : (isEmpty
                                                ? scheme.onSurfaceVariant
                                                : scheme.onSurface),
                                        fontWeight: FontWeight.w600,
                                        fontSize: widget.isTv ? 14.0 : 11.0,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (!hasPrograms && !isLoading)
                                    Icon(
                                      Icons.info_outline,
                                      size: 12,
                                      color: isDark
                                          ? Colors.white30
                                          : scheme.onSurfaceVariant,
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                    // Zone grille : LIGNES VIRTUALISÉES.
                    //
                    // Un `ListView.builder` ne construit que les lignes visibles, et
                    // chacune reçoit un canvas de la seule largeur du viewport. On
                    // ne dimensionne donc plus un canvas de 5760 × (chaînes × 60) :
                    // cette taille dépassait la limite de texture de Skia (l'écran
                    // devenait un aplat gris) et représentait à elle seule plusieurs
                    // centaines de mégaoctets de RAM.
                    Expanded(
                      // `Expanded` ici, et non dans le builder : le `LayoutBuilder`
                      // est l'enfant direct du `Row`, donc il reçoit un
                      // `BoxParentData`. Un `Expanded` renvoyé par son builder
                      // était un petit-enfant du `Row`, et le cast vers
                      // `FlexParentData` échouait — la grille entière était
                      // remplacée par l'aplat gris d'un `RenderErrorBox`.
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final viewportWidth = constraints.maxWidth;
                          if (_viewportWidth != viewportWidth) {
                            _viewportWidth = viewportWidth;
                            // La borne de défilement vient de changer : on se
                            // reprojette pour rester dans la journée.
                            _setHorizontalOffset(_horizontalOffset.value);
                          }
                          return Focus(
                            key: const ValueKey('epg-grid-focus'),
                            focusNode: _gridFocusNode,
                            onFocusChange: (focused) {
                              if (focused) {
                                _ensureFocusCell();
                                WidgetsBinding.instance
                                    .addPostFrameCallback((_) {
                                  if (mounted && _gridFocusNode.hasFocus) {
                                    _revealFocused();
                                  }
                                });
                              } else {
                                _focusCell.value = null;
                                _focusAnchorTime = null;
                              }
                            },
                            onKeyEvent: _onGridKey,
                            child: HorizontalDragLayer(
                              offset: _horizontalOffset,
                              maxOffset: _maxHorizontalOffset,
                              onOffsetChanged: _setHorizontalOffset,
                              child: Listener(
                                // Pinch : le geste naturel du zoom sur un
                                // téléphone. On ancre sur la position donnée par
                                // l'événement, sinon la minute visée dérive pendant
                                // le geste.
                                onPointerSignal: (event) {
                                  if (event is! PointerScaleEvent) return;
                                  _zoomBy(event.scale, event.localPosition.dx);
                                },
                                onPointerDown: (event) {
                                  _tapDownPos = event.localPosition;
                                  _tapDownTime = DateTime.now();
                                  _pointerX = event.localPosition.dx;
                                  _hoverPosition.value = null;
                                },
                                onPointerMove: (event) {
                                  // Le déplacement horizontal est conduit par
                                  // `HorizontalDragLayer`, qui participe à l'arène
                                  // de gestes et gagne franchement sur un
                                  // mouvement horizontal. Ici on ne fait plus que
                                  // suivre le doigt, pour le survol et pour
                                  // distinguer un glissement d'un appui.
                                  //
                                  // Déplacer la grille ici était le bug d'origine :
                                  // un `Listener` ne réclame rien dans l'arène, donc
                                  // il bougeait dès le premier pixel alors que le
                                  // `ListView` vertical croyait encore tenir le
                                  // geste — les deux se disputaient le pointeur.
                                  _pointerX = event.localPosition.dx;
                                  _hoverPosition.value = event.localPosition;
                                },
                                onPointerUp: (event) {
                                  _hoverPosition.value = null;
                                  // Un glissement n'est pas un appui : sans cette
                                  // distinction, un simple balayage sélectionnait un
                                  // programme au hasard.
                                  //
                                  // `onPointerDown` a pu être annulé par le système
                                  // (centré de dialogue) : dans ce cas aucune
                                  // sélection ne doit partir, et surtout le `!`
                                  // planterait la zone.
                                  final down = _tapDownPos;
                                  final downTime = _tapDownTime;
                                  _tapDownPos = null;
                                  _tapDownTime = null;
                                  if (down == null) return;
                                  final moved = (_pointerX - down.dx).abs() > 8;
                                  if (!moved) {
                                    _consumeGridTap(
                                      event.localPosition,
                                      down,
                                      downTime,
                                    );
                                  }
                                },
                                onPointerCancel: (_) {
                                  _hoverPosition.value = null;
                                  _tapDownPos = null;
                                  _tapDownTime = null;
                                },
                                child: ClipRect(
                                  child: ListView.builder(
                                    controller: _verticalController,
                                    itemExtent: kRowStride,
                                    itemCount: widget.channels.length,
                                    itemBuilder: (context, index) =>
                                        RepaintBoundary(
                                      child: CustomPaint(
                                        size: Size(viewportWidth, kRowStride),
                                        painter: _EpgGridPainter(
                                          channels: widget.channels,
                                          renderCacheOf: () => _renderCache,
                                          gridStartTime: _gridStartTime,
                                          pixelsPerMinute: _pixelsPerMinute,
                                          rowHeight: rowHeight,
                                          channelWidth: channelWidth,
                                          viewportWidth: viewportWidth,
                                          channelIndex: index,
                                          emptyLabel: l.epgNoDataTitle,
                                          skeleton: widget.loading,
                                          liveLabel: l.epgLiveNow,
                                          scheme: scheme,
                                          focusCell: _focusCell,
                                          textDirection:
                                              Directionality.of(context),
                                          horizontalOffset: _horizontalOffset,
                                          verticalOffsetOf: () =>
                                              _verticalController.hasClients
                                                  ? _verticalController.offset
                                                  : 0,
                                          touchPosition: _hoverPosition,
                                          dataRevision: _dataRevision,
                                          repaint: Listenable.merge([
                                            _hoverPosition,
                                            _timelineController.now,
                                            _horizontalOffset,
                                            _dataRevision,
                                            _focusCell,
                                          ]),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: _NowLineOverlay(
                      controller: _timelineController,
                      channelWidth: channelWidth,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
