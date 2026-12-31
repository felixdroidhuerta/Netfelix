import 'dart:convert';

import 'models.dart';

class SourceImportResult {
  const SourceImportResult(this.sources, this.added, this.duplicates,
      [this.collections = const {}]);

  final List<PlaylistSource> sources;
  final int added;
  final int duplicates;
  final Map<String, List<MediaEntry>> collections;
}

class SourceTransfer {
  static const fileName = 'netfelix-listas.json';
  static const maxBytes = 20 * 1024 * 1024;

  static String export(List<PlaylistSource> sources,
      {Map<String, List<MediaEntry>> collections = const {}}) {
    final hasCollections = sources.any((source) => _validLocal(source.url));
    final body = const JsonEncoder.withIndent('  ').convert({
      'format': 'netfelix-sources',
      'version': hasCollections ? 2 : 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'sources': sources.map((source) {
        final row = <String, Object>{...source.toJson()};
        if (_validLocal(source.url)) {
          final entries = collections[source.url];
          if (entries == null) {
            throw const FormatException(
                'Faltan los canales de una lista local.');
          }
          row['entries'] = entries.map((entry) => entry.toJson()).toList();
        }
        return row;
      }).toList(),
    });
    if (utf8.encode(body).length > maxBytes) {
      throw const FormatException('La exportación supera el límite de 20 MB.');
    }
    return body;
  }

  static SourceImportResult parseAndMerge(
      String body, List<PlaylistSource> existing) {
    if (utf8.encode(body).length > maxBytes) {
      throw const FormatException('El archivo supera el límite de 20 MB.');
    }
    final dynamic decoded;
    try {
      decoded =
          jsonDecode(body.startsWith('\uFEFF') ? body.substring(1) : body);
    } on FormatException {
      throw const FormatException('El archivo no contiene un JSON válido.');
    }
    if (decoded is! Map ||
        decoded['format'] != 'netfelix-sources' ||
        (decoded['version'] != 1 && decoded['version'] != 2) ||
        decoded['sources'] is! List) {
      throw const FormatException(
          'No es una exportación compatible de Netfelix.');
    }
    final rows = decoded['sources'] as List;
    if (rows.length > 2000) {
      throw const FormatException('El archivo contiene demasiadas listas.');
    }
    final merged = [...existing];
    final collections = <String, List<MediaEntry>>{};
    final known = existing.map((source) => source.url.trim()).toSet();
    var totalEntries = 0;
    var added = 0;
    var duplicates = 0;
    for (final row in rows) {
      if (row is! Map ||
          row['name'] is! String ||
          row['url'] is! String ||
          (row['logo'] != null && row['logo'] is! String)) {
        throw const FormatException(
            'Una lista del archivo tiene datos incorrectos.');
      }
      final name = (row['name'] as String).trim();
      final url = (row['url'] as String).trim();
      final logo = (row['logo'] as String? ?? '').trim();
      if (name.isEmpty ||
          name.length > 200 ||
          !(_validHttp(url) || (decoded['version'] == 2 && _validLocal(url))) ||
          url.length > 4096 ||
          (logo.isNotEmpty && (!_validHttp(logo) || logo.length > 4096))) {
        throw const FormatException(
            'Una lista del archivo tiene nombre o URL inválidos.');
      }
      if (!known.add(url)) {
        duplicates++;
        continue;
      }
      if (_validLocal(url)) {
        final rawEntries = row['entries'];
        if (rawEntries is! List) {
          throw const FormatException('Faltan los canales de una lista local.');
        }
        totalEntries += rawEntries.length;
        if (totalEntries > 100000) {
          throw const FormatException(
              'El archivo contiene demasiados canales.');
        }
        final entries = <MediaEntry>[];
        for (final item in rawEntries) {
          if (item is! Map ||
              item['name'] is! String ||
              item['url'] is! String ||
              (item['group'] != null && item['group'] is! String) ||
              (item['logo'] != null && item['logo'] is! String) ||
              (item['source'] != null && item['source'] is! String)) {
            throw const FormatException('Un canal tiene datos incorrectos.');
          }
          final entry = MediaEntry.fromJson(Map<String, dynamic>.from(item));
          if (entry.name.trim().isEmpty ||
              entry.name.length > 300 ||
              !_validHttp(entry.url) ||
              entry.url.length > 4096 ||
              entry.group.length > 300 ||
              entry.source.length > 200 ||
              (entry.logo.isNotEmpty &&
                  (!_validHttp(entry.logo) || entry.logo.length > 4096))) {
            throw const FormatException(
                'Un canal tiene nombre o URL inválidos.');
          }
          entries.add(entry);
        }
        collections[url] = entries;
      } else if (row['entries'] != null) {
        throw const FormatException(
            'Una lista remota contiene canales locales.');
      }
      merged.add(PlaylistSource(name: name, url: url, logo: logo));
      added++;
    }
    return SourceImportResult(merged, added, duplicates, collections);
  }

  static bool _validLocal(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.scheme == 'netfelix' &&
        (uri.host == 'collection' || uri.host == 'playlist') &&
        uri.pathSegments.length == 1 &&
        uri.pathSegments.first.isNotEmpty;
  }

  static bool _validHttp(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.hasAuthority &&
        (uri.scheme == 'http' || uri.scheme == 'https');
  }
}
