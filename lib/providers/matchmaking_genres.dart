part of 'matchmaking_provider.dart';

/// Normalise un genre via la table d'alias (insensible à la casse).
String _normalizeGenre(String genre) {
  final lower = genre.trim().toLowerCase();
  return _genreAliases[lower] ?? lower;
}

/// Normalise un texte libre pour une recherche de genre dedans.
///
/// `_normalizeGenre` ramène un genre à sa forme canonique
/// (`science-fiction` -> `science fiction`). Si on ne fait pas de meme côté
/// texte, une description comme « histoire de science-fiction spatiale »
/// ne contient plus jamais « science fiction » et l'affinite tombe a zero.
final RegExp _kMatchSeparators = RegExp(r'[\-_]');
final RegExp _kGenreSeparators = RegExp(r'[,/|&]');

String _normalizeForMatch(String text) =>
    text.toLowerCase().replaceAll(_kMatchSeparators, ' ');

final RegExp _wordCharacter = RegExp(r'[\p{L}\p{N}]', unicode: true);
final Map<String, Set<String>> _genreTextAliases = () {
  final aliases = <String, Set<String>>{};
  for (final entry in _genreAliases.entries) {
    (aliases[entry.value] ??= <String>{})
        .add(_normalizeForMatch(entry.key));
  }
  return aliases;
}();

bool _containsGenreWord(String text, String word) {
  var start = text.indexOf(word);
  while (start >= 0) {
    final end = start + word.length;
    final left = start == 0 || !_wordCharacter.hasMatch(text[start - 1]);
    final right = end == text.length || !_wordCharacter.hasMatch(text[end]);
    if (left && right) return true;
    start = text.indexOf(word, start + 1);
  }
  return false;
}

/// Vrai si [label] est — ou contient — un genre **reconnu**, plutôt qu'un simple
/// nom de catégorie Xtream (« Récents », « Nouveautés », « Netflix », …).
///
/// Sert à décider s'il faut aller chercher le vrai genre d'une œuvre auprès de
/// TMDB : un film rangé dans une catégorie non-genre reçoit le nom de cette
/// catégorie comme `genre` (cf. `ApiService._enrichMovieListMap`), ce qui donne
/// une affinité faussement nulle. On découpe sur les séparateurs usuels pour
/// accepter « Action & Aventure », « Horreur, Thriller », etc.
bool isKnownGenreLabel(String label) {
  for (final raw in label.split(RegExp(r'[,/|&]'))) {
    final token = raw.trim().toLowerCase();
    if (token.isEmpty) continue;
    if (_genreAliases.containsKey(token)) return true;
  }
  return false;
}

// ---------------------------------------------------------------------------

/// Découpe un libellé de genre multi-valeurs (« Horreur, Fantastique, Mystère »)
/// en jetons **canoniques** (alias résolus), insensibles à la casse.
///
/// C'est le cœur du correctif d'affinité : les deux côtés (genres du film ET
/// genres favoris du profil) sont ramenés au MÊME vocabulaire AVANT de
/// comparer. Sans cela, un profil étiqueté `fantasy` (anglais) ne matchait
/// jamais un film listé `Fantastique` (français), car `_genreAliases` n'allait
/// que dans un sens (`fantastique` → `fantasy`, jamais l'inverse).
/// Les libellés de genre d'un catalogue sont peu nombreux (noms de catégories,
/// genres TMDB) mais le scoring les redécoupe pour chacun des ~130 000 titres :
/// on mémorise donc la découpe.
final Map<String, Set<String>> _genreTokenMemo = <String, Set<String>>{};

Set<String> _canonicalGenreTokens(String raw) {
  final memo = _genreTokenMemo[raw];
  if (memo != null) return memo;
  final tokens = <String>{};
  for (final part in raw.split(_kGenreSeparators)) {
    final t = part.trim().toLowerCase();
    if (t.isNotEmpty) tokens.add(_normalizeGenre(t));
  }
  if (_genreTokenMemo.length > 20000) _genreTokenMemo.clear();
  return _genreTokenMemo[raw] = tokens;
}

/// Jetons canoniques des genres favoris, calculés une fois par liste.
final Expando<Set<String>> _favTokensMemo = Expando<Set<String>>('favTokens');

Set<String> _favoriteTokens(List<String> favorites) {
  final cached = _favTokensMemo[favorites];
  if (cached != null) return cached;
  final tokens = <String>{
    for (final f in favorites) ..._canonicalGenreTokens(f),
  };
  _favTokensMemo[favorites] = tokens;
  return tokens;
}

/// Affinité normalisée (0.0 → 1.0) d'un contenu pour un profil donné.
///
/// Fondée **uniquement sur les genres déclarés du profil** — jamais sur la
/// liste des favoris, qui est vidée après visionnage et n'est donc pas un
/// signal de goût stable.
///
/// * **précision** — part des genres DU FILM que le profil aime. C'était le
///   défaut : on divisait par le nombre de genres du PROFIL (6), si bien que
///   deux genres sur trois qui matchaient ne valaient que `2/6 = 33 %`. Un film
///   de moins de 3 genres est plafonné (dénominateur mini 3) pour qu'un film
///   mono-genre ne décroche pas 100 % sur un seul match.
/// * **rappel** — part des genres favoris présents dans le film. Dampène les
///   profils très larges : 2 matchs sur 6 favoris ≠ 2 sur 2.
///
/// La précision pèse 4× le rappel : « ce film me correspond » compte plus que
/// « ce film couvre mes cases ». Leur moyenne pondérée est adoucie par
/// l'exposant 0,85 avant le bonus de note (rating ≥ 5 ou ≥ 7).
/// Sans genres favoris : signal faible fondé sur la note uniquement.
double profileAffinity(Recommendation reco, List<String> favorites) {
  if (favorites.isEmpty) {
    return (reco.rating / 20).clamp(0.0, 0.5).toDouble();
  }

  final favTokens = _favoriteTokens(favorites);
  if (favTokens.isEmpty) {
    return (reco.rating / 20).clamp(0.0, 0.5).toDouble();
  }

  final ratingBoost = reco.rating >= 7 ? 0.08 : (reco.rating >= 5 ? 0.03 : 0.0);

  final filmGenres = _canonicalGenreTokens(reco.genre);
  if (filmGenres.isEmpty) {
    // Film sans genre exploitable : repli sur titre + description.
    final text =
        '${_normalizeForMatch(reco.title)} ${_normalizeForMatch(reco.description)}';
    final touched = favTokens.where((genre) {
      final aliases = _genreTextAliases[genre] ?? {genre};
      return aliases.any((alias) => _containsGenreWord(text, alias));
    }).length;
    return ((touched / favTokens.length) * 0.5 + ratingBoost).clamp(0.0, 1.0);
  }

  final matched = filmGenres.where(favTokens.contains).length;
  final denominator = filmGenres.length < 3 ? 3 : filmGenres.length;
  final precision = matched / denominator;
  final recall = matched / favTokens.length;

  final genreRatio = (precision * 0.8) + (recall * 0.2);
  final softened = math.pow(genreRatio, 0.85).toDouble().clamp(0.0, 1.0);
  return (softened + ratingBoost).clamp(0.0, 1.0);
}

/// Affinité enrichie par signaux profils : favoris (+), déjà vues (exclusion)
/// et correspondance TMDB « recommandation » (ex-FlixPatrol, boost faible).
double profileAffinityWithSignals(
  Recommendation reco,
  List<String> favorites, {
  Set<String> favoriteIds = const {},
  Set<String> seenIds = const {},
  Set<String> tmdbTitles = const {},
}) {
  if (seenIds.contains(reco.id)) return 0.0;
  var a = profileAffinity(reco, favorites);
  // Le boost « présent dans la liste des favoris » (+0.15) a été retiré : cette
  // liste est vidée après visionnage, ce n'est pas un signal de goût stable.
  // Le pourcentage ne dépend donc QUE des genres déclarés du profil.
  final normTitle = reco.title.trim().toLowerCase();
  if (_favoriteTokens(favorites).isNotEmpty && tmdbTitles.contains(normTitle)) {
    a = (a + 0.08).clamp(0.0, 1.0);
  }
  return a;
}

/// Normalise un titre pour la correspondance TMDB (cas, espaces).
String _normTitle(String title) => title.trim().toLowerCase();
