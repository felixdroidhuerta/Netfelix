import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/library_cards.dart';
import 'package:netfelix/models.dart';
import 'package:netfelix/unified_library.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('netfelix'));
  tearDown(() => folder.deleteSync(recursive: true));

  CachedPlaylist playlist(String name, List<MediaEntry> entries) =>
      CachedPlaylist(PlaylistSource(name: name, url: 'https://$name.org/l'),
          jsonEncode([for (final entry in entries) entry.toJson()]), const {},
          isLocal: false);
  final lists = [
    playlist('a', const [
      MediaEntry(name: 'ES: La 1', url: 'https://a.org/1', group: 'TV'),
      MediaEntry(name: 'Prey (2021)', url: 'https://a.org/2', group: 'Cine'),
    ]),
    playlist('b', const [
      MediaEntry(
          name: 'ES: La 1 HD', url: 'https://b.org/1', group: 'TV', logo: 'x'),
    ]),
  ];
  Object describe(List<LibraryCard> cards) => [
        for (final card in cards)
          [
            card.title,
            card.subtitle,
            card.section,
            card.theme,
            card.country,
            card.isChannel,
            card.searchText,
            [for (final option in card.options) option.toJson()],
            [
              for (final part in card.parts)
                [part.source.url, part.card.title, part.card.options.length]
            ],
          ]
      ];

  test('la unión guardada se recupera igual', () async {
    final file = File('${folder.path}/todas.jsonl');
    final cards =
        await UnifiedLibrary.load(lists, snapshot: file, signature: 's');
    final saved = await UnifiedLibrary.restore(file, 's', const {});
    expect(describe(saved!), describe(cards));
    expect(cards.first.options, hasLength(2));
  });

  test('respeta los enlaces quitados después', () async {
    final file = File('${folder.path}/todas.jsonl');
    await UnifiedLibrary.load(lists, snapshot: file, signature: 's');
    final saved = await UnifiedLibrary.restore(file, 's', {
      'https://a.org/l': {'https://a.org/1', 'https://a.org/2'}
    });
    expect(saved, hasLength(1));
    expect(saved!.single.options.single.url, 'https://b.org/1');
  });

  test('no usa una copia antigua, cortada o inexistente', () async {
    final file = File('${folder.path}/todas.jsonl');
    expect(await UnifiedLibrary.restore(file, 's', const {}), isNull);
    await UnifiedLibrary.load(lists, snapshot: file, signature: 's');
    expect(await UnifiedLibrary.restore(file, 'otra', const {}), isNull);
    final lines = file.readAsLinesSync();
    file.writeAsStringSync(lines.take(lines.length - 1).join('\n'));
    expect(await UnifiedLibrary.restore(file, 's', const {}), isNull);
  });
}
