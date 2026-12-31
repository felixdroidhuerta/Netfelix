import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/library_taxonomy.dart';
import 'package:netfelix/models.dart';
import 'package:netfelix/unified_library.dart';

void main() {
  CachedPlaylist playlist(String name, List<MediaEntry> entries,
          {Set<String> hidden = const {}}) =>
      CachedPlaylist(PlaylistSource(name: name, url: 'https://$name.org/l.m3u'),
          jsonEncode(entries.map((entry) => entry.toJson()).toList()), hidden,
          isLocal: false);

  test('une todas las listas y reparte por sección', () async {
    final cards = await UnifiedLibrary.load([
      playlist('A', const [
        MediaEntry(name: 'La 1', url: 'https://a.org/1', group: 'TV'),
        MediaEntry(name: 'Drácula', url: 'https://a.org/2', group: 'Cine 1931'),
        MediaEntry(name: 'Capítulo 1', url: 'https://a.org/3', group: 'Dexter'),
      ]),
      playlist('rota', const []),
      CachedPlaylist(const PlaylistSource(name: 'x', url: 'https://x.org/l'),
          '{dañada', const {},
          isLocal: false),
      playlist('B', const [
        MediaEntry(name: 'LA 1 HD', url: 'https://b.org/1', group: 'Deportes'),
        MediaEntry(name: 'La 1', url: 'https://b.org/oculta', group: 'TV'),
        MediaEntry(name: 'Drácula', url: 'https://b.org/2', group: 'Cine 1931'),
        MediaEntry(name: 'Drácula', url: 'https://b.org/4', group: 'Cine 1992'),
        MediaEntry(name: 'Capítulo 1', url: 'https://b.org/5', group: 'Lost'),
      ], hidden: {
        'https://b.org/oculta'
      }),
    ]);
    expect(
        cards.map((card) => (card.title, card.subtitle, card.options.length)), [
      ('La 1', 'TV', 2),
      ('Drácula', 'Cine 1931', 2),
      ('Capítulo 1', 'Dexter', 1),
      ('Drácula', 'Cine 1992', 1),
      ('Capítulo 1', 'Lost', 1),
    ]);
    expect(cards[0].section, LibrarySection.tv);
    expect(cards[0].theme, 'Deportes');
    expect(cards[1].section, LibrarySection.movies);
    expect(cards[1].menuOptions.last.$2, 'Opción 2 · Drácula · B');
    expect(cards[1].matches('dracula'), isTrue);
  });

  test('el tema de cualquier lista prevalece sobre el país', () {
    final cards = UnifiedLibrary.build([
      playlist('A', const [
        MediaEntry(name: 'ES: Uno', url: 'https://a.org/1', group: 'ES | TOP'),
        MediaEntry(name: 'ES: Dos', url: 'https://a.org/2', group: 'ES | TOP'),
      ]),
      playlist('B', const [
        MediaEntry(name: 'ES: Uno', url: 'https://b.org/1', group: 'Noticias'),
      ]),
    ]);
    expect(cards.map((card) => card.country), contains('España'));
    expect(cards.first.theme, 'Noticias');
  });
}
