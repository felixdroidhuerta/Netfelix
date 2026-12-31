import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/models.dart';
import 'package:netfelix/source_transfer.dart';

void main() {
  const original = [
    PlaylistSource(
        name: 'Deportes',
        url: 'https://example.org/list.m3u',
        logo: 'https://example.org/logo.png'),
    PlaylistSource(name: 'Catálogo', url: 'https://example.org/index.db'),
  ];

  test('exporta e importa nombres, URL y miniaturas', () {
    final result =
        SourceTransfer.parseAndMerge(SourceTransfer.export(original), []);
    expect(result.added, 2);
    expect(result.sources.map((s) => s.name), ['Deportes', 'Catálogo']);
    expect(result.sources.first.logo, original.first.logo);
  });

  test('fusiona sin reemplazar fuentes existentes', () {
    final result = SourceTransfer.parseAndMerge(
        SourceTransfer.export(original), [
      const PlaylistSource(
          name: 'Nombre local', url: 'https://example.org/list.m3u')
    ]);
    expect(result.added, 1);
    expect(result.duplicates, 1);
    expect(result.sources.first.name, 'Nombre local');
    expect(result.sources.last.name, 'Catálogo');
  });

  test('rechaza archivos ajenos y URL inválidas', () {
    expect(() => SourceTransfer.parseAndMerge('{"sources":[]}', []),
        throwsFormatException);
    expect(
        () => SourceTransfer.parseAndMerge(
            '{"format":"netfelix-sources","version":1,"sources":[{"name":"X","url":"file:///x"}]}',
            []),
        throwsFormatException);
  });

  test('exporta e importa una colección local con sus canales', () {
    const local =
        PlaylistSource(name: 'Mis canales', url: 'netfelix://collection/123');
    const channels = [
      MediaEntry(
          name: 'Canal Uno',
          url: 'https://example.org/live/1.m3u8',
          group: 'Noticias',
          logo: 'https://example.org/1.png')
    ];
    final body = SourceTransfer.export(
      [local],
      collections: {local.url: channels},
    );
    final result = SourceTransfer.parseAndMerge(body, []);
    expect(result.added, 1);
    expect(result.collections[local.url]?.single.name, 'Canal Uno');
    expect(result.collections[local.url]?.single.logo, channels.single.logo);
  });

  test('exporta e importa una lista M3U local con sus canales', () {
    const local =
        PlaylistSource(name: 'Archivo M3U8', url: 'netfelix://playlist/123');
    const channels = [
      MediaEntry(name: 'Canal', url: 'https://example.org/live.m3u8')
    ];
    final body = SourceTransfer.export(
      [local],
      collections: {local.url: channels},
    );
    final result = SourceTransfer.parseAndMerge(body, []);
    expect(result.collections[local.url]?.single.name, 'Canal');
  });
}
