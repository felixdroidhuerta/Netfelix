import 'library_cards.dart';
import 'library_taxonomy.dart';
import 'models.dart';

class CombinedChannel {
  CombinedChannel(this.sourceName);

  final String sourceName;
  final List<MediaEntry> _options = [];
  final Set<String> _urls = {};
  final Set<String> _sourceUrls = {};
  String _logo = '';

  /// Todos los enlaces del canal; los del origen preferido van primero.
  List<MediaEntry> get options => List.unmodifiable(_options);
  int get sourceCount => _sourceUrls.length;

  MediaEntry get entry {
    final first = _options.first;
    return MediaEntry(
      name: first.name,
      url: first.url,
      group: first.group,
      logo: _logo,
      source: first.source,
    );
  }

  void add(MediaEntry candidate, PlaylistSource source) {
    _sourceUrls.add(source.url);
    if (!_urls.add(candidate.url)) return;
    // La ficha usa una sola imagen: repetirla en cada enlace solo ocupa.
    final logo = _logo.isEmpty ? candidate.logo : '';
    if (logo.isNotEmpty) _logo = logo;
    _options.add(MediaEntry(
      name: candidate.name,
      url: candidate.url,
      group: candidate.group,
      logo: logo,
      source: source.name,
    ));
  }
}

class CombinedChannels {
  static final _qualityTag = RegExp(
      r'[\(\[]\s*(?:(?:uhd|fhd|hd|sd|4k|8k|repuesto|backup|opcion|opción|\d{1,2}(?!\d))\s*)+[\)\]]');
  static final _qualitySuffix =
      RegExp(r'(?:\s+(?:uhd|fhd|hd|sd|4k|8k|hevc|h\.?26[45]|1080p|720p))+$');
  static final _spaces = RegExp(r'[\s\u200b]+');
  static final _accented = RegExp('[áàéèíóúüñ]');
  static final _digits = RegExp(r'^\d+$');
  static final _genericName = RegExp(
      r'^(?:capitulo|cap|episodio|episode|ep|temporada|season|opcion|option|op|parte|part|trailer)?[\s.]*\d*[\s.]*$');

  static final _keys = <String, String>{};

  /// Las listas repiten miles de nombres, así que se recuerda cada resultado.
  static String key(String name) {
    if (_keys.length > 100000) _keys.clear();
    return _keys[name] ??= _buildKey(name);
  }

  /// Texto en minúsculas y sin tildes, para comparar y buscar.
  static String plain(String text) {
    var value = text.toLowerCase();
    if (!_accented.hasMatch(value)) return value;
    const accents = {
      'á': 'a',
      'à': 'a',
      'é': 'e',
      'è': 'e',
      'í': 'i',
      'ó': 'o',
      'ú': 'u',
      'ü': 'u',
      'ñ': 'n',
    };
    for (final item in accents.entries) {
      value = value.replaceAll(item.key, item.value);
    }
    return value;
  }

  static String _buildKey(String name) {
    var value = plain(name.trim());
    value = value.replaceAll(_qualityTag, ' ');
    value = value.replaceAll(_spaces, ' ').trim();
    return value.replaceFirst(_qualitySuffix, '');
  }

  /// «Capítulo 1» u «Opción 2» se repiten en títulos distintos: ese nombre no
  /// basta para saber que son lo mismo.
  static bool isGenericName(String key) =>
      key.isEmpty || _genericName.hasMatch(key) && !_digits.hasMatch(key);

  static bool isChannel(MediaEntry entry, PlaylistSource source) {
    if (entry.name.trim().isEmpty || entry.url.trim().isEmpty) return false;
    final card = LibraryCard(
      title: entry.name,
      subtitle: entry.group,
      options: [entry],
      grouped: false,
    );
    return LibraryTaxonomy.section(card, source.name) == LibrarySection.tv;
  }

  static void addSource(
    Map<String, CombinedChannel> channels,
    PlaylistSource source,
    Iterable<MediaEntry> entries,
  ) {
    for (final entry in entries) {
      final identity = key(entry.name);
      if (isGenericName(identity) || !isChannel(entry, source)) continue;
      channels
          .putIfAbsent(identity, () => CombinedChannel(source.name))
          .add(entry, source);
    }
  }
}
