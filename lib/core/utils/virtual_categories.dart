import 'package:shared_preferences/shared_preferences.dart';

/// Catégories locales ajoutées au rail films / séries, quel que soit
/// l'abonnement (elles ne viennent pas du fournisseur).
const String kCatNew = 'new';
const String kCatForYou = 'foryou';

bool isVirtualCategory(String id) =>
    id == kCatNew || id == kCatForYou;

/// Catégories qui ne correspondent à aucune catégorie serveur (le filtre SQL
/// ne doit pas les utiliser comme `category_id`).
bool isLocalCategory(String id) =>
    id == 'fav' || id == 'recent' || isVirtualCategory(id);

/// Dernière sélection « Pour vous » par profil et type ("id|movies"), gardée
/// en mémoire pour un affichage immédiat avant le recalcul du matchmaking.
final Map<String, Set<String>> forYouMemoryCache = <String, Set<String>>{};

final Set<String> _forYouPrimed = <String>{};

/// Stocke la sélection en mémoire et sur disque (survit au redémarrage, le
/// recalcul complet du matchmaking pouvant prendre plus de 30 s).
void storeForYouIds(String cacheKey, Set<String> ids) {
  final old = forYouMemoryCache[cacheKey];
  if (ids.isEmpty) return;
  forYouMemoryCache[cacheKey] = ids;
  if (old != null && old.length == ids.length && old.containsAll(ids)) {
    return;
  }
  SharedPreferences.getInstance()
      .then((p) => p.setStringList('foryou_$cacheKey', ids.toList()))
      .catchError((_) => false);
}

/// Recharge la dernière sélection depuis le disque (une seule fois par clé)
/// quand la mémoire est vide ; [onLoaded] est appelé si des ids sont restaurés.
void primeForYouCache(String cacheKey, void Function() onLoaded) {
  if (forYouMemoryCache.containsKey(cacheKey) || !_forYouPrimed.add(cacheKey)) {
    return;
  }
  SharedPreferences.getInstance().then((p) {
    final saved = p.getStringList('foryou_$cacheKey');
    if (saved != null &&
        saved.isNotEmpty &&
        !forYouMemoryCache.containsKey(cacheKey)) {
      forYouMemoryCache[cacheKey] = saved.toSet();
      onLoaded();
    }
  }).catchError((_) {});
}
