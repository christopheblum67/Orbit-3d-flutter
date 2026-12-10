/// Catégories locales ajoutées au rail films / séries, quel que soit
/// l'abonnement (elles ne viennent pas du fournisseur).
const String kCatNew = 'new';
const String kCatTop = 'top';
const String kCatForYou = 'foryou';

bool isVirtualCategory(String id) =>
    id == kCatNew || id == kCatTop || id == kCatForYou;

/// Catégories qui ne correspondent à aucune catégorie serveur (le filtre SQL
/// ne doit pas les utiliser comme `category_id`).
bool isLocalCategory(String id) =>
    id == 'fav' || id == 'recent' || isVirtualCategory(id);
