import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/channel_labels.dart';
import 'package:netfelix/library_taxonomy.dart';
import 'package:netfelix/models.dart';
import 'package:netfelix/unified_library.dart';

void main() {
  final cards = UnifiedLibrary.build([
    CachedPlaylist(
        const PlaylistSource(name: 'A', url: 'https://a.org/l.m3u'),
        jsonEncode([
          for (final (index, name) in const [
            'ES: DAZN 1',
            'ES: Zeta; "uno"',
            '+24',
            'Prey (2021)'
          ].indexed)
            {
              'name': name,
              'url': 'https://a.org/usuario/clave/$index',
              'group': 'VIP'
            }
        ]),
        const {},
        isLocal: false)
  ]);
  String sheet([Map<String, ChannelLabel> labels = const {}]) =>
      utf8.decode(ChannelSheet.encode(
          cards,
          (card) =>
              labels[ChannelSheet.keyOf(card, card.section!)] ??
              ChannelSheet.automatic(card)));

  test('exporta los canales sin enlaces ni credenciales', () {
    final text = sheet();
    expect(text, contains('ES: DAZN 1;TV;Deportes;España;'));
    expect(text, contains('"ES: Zeta; ""uno""";TV;Otros;España;Sí;'));
    expect(text, contains(";'+24;TV;"));
    expect(text, isNot(contains('clave')));
    expect(text, isNot(contains('Prey')));
  });

  test('importar sin cambios no guarda nada', () {
    final result = ChannelSheet.merge(utf8.encode(sheet()), cards, const {});
    expect(result.changed, 0);
    expect(result.labels, isEmpty);
    expect(result.unknown + result.invalid, 0);
  });

  test('importa lo editado y avisa de lo nuevo', () {
    final edited = sheet()
        .replaceFirst('ES: DAZN 1;TV;Deportes;España', 'x;tv;Motor;espana')
        .replaceFirst(';TV;Otros;España', ';Radio;Otros;España');
    final result = ChannelSheet.merge(
        utf8.encode('$edited\r\nid_0;Viejo;TV;Cine;Italia;;;1'),
        cards, const {});
    expect(result.changed, 1);
    expect(result.newNames, {'Motor'});
    expect(result.unknown, 1);
    expect(result.invalid, 1);
    expect(result.labels.values.single,
        const ChannelLabel(LibrarySection.tv, 'Motor', 'España'));
    // Volver a la clasificación automática borra la etiqueta.
    final undone =
        ChannelSheet.merge(utf8.encode(sheet()), cards, result.labels);
    expect(undone.changed, 1);
    expect(undone.labels, isEmpty);
  });

  test('acepta lo que guarda Excel con comas o codificación antigua', () {
    final row =
        sheet().split('\r\n').firstWhere((line) => line.contains('DAZN'));
    final id = row.split(';').first;
    final result = ChannelSheet.merge(
        latin1.encode('ID,Sección,Categoría,País\r\n$id,TV,Música,Perú'),
        cards, const {});
    expect(result.newNames, isEmpty);
    expect(result.labels.values.single.theme, 'Música');
    expect(result.labels.values.single.country, 'Perú');
  });

  test('rechaza un archivo que no es la hoja', () {
    expect(() => ChannelSheet.merge(utf8.encode('a;b'), cards, const {}),
        throwsFormatException);
  });

  test('las etiquetas guardadas se recuperan', () {
    const label = ChannelLabel(LibrarySection.tv, 'Motor', '');
    expect(
        ChannelLabel.fromJson(jsonDecode(jsonEncode(label.toJson()))), label);
    expect(ChannelLabel.fromJson(['radio', 'x', '']), isNull);
  });
}
