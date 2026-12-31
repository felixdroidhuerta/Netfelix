import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:netfelix/link_validator.dart';
import 'package:netfelix/video_resolver.dart';

void main() {
  final page = Uri.parse('https://example.org/a/b');

  test('encuentra vídeo relativo declarado en una página', () {
    final video =
        OpenPageResolver.find('<video><source src="../v.mp4"></video>', page);
    expect(video?.uri.toString(), 'https://example.org/v.mp4');
  });

  test('encuentra contentUrl y descarta otra página web', () {
    final video = OpenPageResolver.find(
        '<script type="application/ld+json">'
        '{"video":{"contentUrl":"/movie.m3u8"}}'
        '</script>',
        page);
    expect(video?.uri.toString(), 'https://example.org/movie.m3u8');
    expect(
        OpenPageResolver.find(
            '<meta property="og:video" content="/watch/123">', page),
        isNull);
  });

  test('encuentra el HLS declarado por JWPlayer en StreamRuby', () {
    final result =
        OpenPageResolver.find('''<script type="custom-text/javascript">
        jwplayer("vplayer").setup({
          sources: [{file:"https://cdn.example/master.m3u8?token=abc"}]
        });
        </script>''', Uri.parse('https://streamruby.com/6r995mzaalz4.html'));
    expect(result?.uri.toString(), 'https://cdn.example/master.m3u8?token=abc');
    expect(result?.headers['User-Agent'], browserUserAgent);
    expect(result?.headers['Referer'], 'https://streamruby.com/');
  });

  test('Internet Archive usa la API pública', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/metadata/example');
      return http.Response(
          jsonEncode({
            'files': [
              {'name': 'cover.jpg'},
              {'name': 'movie.mp4'}
            ]
          }),
          200);
    });
    final result = await InternetArchiveResolver(client)
        .resolve(Uri.parse('https://archive.org/details/example'));
    expect(result?.uri.toString(),
        'https://archive.org/download/example/movie.mp4');
  });

  test('PeerTube usa la lista de reproducción pública', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/v1/videos/abc');
      return http.Response(
          jsonEncode({
            'streamingPlaylists': [
              {'playlistUrl': 'https://videos.example/hls.m3u8'}
            ]
          }),
          200);
    });
    final result = await PeerTubeResolver(client)
        .resolve(Uri.parse('https://videos.example/w/abc'));
    expect(result?.uri.toString(), 'https://videos.example/hls.m3u8');
  });

  test('Vidara obtiene HLS de su API de reproducción', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/stream');
      expect(jsonDecode(request.body)['filecode'], 'HrLCZNkaSU39r');
      return http.Response(
          jsonEncode({'streaming_url': 'https://cdn.example/video.m3u8'}), 200);
    });
    final result = await VidaraResolver(client)
        .resolve(Uri.parse('https://vidara.so/e/HrLCZNkaSU39r'));
    expect(result?.uri.toString(), 'https://cdn.example/video.m3u8');
    expect(result?.headers['Referer'], 'https://vidara.so/');
  });

  test('un dominio manual usa el protocolo de Vidara', () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'otro.example');
      expect(request.url.path, '/api/stream');
      return http.Response(
          jsonEncode({'streaming_url': 'https://cdn.example/otro.m3u8'}), 200);
    });
    final result = await VidaraResolver(client, extraHosts: {'otro.example'})
        .resolve(Uri.parse('https://otro.example/e/abc'));
    expect(result?.uri.toString(), 'https://cdn.example/otro.m3u8');
  });

  test('Jellyfin no envía la clave a otro servidor', () async {
    final resolver = JellyfinResolver(Uri.parse('http://nas:8096'), 'clave');
    expect(
        await resolver.resolve(Uri.parse('http://otro/web/#/details?id=abc')),
        isNull);
    final own = await resolver
        .resolve(Uri.parse('http://nas:8096/web/#/details?id=abc'));
    expect(own?.headers['Authorization'], contains('clave'));
  });

  test('la revisión conserva una página HTML con vídeo declarado', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/page') {
        return http.Response(
            '<html><video src="/video.mp4"></video></html>', 200,
            headers: {'content-type': 'text/html'});
      }
      if (request.url.path == '/video.mp4') {
        return http.Response(
            String.fromCharCodes([
              0,
              0,
              0,
              24,
              102,
              116,
              121,
              112,
              105,
              115,
              111,
              109,
              0,
              0,
              0,
              0,
              105,
              115,
              111,
              109,
              109,
              112,
              52,
              50
            ]),
            200,
            headers: {'content-type': 'video/mp4'});
      }
      return http.Response('', 404);
    });
    expect(await LinkValidator(client).check('https://example.org/page'),
        MediaLinkVerdict.playable);
  });

  test('la revisión conserva una página Vidara con HLS', () async {
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/e/abc':
          return http.Response('<html>Reproductor</html>', 200,
              headers: {'content-type': 'text/html'});
        case '/api/stream':
          return http.Response(
              jsonEncode({'streaming_url': 'https://cdn.example/master.m3u8'}),
              200);
        case '/master.m3u8':
          return http.Response(
              '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=500000\nvideo.mp4\n', 200,
              headers: {'content-type': 'application/vnd.apple.mpegurl'});
        case '/video.mp4':
          return http.Response(
              String.fromCharCodes([
                0,
                0,
                0,
                24,
                102,
                116,
                121,
                112,
                105,
                115,
                111,
                109,
                0,
                0,
                0,
                0,
                105,
                115,
                111,
                109,
                109,
                112,
                52,
                50
              ]),
              200,
              headers: {'content-type': 'video/mp4'});
      }
      return http.Response('', 404);
    });
    expect(await LinkValidator(client).check('https://vidara.so/e/abc'),
        MediaLinkVerdict.playable);
  });
}
