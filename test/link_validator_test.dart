import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:netfelix/link_validator.dart';
import 'package:netfelix/models.dart';

void main() {
  test('descarta HTML y 404; conserva vídeo y error temporal', () async {
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/video':
          return http.Response.bytes([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70], 200,
              headers: {'content-type': 'application/octet-stream'});
        case '/pagina':
          return http.Response('<html>Sin vídeo</html>', 200,
              headers: {'content-type': 'text/html'});
        case '/ausente':
          return http.Response('', 404);
        case '/protegido':
          return http.Response('', 403);
        default:
          return http.Response('', 503);
      }
    });
    final entries = [
      for (final path in [
        'video',
        'pagina',
        'ausente',
        'protegido',
        'temporal'
      ])
        MediaEntry(name: path, url: 'https://example.org/$path'),
    ];
    final result = await LinkValidator(client, workers: 2).validateAll(entries);
    expect(result.cancelled, false);
    expect(result.progress.playable, 1);
    expect(result.progress.invalid, 2);
    expect(result.progress.uncertain, 2);
    expect(result.kept.map((entry) => entry.name),
        ['video', 'protegido', 'temporal']);
    client.close();
  });

  Future<MediaLinkVerdict> check(Map<String, http.Response> routes) async {
    final client = MockClient(
        (request) async => routes[request.url.path] ?? http.Response('', 404));
    addTearDown(client.close);
    return LinkValidator(client).check('https://example.org/x/main');
  }

  http.Response text(String body, [String type = 'text/plain']) =>
      http.Response(body, 200, headers: {'content-type': type});
  http.Response data(List<int> bytes,
          [String type = 'application/octet-stream']) =>
      http.Response.bytes(bytes, 200, headers: {'content-type': type});

  const live = '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\nold.ts\n'
      '#EXTINF:4,\nnew.ts\n';
  const vod = '$live#EXT-X-ENDLIST\n';

  test('confirma un directo HLS siguiendo variante y último fragmento',
      () async {
    expect(
        await check({
          '/x/main': text('#EXTM3U\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=1,CODECS="mp4a.40.2"\nradio.m3u8\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=2,RESOLUTION=1280x720\nhd/tv.m3u8\n'),
          '/x/hd/tv.m3u8': text(live, 'text/html'),
          '/x/hd/new.ts': data(_ts([0x0f, 0x1b])),
        }),
        MediaLinkVerdict.playable);
  });

  test('descarta radios HLS', () async {
    expect(
        await check({
          '/x/main': text(live),
          '/x/new.ts': data(_ts([0x0f]))
        }),
        MediaLinkVerdict.invalid);
    expect(
        await check({
          '/x/main': text('#EXTM3U\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=1,CODECS="mp4a.40.2"\nradio.m3u8\n'),
        }),
        MediaLinkVerdict.invalid);
  });

  test('sin fragmentos descarta un vídeo, pero no un directo', () async {
    expect(await check({'/x/main': text(vod)}), MediaLinkVerdict.invalid);
    expect(await check({'/x/main': text(live)}), MediaLinkVerdict.uncertain);
    expect(await check({'/x/main': text('#EXTM3U\n')}),
        MediaLinkVerdict.uncertain);
  });

  test('conserva un canal que ahora no emite', () async {
    expect(
        await check({
          '/x/main': text('#EXTM3U\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=2,RESOLUTION=640x360\ntv.m3u8\n'),
        }),
        MediaLinkVerdict.uncertain);
  });

  test('un HLS cifrado queda sin confirmar', () async {
    expect(
        await check({
          '/x/main': text(live.replaceFirst(
              '#EXTINF', '#EXT-X-KEY:METHOD=AES-128,URI="key"\n#EXTINF')),
          '/x/new.ts': data(List.generate(500, (i) => (i * 7) % 251)),
        }),
        MediaLinkVerdict.uncertain);
  });

  test('una lista que se enlaza a sí misma no entra en bucle', () async {
    expect(await check({'/x/main': text('#EXTM3U\nmain\n')}),
        MediaLinkVerdict.uncertain);
  });

  test('distingue vídeo y audio dentro de MP4', () async {
    expect(await check({'/x/main': data(_mp4('vide'))}),
        MediaLinkVerdict.playable);
    expect(await check({'/x/main': data(_mp4('soun'), 'video/mp4')}),
        MediaLinkVerdict.invalid);
  });

  test('descarta HTML aunque se anuncie como vídeo', () async {
    expect(
        await check({
          '/x/main': text('\n<!DOCTYPE html><title>x</title>', 'video/mp4')
        }),
        MediaLinkVerdict.invalid);
  });
}

/// Flujo TS mínimo: PAT, PMT con los tipos indicados y relleno.
List<int> _ts(List<int> streamTypes) {
  List<int> packet(int pid, List<int> section) => [
        0x47, 0x40 | (pid >> 8), pid & 0xff, 0x10, 0, //
        ...section,
        ...List.filled(183 - section.length, 0xff),
      ];
  final streams = [
    for (final type in streamTypes) ...[type, 0xe1, 0x01, 0xf0, 0x00]
  ];
  return [
    ...packet(0, [
      0, 0xb0, 13, 0, 1, 0xc1, 0, 0, 0, 1, 0xe1, 0x00, 0, 0, 0, 0 //
    ]),
    ...packet(0x100, [
      2, 0xb0, 13 + streams.length, 0, 1, 0xc1, 0, 0, 0xe1, 0x01, 0xf0, 0, //
      ...streams, 0, 0, 0, 0,
    ]),
    ...packet(0x1ff, const []),
  ];
}

List<int> _mp4(String handler) {
  List<int> box(String type, List<int> body) =>
      [0, 0, 0, body.length + 8, ...type.codeUnits, ...body];
  return [
    ...box('ftyp', 'isom'.codeUnits),
    ...box('moov',
        box('hdlr', [0, 0, 0, 0, 0, 0, 0, 0, ...handler.codeUnits, 0, 0])),
  ];
}
