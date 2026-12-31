import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/library_cards.dart';
import 'package:netfelix/models.dart';

void main() {
  test('agrupa las alternativas de una película y prioriza Opción 1', () {
    final entries = [
      const MediaEntry(
          name: '🇪🇸Trailer.',
          url: 'https://example.org/trailer',
          group: 'No respires',
          logo: 'https://example.org/poster.jpg'),
      const MediaEntry(
          name: 'Opcion 2.',
          url: 'https://example.org/2',
          group: 'No respires'),
      const MediaEntry(
          name: 'Opcion 1.',
          url: 'https://example.org/1',
          group: 'No respires'),
      const MediaEntry(
          name: 'capitulo 1',
          url: 'https://example.org/episode',
          group: 'Temporada 2'),
    ];
    final cards = buildLibraryCards(entries, groupW3uOptions: true);
    expect(cards.length, 2);
    expect(cards.first.title, 'No respires');
    expect(cards.first.primary.name, 'Opcion 1.');
    expect(cards.first.alternatives.length, 2);
    expect(cards.first.poster, 'https://example.org/poster.jpg');
    expect(cards.last.title, 'capitulo 1');
  });

  test('mantiene separados los canales M3U del mismo grupo', () {
    final cards = buildLibraryCards([
      const MediaEntry(
          name: 'Canal A', url: 'https://example.org/a', group: 'Noticias'),
      const MediaEntry(
          name: 'Canal B', url: 'https://example.org/b', group: 'Noticias'),
    ], groupW3uOptions: false);
    expect(cards.length, 2);
    expect(cards.map((card) => card.title), ['Canal A', 'Canal B']);
  });

  test('une los canales con el mismo nombre y conserva cada enlace', () {
    final cards = buildLibraryCards(const [
      MediaEntry(name: 'ES: La 1', url: 'https://a.org/1', group: 'TV'),
      MediaEntry(name: 'ES: La 2', url: 'https://a.org/2', group: 'TV'),
      MediaEntry(
          name: 'es: (FHD) LA 1',
          url: 'https://b.org/1',
          group: 'España',
          logo: 'https://b.org/1.png'),
      MediaEntry(
          name: 'ES: La 1 HD',
          url: 'https://c.org/1',
          group: 'TV',
          source: 'Lista 3'),
      MediaEntry(name: 'ES: La 1', url: 'https://a.org/1', group: 'TV'),
    ], groupW3uOptions: false);
    expect(cards.map((card) => card.title), ['ES: La 1', 'ES: La 2']);
    final card = cards.first;
    expect(card.primary.url, 'https://a.org/1');
    expect(card.poster, 'https://b.org/1.png');
    expect(card.menuOptions.map((item) => item.$2), [
      'Opción 1 · ES: La 1 · a.org',
      'Opción 2 · es: (FHD) LA 1 · b.org',
      'Opción 3 · ES: La 1 HD · Lista 3',
    ]);
    expect(cards.last.menuOptions, isEmpty);
  });

  test('el año distingue títulos que se llaman igual', () {
    final cards = buildLibraryCards(const [
      MediaEntry(name: 'Prey (2021)', url: 'https://a.org/1', group: 'TOP'),
      MediaEntry(name: 'Prey (2022)', url: 'https://a.org/2', group: 'TOP'),
      MediaEntry(name: 'Prey (2022)', url: 'https://a.org/3', group: 'NEW'),
    ], groupW3uOptions: false);
    expect(cards.map((card) => card.options.length), [1, 2]);
  });

  test('no une episodios ni películas que se llaman igual', () {
    final cards = buildLibraryCards(const [
      MediaEntry(name: 'Capítulo 1', url: 'https://a.org/1', group: 'Dexter'),
      MediaEntry(name: 'Capítulo 1', url: 'https://a.org/2', group: 'Perdidos'),
      MediaEntry(name: 'Drácula', url: 'https://a.org/3', group: 'Cine 1931'),
      MediaEntry(name: 'Drácula', url: 'https://a.org/4', group: 'Cine 1992'),
    ], groupW3uOptions: false);
    expect(cards.length, 4);
  });
}
