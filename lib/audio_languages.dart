import 'dart:convert';

import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AudioLanguageInfo {
  const AudioLanguageInfo(this.codes, {required this.estimated});

  final List<String> codes;
  final bool estimated;

  String get label {
    final names = codes.map(AudioLanguages.name).join(', ');
    return estimated ? 'Idioma estimado: $names' : 'Audio: $names';
  }

  Map<String, Object> toJson() => {'codes': codes, 'estimated': estimated};

  static AudioLanguageInfo? fromJson(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['codes'] is! List) return null;
      final codes = (decoded['codes'] as List)
          .whereType<String>()
          .map(AudioLanguages.normalize)
          .whereType<String>()
          .toSet()
          .toList();
      if (codes.isEmpty) return null;
      return AudioLanguageInfo(codes, estimated: decoded['estimated'] == true);
    } catch (_) {
      return null;
    }
  }
}

class AudioLanguages {
  static const _names = <String, String>{
    'es': 'Español',
    'en': 'Inglés',
    'fr': 'Francés',
    'de': 'Alemán',
    'it': 'Italiano',
    'pt': 'Portugués',
    'ja': 'Japonés',
    'ko': 'Coreano',
    'zh': 'Chino',
    'ru': 'Ruso',
    'ar': 'Árabe',
    'hi': 'Hindi',
    'nl': 'Neerlandés',
    'ca': 'Catalán',
    'eu': 'Euskera',
    'gl': 'Gallego',
  };
  static const _aliases = <String, String>{
    'spa': 'es',
    'eng': 'en',
    'fra': 'fr',
    'fre': 'fr',
    'deu': 'de',
    'ger': 'de',
    'ita': 'it',
    'por': 'pt',
    'jpn': 'ja',
    'kor': 'ko',
    'zho': 'zh',
    'chi': 'zh',
    'rus': 'ru',
    'ara': 'ar',
    'hin': 'hi',
    'nld': 'nl',
    'dut': 'nl',
    'cat': 'ca',
    'eus': 'eu',
    'baq': 'eu',
    'glg': 'gl',
  };

  static String? normalize(String? raw) {
    if (raw == null) return null;
    final code = raw.trim().toLowerCase().replaceAll('_', '-').split('-').first;
    if (code.isEmpty ||
        {'und', 'unknown', 'auto', 'no', 'mul', 'zxx'}.contains(code)) {
      return null;
    }
    if (!RegExp(r'^[a-z]{2,3}$').hasMatch(code)) return null;
    return _aliases[code] ?? code;
  }

  static String name(String code) => _names[code] ?? code.toUpperCase();

  static List<String> fromTracks(Tracks tracks, {Track? selected}) {
    final found = <String>{};
    for (final track in tracks.audio) {
      if (track.id == 'auto' || track.id == 'no') continue;
      final code = normalize(track.language);
      if (code != null) found.add(code);
    }
    final active = normalize(selected?.audio.language);
    if (active != null) found.add(active);
    return found.toList();
  }
}

class AudioLanguageStore {
  static const _prefix = 'audio.languages.v1.';

  Future<Map<String, AudioLanguageInfo>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final result = <String, AudioLanguageInfo>{};
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(_prefix)) continue;
      final value = prefs.getString(key);
      final info = value == null ? null : AudioLanguageInfo.fromJson(value);
      if (info != null) result[key.substring(_prefix.length)] = info;
    }
    return result;
  }

  Future<AudioLanguageInfo?> load(String url) async {
    final prefs = await SharedPreferences.getInstance();
    final body = prefs.getString('$_prefix$url');
    return body == null ? null : AudioLanguageInfo.fromJson(body);
  }

  Future<AudioLanguageInfo> saveTracks(
      String url, List<String> rawCodes) async {
    final codes = rawCodes
        .map(AudioLanguages.normalize)
        .whereType<String>()
        .toSet()
        .toList();
    if (codes.isEmpty) throw ArgumentError('No hay idiomas declarados.');
    final info = AudioLanguageInfo(codes, estimated: false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_prefix$url', jsonEncode(info.toJson()));
    return info;
  }

  Future<AudioLanguageInfo?> saveEstimate(String url, String rawCode) async {
    final code = AudioLanguages.normalize(rawCode);
    if (code == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final previous = await load(url);
    if (previous != null && !previous.estimated) return previous;
    final info = AudioLanguageInfo([code], estimated: true);
    await prefs.setString('$_prefix$url', jsonEncode(info.toJson()));
    return info;
  }
}
