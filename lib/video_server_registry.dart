import 'package:shared_preferences/shared_preferences.dart';

class VideoServerRegistry {
  static const _key = 'video.vidara_hosts.v1';
  static const builtIn = 'vidara.so';

  static String? hostFrom(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final uri =
        Uri.tryParse(trimmed.contains('://') ? trimmed : 'https://$trimmed');
    if (uri == null ||
        !uri.hasAuthority ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final host = uri.host.toLowerCase();
    if (!RegExp(r'^[a-z0-9][a-z0-9.-]*[a-z0-9]$').hasMatch(host) ||
        host.contains('..')) {
      return null;
    }
    return host;
  }

  static Future<Set<String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_key)?.toSet() ?? <String>{};
  }

  static Future<void> add(String host) async {
    final normalized = hostFrom(host);
    if (normalized == null) {
      throw const FormatException('Introduce un dominio o URL válida.');
    }
    final prefs = await SharedPreferences.getInstance();
    final hosts = await load();
    hosts.add(normalized);
    await prefs.setStringList(_key, hosts.toList()..sort());
  }

  static Future<void> remove(String host) async {
    final prefs = await SharedPreferences.getInstance();
    final hosts = await load();
    hosts.remove(host);
    await prefs.setStringList(_key, hosts.toList()..sort());
  }
}
