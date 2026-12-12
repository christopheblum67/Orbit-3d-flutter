import 'package:material_ui/material_ui.dart';

/// Source des données de l'acteur
enum ActorSource {
  tmdb,
  tvmaze,
  omdb,
  ai,
  xtream,
}

/// Acteur/Casting - style Allociné
class Actor {
  final String id;
  final String name;
  final String character; // Rôle joué
  final String profilePath; // Photo de l'acteur (URL)
  final int order; // Ordre au générique
  final bool isGuestStar; // True pour les invités spéciaux (séries)
  final ActorSource source; // Source des données

  Actor({
    required this.id,
    required this.name,
    required this.character,
    required this.profilePath,
    this.order = 0,
    this.isGuestStar = false,
    this.source = ActorSource.xtream,
  });

  factory Actor.fromMap(Map<String, dynamic> map) {
    return Actor(
      id: map['id']?.toString() ?? map['cast_id']?.toString() ?? '',
      name: map['name']?.toString() ?? map['original_name']?.toString() ?? '',
      character: map['character']?.toString() ?? map['role']?.toString() ?? '',
      profilePath: map['profile_path']?.toString() ??
          map['profile_url']?.toString() ??
          '',
      // Xtream renvoie souvent `"order": "3"` (chaine) et un panel peut
      // serialiser en double : le cast direct sur un `int` non nullable
      // echouait. On passe par un parse tolerant.
      order: _asInt(map['order'] ?? map['cast_id'], 0),
      isGuestStar: map['guest_star'] == true ||
          map['type'] == 'Guest Star' ||
          map['credit_id']?.toString().contains('guest') == true,
      source: _parseSource(map['source']),
    );
  }

  /// Conversion tolérante d'une valeur de panel en `int`.
  static int _asInt(Object? v, int fallback) {
    if (v == null) return fallback;
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? fallback;
    return fallback;
  }

  static ActorSource _parseSource(dynamic source) {
    if (source == null) return ActorSource.xtream;
    final str = source.toString().toLowerCase();
    if (str.contains('tmdb')) return ActorSource.tmdb;
    if (str.contains('tvmaze')) return ActorSource.tvmaze;
    if (str.contains('omdb')) return ActorSource.omdb;
    if (str.contains('ai')) return ActorSource.ai;
    return ActorSource.xtream;
  }

  String get profileUrl {
    if (profilePath.isEmpty) return '';
    if (profilePath.startsWith('http')) return profilePath;
    // TMDB/TVmaze utilisent le même format de base d'image
    return 'https://image.tmdb.org/t/p/w185$profilePath';
  }

  /// Découpe une liste de noms fournie par un panel sous forme de chaîne.
  ///
  /// Les panels Xtream « fusionnent » parfois plusieurs acteurs dans une seule
  /// valeur (`"Nom A, Nom B"`, `"Nom A / Nom B"`, `"Nom A et Nom B"` ou avec
  /// des retours à la ligne). Sans ce découpage, le carrousel n'affichait
  /// qu'un seul acteur dont le nom contenait tout le casting.
  static List<String> splitNames(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    return normalized
        .split(RegExp(r'\s*(?:,|;|\||/|\n|\s+et\s+)\s*', caseSensitive: false))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// Construit une liste d'[Actor] depuis une valeur panel (`List` de `Map`
  /// ou chaîne fusionnée). Retourne le contenu de [fallback] si rien
  /// d'exploitable.
  ///
  /// La liste renvoyée est TOUJOURS modifiable (growable) : les appelants
  /// trient le casting avec `List.sort`, qui lève `UnsupportedError` sur une
  /// liste `const`/non modifiable. Le repli par défaut était `const []`, ce qui
  /// faisait échouer la construction de CHAQUE entrée de `get_vod_streams`
  /// (cast absent → repli const → `sort` → exception → catalogue vide).
  /// Ne jamais retourner directement [fallback] : il peut être `const`.
  static List<Actor> listFromDynamic(dynamic raw, {List<Actor> fallback = const []}) {
    if (raw is List) {
      final out = <Actor>[];
      for (final e in raw) {
        if (e is Map) {
          try {
            final actor = Actor.fromMap(Map<String, dynamic>.from(e));
            // Un seul élément dont le nom est une liste fusionnée : on éclate.
            if (out.isEmpty && raw.length == 1 && actor.name.contains(',')) {
              final names = splitNames(actor.name);
              if (names.length > 1) {
                return names
                    .map(
                      (n) => actor.copyWith(
                        id: n.hashCode.toString(),
                        name: n,
                        character: '',
                        profilePath: '',
                      ),
                    )
                    .toList();
              }
            }
            out.add(actor);
          } catch (_) {
            // entrée invalide ignorée
          }
        }
      }
      return out.isNotEmpty ? out : List<Actor>.of(fallback);
    }
    if (raw is String && raw.trim().isNotEmpty) {
      final names = splitNames(raw);
      return names
          .map(
            (name) => Actor(
              id: name.hashCode.toString(),
              name: name,
              character: '',
              profilePath: '',
            ),
          )
          .toList();
    }
    return List<Actor>.of(fallback);
  }

  bool get hasProfile => profilePath.isNotEmpty;

  Actor copyWith({
    String? id,
    String? name,
    String? character,
    String? profilePath,
    int? order,
    bool? isGuestStar,
    ActorSource? source,
  }) {
    return Actor(
      id: id ?? this.id,
      name: name ?? this.name,
      character: character ?? this.character,
      profilePath: profilePath ?? this.profilePath,
      order: order ?? this.order,
      isGuestStar: isGuestStar ?? this.isGuestStar,
      source: source ?? this.source,
    );
  }
}

/// Membre de l'équipe technique (réalisateur, scénariste, producteur, etc.)
class CrewMember {
  final String id;
  final String name;
  final String job; // Réalisateur, Scénariste, Producteur, Musique, etc.
  final String department; // Directing, Writing, Production, Sound, etc.
  final String profilePath; // Photo
  final int order;

  CrewMember({
    required this.id,
    required this.name,
    required this.job,
    required this.department,
    required this.profilePath,
    this.order = 0,
  });

  factory CrewMember.fromMap(Map<String, dynamic> map) {
    return CrewMember(
      id: map['id']?.toString() ?? map['credit_id']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      job: map['job']?.toString() ?? '',
      department: map['department']?.toString() ?? '',
      profilePath: map['profile_path']?.toString() ??
          map['profile_url']?.toString() ??
          '',
      order: Actor._asInt(map['order'], 0),
    );
  }

  String get profileUrl {
    if (profilePath.isEmpty) return '';
    if (profilePath.startsWith('http')) return profilePath;
    return 'https://image.tmdb.org/t/p/w185$profilePath';
  }

  bool get hasProfile => profilePath.isNotEmpty;

  /// Icône selon le département
  IconData get departmentIcon {
    switch (department.toLowerCase()) {
      case 'directing':
        return Icons.movie_outlined;
      case 'writing':
        return Icons.edit_outlined;
      case 'production':
        return Icons.business_outlined;
      case 'sound':
        return Icons.music_note_outlined;
      case 'camera':
        return Icons.videocam_outlined;
      case 'editing':
        return Icons.content_cut_outlined;
      case 'art':
        return Icons.palette_outlined;
      case 'costume':
        return Icons.checkroom_outlined;
      case 'visual effects':
        return Icons.auto_fix_high_outlined;
      default:
        return Icons.person_outline;
    }
  }

  /// Couleur selon le département
  Color get departmentColor {
    switch (department.toLowerCase()) {
      case 'directing':
        return Colors.redAccent;
      case 'writing':
        return Colors.blueAccent;
      case 'production':
        return Colors.greenAccent;
      case 'sound':
        return Colors.orangeAccent;
      case 'camera':
        return Colors.purpleAccent;
      case 'editing':
        return Colors.tealAccent;
      case 'art':
        return Colors.pinkAccent;
      case 'costume':
        return Colors.amberAccent;
      case 'visual effects':
        return Colors.deepOrangeAccent;
      default:
        return Colors.grey;
    }
  }
}

/// Casting complet d'un film
class MovieCredits {
  final List<Actor> cast;
  final List<CrewMember> crew;

  MovieCredits({required this.cast, required this.crew});

  factory MovieCredits.fromMap(Map<String, dynamic> map) {
    // Torère les deux formats des panels Xtream :
    //  - listes d'objets TMDB-like : [{"name": "...", "character": "..."}]
    //  - simples listes de noms : [{"name": "Tom Hanks"}, ...] ou regroupées
    //    en une chaîne (les panels « CAM » renvoient souvent cast = string)
    final rawCast = map['cast'];
    final castList = _toActors(rawCast);
    final rawCrew = map['crew'];
    final crewList = _toCrew(rawCrew);

    // Trier le cast par ordre (générique)
    castList.sort((a, b) => a.order.compareTo(b.order));
    // Trier l'équipe par département puis ordre
    crewList.sort((a, b) {
      final deptCompare = a.department.compareTo(b.department);
      if (deptCompare != 0) return deptCompare;
      return a.order.compareTo(b.order);
    });

    return MovieCredits(cast: castList, crew: crewList);
  }

  static List<Actor> _toActors(dynamic raw) {
    final result = <Actor>[];
    final items = _flatten(raw);
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is Map) {
        final map = Map<String, dynamic>.from(item);
        final name =
            map['name']?.toString() ?? map['original_name']?.toString() ?? '';
        if (name.trim().isEmpty) continue;
        // Entree invalide ignoree : un cast de credit ne doit pas faire
        // echouer la fiche entiere (le casting s'affiche vide a la place).
        try {
          result.add(Actor.fromMap(map));
        } catch (_) {
          continue;
        }
      } else if (item != null) {
        final name = '$item'.trim();
        if (name.isEmpty) continue;
        result.add(
          Actor(
            id: 'xtream-$name',
            name: name,
            character: '',
            profilePath: '',
            order: i,
          ),
        );
      }
    }
    return result;
  }

  static List<CrewMember> _toCrew(dynamic raw) {
    final result = <CrewMember>[];
    final items = _flatten(raw);
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is Map) {
        final map = Map<String, dynamic>.from(item);
        final name = map['name']?.toString() ?? '';
        if (name.trim().isEmpty) continue;
        try {
          result.add(CrewMember.fromMap(map));
        } catch (_) {
          continue;
        }
      } else if (item != null) {
        final name = '$item'.trim();
        if (name.isEmpty) continue;
        result.add(
          CrewMember(
            id: 'xtream-$name',
            name: name,
            job: '',
            department: '',
            profilePath: '',
            order: i,
          ),
        );
      }
    }
    return result;
  }

  /// Normalise les formats de cast/crew rencontrés sur les panels :
  ///  - une liste (d'objets ou de strings),
  ///  - une chaîne unique (séparateurs ; | , /)
  static List<dynamic> _flatten(dynamic raw) {
    if (raw == null) return const [];
    if (raw is List) return raw;
    if (raw is String) {
      if (raw.trim().isEmpty) return const [];
      final hasDelimiter = RegExp(r'[;|/]').hasMatch(raw);
      if (hasDelimiter) {
        return raw
            .split(RegExp(r'[;|/]'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
      }
      return [raw];
    }
    if (raw is Map) return [raw];
    return [raw];
  }

  /// Acteurs principaux (premiers 10-15)
  List<Actor> get mainCast => cast.take(15).toList();

  /// Équipe technique groupée par département
  Map<String, List<CrewMember>> get crewByDepartment {
    final map = <String, List<CrewMember>>{};
    for (final member in crew) {
      map.putIfAbsent(member.department, () => []).add(member);
    }
    return map;
  }

  /// Réalisateurs
  List<CrewMember> get directors => crew
      .where(
        (m) =>
            m.department.toLowerCase() == 'directing' &&
            m.job.toLowerCase().contains('director'),
      )
      .toList();

  /// Scénaristes
  List<CrewMember> get writers =>
      crew.where((m) => m.department.toLowerCase() == 'writing').toList();

  /// Producteurs
  List<CrewMember> get producers =>
      crew.where((m) => m.department.toLowerCase() == 'production').toList();
}
