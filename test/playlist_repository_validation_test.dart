import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:netfelix/playlist_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('una sincronización posterior conserva el filtrado', () async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((_) async => http.Response(
        '#EXTM3U\n#EXTINF:-1,Video\nhttps://example.org/video.mp4\n'
        '#EXTINF:-1,Página\nhttps://example.org/page.html\n',
        200));
    final repository = PlaylistRepository(client);
    const source = 'https://example.org/list.m3u';
    final raw = await repository.sync(source, includeInvalid: true);
    expect(raw.entries.length, 2);
    await repository.saveValidated(
        source, [raw.entries.first], {'https://example.org/page.html'});
    final refreshed = await repository.sync(source);
    expect(refreshed.entries.map((entry) => entry.name), ['Video']);
    expect((await repository.loadCached(source)).length, 1);
    client.close();
  });
}
