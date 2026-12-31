import 'dart:convert';

import 'channel_countries.dart';
import 'combined_channels.dart';
import 'library_cards.dart';
import 'library_taxonomy.dart';

/// Clasificación de un canal. [country] vacío significa «sin país».
class ChannelLabel {
  const ChannelLabel(this.section, this.theme, this.country);
  final LibrarySection section;
  final String theme;
  final String country;

  List<String> toJson() => [section.name, theme, country];

  static ChannelLabel? fromJson(dynamic json) {
    if (json is! List || json.length != 3 || json.any((e) => e is! String)) {
      return null;
    }
    final section = ChannelSheet.sections.keys
        .where((item) => item.name == json[0])
        .firstOrNull;
    return section == null
        ? null
        : ChannelLabel(section, json[1] as String, json[2] as String);
  }

  @override
  bool operator ==(Object other) =>
      other is ChannelLabel &&
      other.section == section &&
      other.theme == theme &&
      other.country == country;

  @override
  int get hashCode => Object.hash(section, theme, country);
}

class LabelImport {
  const LabelImport(this.labels,
      {required this.changed,
      required this.unknown,
      required this.invalid,
      required this.newNames});

  final Map<String, ChannelLabel> labels;
  final int changed;

  /// Filas de canales que ya no están en las listas.
  final int unknown;

  /// Filas con una sección que no existe.
  final int invalid;

  /// Categorías y países que no estaban en Netfelix: nuevos o mal escritos.
  final Set<String> newNames;
}

/// Hoja de canales que se edita en Excel y se vuelve a importar.
class ChannelSheet {
  static const fileName = 'netfelix-canales.csv';
  static const sections = {
    LibrarySection.tv: 'TV',
    LibrarySection.movies: 'Películas',
    LibrarySection.series: 'Series',
  };
  static const _header = [
    'ID',
    'Canal',
    'Sección',
    'Categoría',
    'País',
    'Revisar',
    'Grupo original',
    'Enlaces',
  ];

  /// Clave con la que se guarda la etiqueta, o null si no es un canal.
  static String? keyOf(LibraryCard card, LibrarySection section) {
    if (section != LibrarySection.tv) return null;
    final key = CombinedChannels.key(card.title);
    return CombinedChannels.isGenericName(key) ? null : key;
  }

  /// Identificador corto. El prefijo evita que Excel lo tome por un número.
  static String idOf(String key) {
    var hash = 0xcbf29ce484222325;
    for (final byte in utf8.encode(key)) {
      hash = (hash ^ byte) * 0x100000001b3;
    }
    String half(int value) =>
        (value & 0xffffffff).toRadixString(16).padLeft(8, '0');
    return 'id_${half(hash >> 32)}${half(hash)}';
  }

  static ChannelLabel automatic(LibraryCard card) => ChannelLabel(
      card.section!, card.theme ?? LibraryTaxonomy.other, card.country ?? '');

  static List<int> encode(Iterable<LibraryCard> unified,
      ChannelLabel Function(LibraryCard card) labelOf) {
    final rows = <(ChannelLabel, List<String>)>[];
    for (final card in unified) {
      final key = keyOf(card, card.section!);
      if (key == null) continue;
      final label = labelOf(card);
      final review = label.theme == LibraryTaxonomy.other ||
          label.country.isEmpty && label.theme != LibraryTaxonomy.adult;
      rows.add((
        label,
        [
          idOf(key),
          card.title.trim(),
          sections[label.section]!,
          label.theme,
          label.country,
          review ? 'Sí' : '',
          card.subtitle.trim(),
          '${card.options.length}',
        ]
      ));
    }
    final order = {
      for (final (index, theme)
          in LibraryTaxonomy.ordered(rows.map((row) => row.$1.theme)).indexed)
        theme: index
    };
    rows.sort((a, b) {
      final theme = order[a.$1.theme]!.compareTo(order[b.$1.theme]!);
      if (theme != 0) return theme;
      final country = CombinedChannels.plain(a.$1.country)
          .compareTo(CombinedChannels.plain(b.$1.country));
      if (country != 0) return country;
      return a.$2[1].toLowerCase().compareTo(b.$2[1].toLowerCase());
    });
    final text = [_header, ...rows.map((row) => row.$2)]
        .map((row) => row.map(_escape).join(';'))
        .join('\r\n');
    // La marca inicial hace que Excel lea bien las tildes.
    return [0xef, 0xbb, 0xbf, ...utf8.encode('$text\r\n')];
  }

  /// Solo guarda lo que difiere de la clasificación automática.
  static LabelImport merge(List<int> bytes, Iterable<LibraryCard> unified,
      Map<String, ChannelLabel> current) {
    final rows = _decode(bytes);
    if (rows.isEmpty) throw const FormatException('El archivo está vacío.');
    final header = [
      for (final name in rows.first) CombinedChannels.plain(name.trim())
    ];
    final id = header.indexOf('id');
    final section = header.indexOf('seccion');
    final theme = header.indexOf('categoria');
    final country = header.indexOf('pais');
    if ([id, section, theme, country].contains(-1)) {
      throw const FormatException(
          'Faltan columnas: hacen falta ID, Sección, Categoría y País.');
    }
    final cards = <String, (String, LibraryCard)>{};
    for (final card in unified) {
      final key = keyOf(card, card.section!);
      if (key != null) cards[idOf(key)] = (key, card);
    }
    final known = {
      for (final name in [
        ...LibraryTaxonomy.themeOptions,
        ...current.values.map((label) => label.theme),
      ])
        CombinedChannels.plain(name): name
    };
    final knownCountries = {
      for (final name in [
        ...ChannelCountries.options,
        ...current.values.map((label) => label.country),
      ])
        CombinedChannels.plain(name): name
    };
    final newNames = <String>{};
    String canonical(String value, Map<String, String> names) {
      final clean = value.trim();
      if (clean.isEmpty) return '';
      return names.putIfAbsent(CombinedChannels.plain(clean), () {
        newNames.add(clean);
        return clean;
      });
    }

    final labels = {...current};
    var changed = 0;
    var unknown = 0;
    var invalid = 0;
    for (final row in rows.skip(1)) {
      String cell(int index) => index < row.length ? row[index] : '';
      if (row.every((value) => value.trim().isEmpty)) continue;
      final found = cards[cell(id).trim()];
      if (found == null) {
        unknown++;
        continue;
      }
      final wanted = CombinedChannels.plain(cell(section).trim());
      final chosen = sections.entries
          .where((item) => CombinedChannels.plain(item.value) == wanted)
          .firstOrNull
          ?.key;
      if (chosen == null ||
          cell(theme).trim().length > 60 ||
          cell(country).trim().length > 60) {
        invalid++;
        continue;
      }
      final (key, card) = found;
      final themeName = canonical(cell(theme), known);
      final label = ChannelLabel(
          chosen,
          themeName.isEmpty ? LibraryTaxonomy.other : themeName,
          canonical(cell(country), knownCountries));
      final auto = automatic(card);
      if (label != (current[key] ?? auto)) changed++;
      if (label == auto) {
        labels.remove(key);
      } else {
        labels[key] = label;
      }
    }
    return LabelImport(labels,
        changed: changed,
        unknown: unknown,
        invalid: invalid,
        newNames: newNames);
  }

  static String _escape(String value) {
    // Un nombre como «+24» o «=A1» se interpretaría como fórmula.
    final safe = RegExp(r'^[=+\-@]').hasMatch(value) ? "'$value" : value;
    return RegExp('[;"\r\n]').hasMatch(safe)
        ? '"${safe.replaceAll('"', '""')}"'
        : safe;
  }

  static List<List<String>> _decode(List<int> bytes) {
    String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      // Excel guarda «CSV» a secas con la codificación de Windows.
      text = latin1.decode(bytes);
    }
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    final firstLine = const LineSplitter().convert(text).firstOrNull ?? '';
    var separator = ';';
    for (final option in [',', '\t']) {
      if (option.allMatches(firstLine).length >
          separator.allMatches(firstLine).length) {
        separator = option;
      }
    }
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (quoted) {
        if (char != '"') {
          cell.write(char);
        } else if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (char == '"' && cell.isEmpty) {
        quoted = true;
      } else if (char == separator) {
        row.add(cell.toString());
        cell.clear();
      } else if (char == '\n') {
        row.add(cell.toString());
        cell.clear();
        rows.add(row);
        row = [];
      } else if (char != '\r') {
        cell.write(char);
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) rows.add([...row, cell.toString()]);
    return rows;
  }
}
