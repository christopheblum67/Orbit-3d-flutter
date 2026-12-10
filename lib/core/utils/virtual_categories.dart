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
