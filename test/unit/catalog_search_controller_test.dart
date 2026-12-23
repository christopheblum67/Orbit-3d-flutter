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
    late CatalogSearchController search;

    Future<void> settle() => Future<void>.delayed(delay * 3);

    setUp(() {
      search = CatalogSearchController(applyDelay: delay, editGrace: delay * 3);
    });
    tearDown(() => search.dispose());

    test('moins de 3 lettres : aucun filtre', () async {
      search
        ..text.text = 'ch'
        ..onChanged('ch');
      await settle();
      expect(search.applied, '');
    });

    test('dès 3 lettres : filtre appliqué après la pause de frappe', () async {
      search
        ..text.text = 'cha'
        ..onChanged('cha');
      expect(search.applied, '');
      await settle();
      expect(search.applied, 'cha');
    });

    test('revenir sous 3 lettres retire le filtre et les propositions',
        () async {
      search
        ..setEditing(true)
        ..onChanged('cha');
      await settle();
      search.setSuggestions(['Chat noir']);
      expect(search.suggestionsVisible, isTrue);
      search.onChanged('ch');
      expect(search.applied, '');
      expect(search.suggestions, isEmpty);
    });

    test('les propositions suivent la requête appliquée', () async {
      search
        ..setEditing(true)
        ..onChanged('cha');
      // Rien n'est proposé tant qu'aucune requête n'est appliquée.
      search.setSuggestions(['Chat noir']);
      expect(search.suggestions, isEmpty);
      await settle();
      search.setSuggestions(['Chat noir', 'Chaton']);
      expect(search.suggestions, ['Chat noir', 'Chaton']);
      // Une nouvelle requête garde les propositions jusqu'aux nouveaux résultats.
      search.onChanged('chat');
      await settle();
      expect(search.applied, 'chat');
      expect(search.suggestions, ['Chat noir', 'Chaton']);
      search.setSuggestions(['Chat noir']);
      expect(search.suggestions, ['Chat noir']);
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
      search.setSuggestions(['Chat noir']);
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
      search.setSuggestions(['Chat noir']);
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
      search.setSuggestions(['Chat noir']);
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
      search.setSuggestions(['Chat noir']);
      expect(search.suggestions, isNotEmpty);
      expect(search.suggestionsVisible, isFalse);
    });
  });
}
