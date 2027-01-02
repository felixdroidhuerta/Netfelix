import 'dart:convert';
import 'dart:io';

import 'library_cards.dart';
import 'library_taxonomy.dart';
import 'models.dart';

/// Guarda el resultado de unir las listas para no repetirlo en cada arranque:
/// en un televisor puede tardar minutos.
///
/// Va una ficha por línea, para no tener el archivo entero en memoria.
class UnifiedSnapshot {
  /// Hay que subirla al cambiar las reglas de unión o de clasificación.
  static const version = 1;
  static const _end = '"fin"';

  static void write(File file, String signature, List<LibraryCard> cards) {
    final sources = <PlaylistSource, int>{};
    for (final card in cards) {
      for (final part in card.parts) {
        sources.putIfAbsent(part.source, () => sources.length);
      }
    }
    // Grupos y logotipos se repiten miles de veces: la primera vez se escribe
    // el texto y después su número.
    final texts = <String, int>{};
    Object short(String value) {
      final known = texts[value];
      if (known != null) return known;
      texts[value] = texts.length;
      return value;
    }

    file.parent.createSync(recursive: true);
    final partial = File('${file.path}.tmp');
    final output = partial.openSync(mode: FileMode.write);
    try {
      final buffer = StringBuffer();
      void flush() {
        output.writeFromSync(utf8.encode(buffer.toString()));
        buffer.clear();
      }

      buffer.writeln(jsonEncode([
        version,
        signature,
        [for (final source in sources.keys) source.toJson()]
      ]));
      for (final card in cards) {
        buffer.writeln(jsonEncode([
          card.title,
          short(card.subtitle),
          card.grouped,
          card.isChannel,
          card.section!.index,
          card.theme,
          card.country,
          [
            for (final part in card.parts)
              [
                sources[part.source],
                part.card.title,
                short(part.card.subtitle),
                part.card.grouped,
                part.card.isChannel,
                [
                  for (final option in part.card.options)
                    [
                      option.name,
                      option.url,
                      short(option.group),
                      short(option.logo),
                      short(option.source),
                    ]
                ],
              ]
          ],
        ]));
        if (buffer.length > 1 << 20) flush();
      }
      buffer.writeln(_end);
      flush();
    } finally {
      output.closeSync();
    }
    partial.renameSync(file.path);
  }

  /// Devuelve null si no hay copia, está incompleta o las listas han cambiado.
  /// [hidden] son los enlaces quitados de cada lista después de guardarla.
  static Future<List<LibraryCard>?> read(
      File file, String signature, Map<String, Set<String>> hidden) async {
    if (!await file.exists()) return null;
    try {
      final cards = <LibraryCard>[];
      final texts = <String>[];
      String long(dynamic value) {
        if (value is int) return texts[value];
        texts.add(value as String);
        return value;
      }

      List<PlaylistSource>? sources;
      await for (final line in file
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (line == _end) return cards;
        final row = jsonDecode(line) as List;
        if (sources == null) {
          if (row[0] != version || row[1] != signature) return null;
          sources = [
            for (final item in row[2] as List)
              PlaylistSource.fromJson(item as Map<String, dynamic>)
          ];
          continue;
        }
        // Los textos se leen en el mismo orden en que se escribieron.
        final subtitle = long(row[1]);
        final parts = <CardPart>[];
        final urls = <String>{};
        final options = <MediaEntry>[];
        for (final part in row[7] as List) {
          final source = sources[part[0] as int];
          final removed = hidden[source.url] ?? const <String>{};
          final group = long(part[2]);
          final entries = <MediaEntry>[];
          for (final item in part[5] as List) {
            final entry = MediaEntry(
                name: item[0] as String,
                url: item[1] as String,
                group: long(item[2]),
                logo: long(item[3]),
                source: long(item[4]));
            if (removed.contains(entry.url)) continue;
            entries.add(entry);
            if (urls.add(entry.url)) options.add(entry);
          }
          if (entries.isEmpty) continue;
          parts.add(CardPart(
              source,
              LibraryCard(
                  title: part[1] as String,
                  subtitle: group,
                  options: entries,
                  grouped: part[3] as bool,
                  isChannel: part[4] as bool)));
        }
        if (options.isEmpty) continue;
        cards.add(LibraryCard(
          title: row[0] as String,
          subtitle: subtitle,
          options: options,
          grouped: row[2] as bool,
          isChannel: row[3] as bool,
          section: LibrarySection.values[row[4] as int],
          theme: row[5] as String?,
          country: row[6] as String?,
          parts: parts,
        )..searchText);
      }
    } catch (_) {
      // Una copia dañada se descarta y las listas se vuelven a unir.
    }
    return null;
  }
}
