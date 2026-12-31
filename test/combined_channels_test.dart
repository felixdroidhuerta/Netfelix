import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/combined_channels.dart';
import 'package:netfelix/library_cards.dart';
import 'package:netfelix/models.dart';

void main() {
  test('agrupa calidades y conserva la URL del origen preferido', () {
    const first =
        PlaylistSource(name: 'Lista 2', url: 'https://example.org/2.m3u');
    const second =
        PlaylistSource(name: 'Lista 1', url: 'https://example.org/1.m3u');
    final channels = <String, CombinedChannel>{};
    CombinedChannels.addSource(channels, first, const [
      MediaEntry(
          name: 'ES: (HD) MAX PPV',
          url: 'https://example.org/2/live',
          group: 'TV')
    ]);
    CombinedChannels.addSource(channels, second, const [
      MediaEntry(
          name: 'ES: (FHD) MAX PPV',
          url: 'https://example.org/1/live',
          group: 'TV',
          logo: 'https://example.org/max.png')
    ]);
    expect(channels, hasLength(1));
    final channel = channels.values.single;
    expect(channel.entry.url, 'https://example.org/2/live');
    expect(channel.entry.logo, 'https://example.org/max.png');
    expect(channel.sourceCount, 2);
    expect(channel.options.map((item) => (item.url, item.source)), [
      ('https://example.org/2/live', 'Lista 2'),
      ('https://example.org/1/live', 'Lista 1'),
    ]);
    final card = buildLibraryCards(
      [for (final item in channel.options) MediaEntry.fromJson(item.toJson())],
      groupW3uOptions: false,
      sourceName: 'Cine',
      onlyChannels: true,
    ).single;
    expect(card.options.length, 2);
    expect(card.menuOptions.last.$2, contains('Lista 1'));
  });

  test('excluye películas marcadas como VOD', () {
    const source =
        PlaylistSource(name: 'Lista 1', url: 'https://example.org/1.m3u');
    final channels = <String, CombinedChannel>{};
    CombinedChannels.addSource(channels, source, const [
      MediaEntry(
          name: 'Película X',
          url: 'https://example.org/movie/1',
          group: 'VOD | Cine'),
      MediaEntry(
          name: 'Canal TV', url: 'https://example.org/live/1', group: 'TV'),
    ]);
    expect(channels.values.map((item) => item.entry.name), ['Canal TV']);
  });
}
