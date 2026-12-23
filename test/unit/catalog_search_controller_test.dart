import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_3d_flutter/core/utils/catalog_search_controller.dart';

void main() {
  group('rankSuggestionTitles', () {
    test('retire les étiquettes de langue et les doublons', () {
      expect(
        rankSuggestionTitles(
          ['|FR| Chat noir', '|EN| Chat noir', '[FR] Chat blanc'],
          'chat',
        ),
        ['Chat noir', 'Chat blanc'],
      );
    });

    test('classe début de titre, début de mot, puis contenu', () {
      expect(
        rankSuggestionTitles(
          ['Le grand chat', 'Achat compulsif', 'Chat botté', 'Matou'],
          'chat',
        ),
        ['Chat botté', 'Le grand chat', 'Achat compulsif'],
      );
    });

    test('ignore un titre qui ne correspond que par son genre', () {
      expect(rankSuggestionTitles(['Matou'], 'chat'), isEmpty);
    });

    test('limite le nombre de propositions', () {
      final titles = [for (var i = 0; i < 20; i++) 'Chat $i'];
      expect(rankSuggestionTitles(titles, 'chat', max: 4), hasLength(4));
    });
  });

  group('CatalogSearchController', () {
    const delay = Duration(milliseconds: 20);
    late List<String> fetched;
    late CatalogSearchController search;

    CatalogSearchController build({
      Future<List<String>> Function(String)? fetch,
    }) {
      return CatalogSearchController(
        fetchSuggestions: fetch ??
            (q) async {
              fetched.add(q);
              return ['|FR| $q noir', '|EN| $q noir', 'Le $q blanc'];
            },
        applyDelay: delay,
        suggestDelay: delay,
        editGrace: delay * 3,
      );
    }

    Future<void> settle() =>
        Future<void>.delayed(delay * 4 + const Duration(milliseconds: 20));

    setUp(() {
      fetched = [];
      search = build();
    });
    tearDown(() => search.dispose());

    test('moins de 3 lettres : ni filtre ni proposition', () async {
      search
        ..setEditing(true)
        ..text.text = 'ch'
        ..onChanged('ch');
      await settle();
      expect(search.applied, '');
      expect(fetched, isEmpty);
      expect(search.suggestions, isEmpty);
    });

    test('dès 3 lettres : filtre appliqué et titres proposés', () async {
      search
        ..setEditing(true)
        ..text.text = 'cha'
        ..onChanged('cha');
      await settle();
      expect(search.applied, 'cha');
      expect(fetched, ['cha']);
      expect(search.suggestions, ['cha noir', 'Le cha blanc']);
      expect(search.suggestionsVisible, isTrue);
    });

    test('revenir sous 3 lettres retire le filtre et les propositions',
        () async {
      search
        ..setEditing(true)
        ..onChanged('cha');
      await settle();
      search.onChanged('ch');
      expect(search.applied, '');
      expect(search.suggestions, isEmpty);
    });

    test('une réponse périmée ne remplace pas la plus récente', () async {
      final answers = <String, List<String>>{
        'cha': ['Chat lent'],
        'chat': ['Chat rapide'],
      };
      search.dispose();
      search = build(fetch: (q) async {
        if (q == 'cha') await Future<void>.delayed(delay * 6);
        return answers[q]!;
      });
      search
        ..setEditing(true)
        ..onChanged('cha');
      await Future<void>.delayed(delay * 2);
      search.onChanged('chat');
      await Future<void>.delayed(delay * 10);
      expect(search.suggestions, ['Chat rapide']);
    });

    test('la validation applique une saisie courte', () {
      search
        ..text.text = 'xy'
        ..submit();
      expect(search.applied, 'xy');
    });

    test('choisir un titre le recopie, filtre la grille et ferme la liste',
        () async {
      search
        ..setEditing(true)
        ..text.text = 'cha'
        ..onChanged('cha');
      await settle();
      search.applySuggestion('Chat noir');
      expect(search.text.text, 'Chat noir');
      expect(search.applied, 'Chat noir');
      expect(search.suggestions, isEmpty);
      expect(search.suggestionsVisible, isFalse);
    });

    test('clear retire le champ, le filtre et les propositions', () async {
      search
        ..setEditing(true)
        ..text.text = 'cha'
        ..onChanged('cha');
      await settle();
      search.clear();
      expect(search.text.text, isEmpty);
      expect(search.applied, '');
      expect(search.suggestions, isEmpty);
      await settle();
      expect(search.applied, '');
    });

    test('la liste reste affichée le temps que le focus y arrive', () async {
      search
        ..setEditing(true)
        ..onChanged('cha');
      await settle();
      search.setEditing(false);
      expect(search.suggestionsVisible, isTrue);
      await Future<void>.delayed(delay * 5);
      expect(search.suggestionsVisible, isFalse);

      search.setEditing(true);
      search.setEditing(false);
      search.setPanelFocused(true);
      await Future<void>.delayed(delay * 5);
      expect(search.suggestionsVisible, isTrue);
      search.setPanelFocused(false);
      expect(search.suggestionsVisible, isFalse);
    });

    test('hors saisie, les propositions ne sont pas visibles', () async {
      search.onChanged('cha');
      await settle();
      expect(search.suggestions, isNotEmpty);
      expect(search.suggestionsVisible, isFalse);
    });
  });
}
