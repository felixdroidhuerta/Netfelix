import 'package:netfelix/main.dart' show parseLocalM3u;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/playlist_parser.dart';

void main() {
  test('importa M3U8 fuera de la pantalla', () async {
    final (entries, logo) = await compute(parseLocalM3u, (
      '#EXTM3U logo="https://example.org/a.png"\n#EXTINF:-1,Uno\nhttps://example.org/live.m3u8',
      Uri.parse('file:///lista.m3u8')
    ));
    expect(entries.single.name, 'Uno');
    expect(logo, 'https://example.org/a.png');
  });
  final base = Uri.parse('https://example.org/lists/main.w3u');

  test('M3U extrae nombre, grupo y URL relativa', () {
    final result = PlaylistParser.parse(
        '#EXTM3U\n#EXTINF:-1 group-title="Noticias" tvg-logo="logo.png",Canal A\ncanal.m3u8\n',
        base);
    expect(result.single.name, 'Canal A');
    expect(result.single.group, 'Noticias');
    expect(result.single.url, 'https://example.org/lists/canal.m3u8');
    expect(result.single.logo, 'https://example.org/lists/logo.png');
  });

  test('W3U recorre grupos y estaciones', () {
    final result = PlaylistParser.parse(
        '{"name":"Demo","groups":[{"name":"Grupo A","stations":[{"name":"Canal A","url":"https://example.org/a.m3u8"}]}]}',
        base);
    expect(result.single.name, 'Canal A');
    expect(result.single.group, 'Grupo A');
  });

  test('descarta esquemas no HTTP', () {
    final result = PlaylistParser.parse(
        '#EXTM3U\n#EXTINF:-1,Local\nfile:///secret\n', base);
    expect(result, isEmpty);
  });

  test('extrae miniatura de la fuente M3U y del canal W3U', () {
    expect(
        PlaylistParser.sourceLogo(
            '#EXTM3U logo="cover.png"\n#EXTINF:-1,Canal\ncanal.m3u8', base),
        'https://example.org/lists/cover.png');
    final w3u =
        '{"image":"cover.png","stations":[{"name":"Canal","url":"canal.m3u8","logo":"canal.png"}]}';
    expect(PlaylistParser.sourceLogo(w3u, base),
        'https://example.org/lists/cover.png');
    expect(PlaylistParser.parse(w3u, base).single.logo,
        'https://example.org/lists/canal.png');
  });

  test('recupera grupos W3U con comas finales y cierres sobrantes', () {
    const body = '''
{"image":"cover.png","groups":[
  {"name":"Grupo A","stations":[{"name":"Canal A","url":"a.m3u8"},]},
  {"name":"Grupo B","stations":[{"name":"Canal B","url":"b.m3u8"}]},
],}]}''';
    final entries = PlaylistParser.parse(body, base);
    expect(entries.map((e) => e.name), ['Canal A', 'Canal B']);
    expect(entries.map((e) => e.group), ['Grupo A', 'Grupo B']);
    expect(PlaylistParser.sourceLogo(body, base),
        'https://example.org/lists/cover.png');
  });

  test('catálogo conserva secciones, enlaces y miniaturas', () {
    final items = PlaylistParser.parseCatalog('''
{"name":"Índice","groups":[
  {"name":"Películas","image":"cover.png","stations":[
    {"name":"Opción","url":"movie.w3u","image":"poster.png"}]},
  {"name":"Aviso","url":""}
]}
''', base);
    expect(items.length, 2);
    expect(items.first.name, 'Películas');
    expect(items.first.image, 'https://example.org/lists/cover.png');
    expect(
        items.first.children.single.url, 'https://example.org/lists/movie.w3u');
    expect(items.first.children.single.image,
        'https://example.org/lists/poster.png');
    expect(items.last.url, isEmpty);
  });

  test('W3U limpia espacios alrededor de la URL', () {
    final result = PlaylistParser.parse(
        '{"stations":[{"name":"Opción","url":" https://example.org/e/abc "}]}',
        base);
    expect(result.single.url, 'https://example.org/e/abc');
  });

  test('una URL rota no impide cargar el resto de la lista', () {
    const w3u = '{"stations":['
        '{"name":"Rota","url":"1http://roto"},'
        '{"name":"Buena","url":"b.m3u8","logo":"1http://roto"}]}';
    const m3u = '#EXTM3U\n#EXTINF:-1,Rota\n1http://roto\n'
        '#EXTINF:-1 tvg-logo="1http://roto",Buena\nb.m3u8\n';
    for (final body in [w3u, m3u]) {
      final entry = PlaylistParser.parse(body, base).single;
      expect(entry.name, 'Buena');
      expect(entry.url, 'https://example.org/lists/b.m3u8');
      expect(entry.logo, isEmpty);
    }
    final item = PlaylistParser.parseCatalog(w3u, base).single;
    expect(item.name, 'Buena');
    expect(item.image, isEmpty);
  });

  test('una URL sin nombre ni ruta no provoca un fallo', () {
    for (final body in [
      '[{"url":"https://example.org"}]',
      '#EXTM3U\nhttps://example.org\n',
    ]) {
      expect(PlaylistParser.parse(body, base).single.name, 'Sin título');
    }
  });

  test('una coma dentro de un atributo no corta el nombre', () {
    final entry = PlaylistParser.parse(
            '#EXTM3U\n#EXTINF:-1 tvg-name="Uno, dos" group-title="Cine",Uno, dos\na.mp4\n',
            base)
        .single;
    expect(entry.name, 'Uno, dos');
    expect(entry.group, 'Cine');
  });
}
