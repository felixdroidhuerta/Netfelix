import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'playlist_cache.dart';
import 'playlist_parser.dart';
import 'unified_library.dart';

class PlaylistSyncResult {
  const PlaylistSyncResult(this.entries, this.sourceLogo);
  final List<MediaEntry> entries;
  final String sourceLogo;
}

class DirectMediaException implements Exception {
  const DirectMediaException();
}

class PlaylistRepository {
  PlaylistRepository(this.client);
  final http.Client client;
  static const _sourcesKey = 'sources.v1';
  static const _invalidKey = 'invalid.v1';
  static const _hiddenKey = 'hidden.v1';

  static bool isLocalSource(String url) =>
      Uri.tryParse(url)?.scheme == 'netfelix';

  static bool isLocalCollection(String url) =>
      Uri.tryParse(url)?.host == 'collection' && isLocalSource(url);

  Future<String> createLocalCollection(List<MediaEntry> entries) async {
    final url =
        'netfelix://collection/${DateTime.now().microsecondsSinceEpoch}';
    await saveLocalEntries(url, entries);
    return url;
  }

  Future<String> createLocalPlaylist(List<MediaEntry> entries) async {
    final url = 'netfelix://playlist/${DateTime.now().microsecondsSinceEpoch}';
    await saveLocalEntries(url, entries);
    return url;
  }

  Future<void> saveLocalEntries(String url, List<MediaEntry> entries) async {
    if (!isLocalSource(url)) {
      throw const FormatException('La colección local tiene una URL inválida.');
    }
    await PlaylistCache.write(
        url, jsonEncode(entries.map((entry) => entry.toJson()).toList()));
  }

  Future<void> hideEntries(String sourceUrl, Iterable<String> urls) async {
    final removed = urls.toSet();
    if (removed.isEmpty) return;
    if (isLocalSource(sourceUrl)) {
      final entries = await loadCached(sourceUrl);
      await saveLocalEntries(sourceUrl,
          entries.where((entry) => !removed.contains(entry.url)).toList());
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final hidden = prefs.getStringList('$_hiddenKey.$sourceUrl')?.toSet() ?? {};
    hidden.addAll(removed);
    // [loadCached] ya omite lo oculto: no hace falta reescribir la lista.
    await prefs.setStringList('$_hiddenKey.$sourceUrl', hidden.toList());
  }

  Future<String> fetchDocument(Uri uri) async {
    if (!uri.hasAuthority || (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw const FormatException('Introduce una URL HTTP o HTTPS válida.');
    }
    final response = await client
        .send(http.Request('GET', uri))
        .timeout(const Duration(seconds: 25));
    if (response.statusCode != 200) {
      throw Exception('El servidor respondió ${response.statusCode}.');
    }
    final type = response.headers['content-type']?.toLowerCase() ?? '';
    if (type.startsWith('video/') || type.startsWith('audio/')) {
      throw const DirectMediaException();
    }
    if (response.contentLength != null &&
        response.contentLength! > 10 * 1024 * 1024) {
      throw Exception('La lista supera el límite de 10 MB.');
    }
    final bytes = <int>[];
    await for (final chunk
        in response.stream.timeout(const Duration(seconds: 25))) {
      bytes.addAll(chunk);
      if (bytes.length > 10 * 1024 * 1024) {
        throw Exception('La lista supera el límite de 10 MB.');
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  Future<List<PlaylistSource>> loadSources() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString(_sourcesKey);
    if (data == null) return const [];
    return (jsonDecode(data) as List)
        .map((e) => PlaylistSource.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveSources(List<PlaylistSource> sources) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _sourcesKey, jsonEncode(sources.map((e) => e.toJson()).toList()));
  }

  /// Copia guardada sin decodificar, o null si aún no se ha descargado.
  /// Huella de las listas y sus copias. Va resumida porque las URL pueden
  /// llevar credenciales.
  Future<String> signature(Iterable<PlaylistSource> sources) async {
    final text = StringBuffer();
    for (final source in sources) {
      text.writeln(jsonEncode(
          [source.name, source.url, await PlaylistCache.stamp(source.url)]));
    }
    return sha256.convert(utf8.encode(text.toString())).toString();
  }

  Future<Map<String, Set<String>>> hiddenOf(
      Iterable<PlaylistSource> sources) async {
    final prefs = await SharedPreferences.getInstance();
    return {
      for (final source in sources)
        if (prefs.getStringList('$_hiddenKey.${source.url}') case final urls?)
          source.url: urls.toSet()
    };
  }

  Future<CachedPlaylist?> loadRaw(PlaylistSource source) async {
    final prefs = await SharedPreferences.getInstance();
    final data = await PlaylistCache.read(source.url);
    if (data == null) return null;
    return CachedPlaylist(source, data,
        prefs.getStringList('$_hiddenKey.${source.url}')?.toSet() ?? const {},
        isLocal: isLocalCollection(source.url));
  }

  Future<List<MediaEntry>> loadCached(String url) async {
    final prefs = await SharedPreferences.getInstance();
    final data = await PlaylistCache.read(url);
    if (data == null) return const [];
    final hidden = prefs.getStringList('$_hiddenKey.$url')?.toSet() ?? {};
    return (jsonDecode(data) as List)
        .map((e) => MediaEntry.fromJson(e as Map<String, dynamic>))
        .where((entry) => !hidden.contains(entry.url))
        .toList();
  }

  Future<PlaylistSyncResult> sync(String url,
      {bool includeInvalid = false, bool saveCache = true}) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw const FormatException('Introduce una URL HTTP o HTTPS válida.');
    }
    final body = await fetchDocument(uri);
    final prefs = await SharedPreferences.getInstance();
    final hidden = prefs.getStringList('$_hiddenKey.$url')?.toSet() ?? {};
    final skipped = includeInvalid
        ? hidden
        : {...hidden, ...?prefs.getStringList('$_invalidKey.$url')};
    final (:entries, :sourceLogo, :json, :isEmpty) =
        await _parseInBackground(body, uri, skipped, encode: saveCache);
    if (isEmpty) {
      throw const FormatException('No se encontraron entradas compatibles.');
    }
    if (json != null) await PlaylistCache.write(url, json);
    return PlaylistSyncResult(entries, sourceLogo);
  }

  static Future<
      ({
        List<MediaEntry> entries,
        String sourceLogo,
        String? json,
        bool isEmpty
      })> _parseInBackground(String body, Uri uri, Set<String> skipped,
          {required bool encode}) =>
      Isolate.run(() {
        final all = PlaylistParser.parse(body, uri);
        final kept =
            all.where((entry) => !skipped.contains(entry.url)).toList();
        return (
          entries: kept,
          isEmpty: all.isEmpty,
          sourceLogo: PlaylistParser.sourceLogo(body, uri),
          // Sin contenido no se pisa la copia anterior.
          json: encode && all.isNotEmpty
              ? jsonEncode(kept.map((entry) => entry.toJson()).toList())
              : null,
        );
      });

  Future<void> saveValidated(
      String url, List<MediaEntry> entries, Set<String> invalidUrls) async {
    final prefs = await SharedPreferences.getInstance();
    final hidden = prefs.getStringList('$_hiddenKey.$url')?.toSet() ?? {};
    await prefs.setStringList('$_invalidKey.$url', invalidUrls.toList());
    await PlaylistCache.write(
        url,
        jsonEncode(entries
            .where((entry) => !hidden.contains(entry.url))
            .map((e) => e.toJson())
            .toList()));
  }

  Future<void> removeCache(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await PlaylistCache.remove(url);
    await prefs.remove('$_invalidKey.$url');
    await prefs.remove('$_hiddenKey.$url');
  }
}
