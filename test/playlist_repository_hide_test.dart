import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:netfelix/models.dart';
import 'package:netfelix/playlist_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('quitar un canal remoto persiste tras volver a sincronizar', () async {
    final repository =
        PlaylistRepository(MockClient((request) async => http.Response(
              '#EXTM3U\n#EXTINF:-1,Uno\nhttps://example.org/1.m3u8\n'
              '#EXTINF:-1,Dos\nhttps://example.org/2.m3u8\n',
              200,
            )));
    const source = 'https://example.org/list.m3u';
    await repository.sync(source);
    await repository.hideEntries(source, ['https://example.org/1.m3u8']);
    expect((await repository.loadCached(source)).map((e) => e.name), ['Dos']);
    expect((await repository.sync(source)).entries.map((e) => e.name), ['Dos']);
  });

  test('una respuesta vacía avisa y no pisa la copia guardada', () async {
    var body = '#EXTM3U\n#EXTINF:-1,Uno\nhttps://example.org/1\n'
        '#EXTINF:-1,Dos\nhttps://example.org/2\n';
    final repository = PlaylistRepository(
        MockClient((request) async => http.Response(body, 200)));
    const source = 'https://example.org/list.m3u';
    await repository.sync(source);
    await repository.hideEntries(source, ['https://example.org/1']);
    body = '#EXTM3U\n';
    await expectLater(repository.sync(source), throwsFormatException);
    expect((await repository.loadCached(source)).map((e) => e.name), ['Dos']);
  });

  test('quitar un canal de colección local modifica su contenido', () async {
    final repository = PlaylistRepository(
        MockClient((request) async => http.Response('', 404)));
    final source = await repository.createLocalCollection(const [
      MediaEntry(name: 'Uno', url: 'https://example.org/1.m3u8'),
      MediaEntry(name: 'Dos', url: 'https://example.org/2.m3u8'),
    ]);
    await repository.hideEntries(source, ['https://example.org/1.m3u8']);
    expect((await repository.loadCached(source)).map((e) => e.name), ['Dos']);
  });

  test('una lista M3U importada queda como fuente local independiente',
      () async {
    final repository = PlaylistRepository(
        MockClient((request) async => http.Response('', 404)));
    final source = await repository.createLocalPlaylist(const [
      MediaEntry(name: 'Canal', url: 'https://example.org/canal.m3u8'),
    ]);
    expect(PlaylistRepository.isLocalSource(source), isTrue);
    expect(PlaylistRepository.isLocalCollection(source), isFalse);
    expect((await repository.loadCached(source)).single.name, 'Canal');
  });
}
