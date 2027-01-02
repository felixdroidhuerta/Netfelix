import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Guarda la copia descargada de cada lista.
///
/// Con [directory] cada lista remota va en su propio archivo: las preferencias
/// se reescriben enteras en cada cambio y no deben llevar megas de canales.
/// Las listas importadas y colecciones locales también usan archivos.
class PlaylistCache {
  static const _key = 'entries.v1';

  /// La fija la aplicación al arrancar; sin ella todo va a las preferencias.
  static Directory? directory;

  static File? _file(String url) {
    final folder = directory;
    if (folder == null ||
        !(url.startsWith('http') || url.startsWith('netfelix://'))) {
      return null;
    }
    // FNV-1a: el nombre no revela la URL, que puede llevar credenciales.
    var hash = 0xcbf29ce484222325;
    final bytes = utf8.encode(url);
    for (final byte in bytes) {
      hash = (hash ^ byte) * 0x100000001b3;
    }
    final name = hash.toUnsigned(64).toRadixString(16).padLeft(16, '0');
    return File(
        '${folder.path}${Platform.pathSeparator}$name-${bytes.length}.json');
  }

  /// Archivo con la unión de todas las listas; null sin carpeta de datos.
  static File? get unified {
    final folder = directory;
    return folder == null
        ? null
        : File('${folder.path}${Platform.pathSeparator}todas.jsonl');
  }

  /// Cambia cuando cambia la copia guardada, sin tener que leerla.
  static Future<String> stamp(String url) async {
    final stat = await _file(url)?.stat();
    return stat == null || stat.type == FileSystemEntityType.notFound
        ? '-'
        : '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
  }

  static Future<String?> read(String url) async {
    final file = _file(url);
    if (file != null && await file.exists()) return file.readAsString();
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('$_key.$url');
    // Traslada las copias de versiones anteriores; solo se borran de las
    // preferencias cuando el archivo ya está escrito.
    if (saved != null && file != null) await write(url, saved);
    return saved;
  }

  static Future<void> write(String url, String data) async {
    final prefs = await SharedPreferences.getInstance();
    final file = _file(url);
    if (file == null) {
      await prefs.setString('$_key.$url', data);
      return;
    }
    await file.parent.create(recursive: true);
    final partial = File('${file.path}.tmp');
    await partial.writeAsString(data, flush: true);
    await partial.rename(file.path);
    if (prefs.containsKey('$_key.$url')) await prefs.remove('$_key.$url');
  }

  static Future<void> remove(String url) async {
    final file = _file(url);
    if (file != null && await file.exists()) await file.delete();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_key.$url');
  }
}
