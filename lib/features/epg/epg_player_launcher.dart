import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:orbit_3d_flutter/features/player/player_route_data.dart';

bool _playerRouteOpen = false;

/// Ouvre le lecteur depuis l'écran EPG ou le rattrapage, une seule fois à la
/// fois : un double appui (OK + clic, touche répétée, feuille encore en cours
/// de fermeture) empilait deux lecteurs, donc deux flux ouverts en parallèle.
/// Le verrou est relâché au retour du lecteur, ce qui garantit que le flux
/// précédent est fermé avant d'en ouvrir un autre.
Future<void> openEpgPlayer(BuildContext context, PlayerRouteData data) async {
  if (_playerRouteOpen) return;
  _playerRouteOpen = true;
  try {
    await context.push('/player', extra: data);
  } finally {
    _playerRouteOpen = false;
  }
}

@visibleForTesting
void resetEpgPlayerLockForTest() => _playerRouteOpen = false;
