import 'dart:convert';

import 'models.dart';

class PlaylistParser {
  static List<CatalogItem> parseCatalog(String body, Uri base) {
    final decoded = _decodeW3u(body);
    CatalogItem? convert(dynamic value) {
      if (value is! Map) return null;
      final name = (value['name'] ?? value['title'] ?? '').toString().trim();
      final rawChildren =
          value['groups'] ?? value['stations'] ?? value['items'];
      final children = rawChildren is List
          ? rawChildren.map(convert).whereType<CatalogItem>().toList()
          : <CatalogItem>[];
      final rawUrl = value['url']?.toString().trim() ?? '';
      final uri = _resolve(base, rawUrl);
      if (rawUrl.isNotEmpty && uri == null && children.isEmpty) return null;
      final url = uri != null && _isPlayable(uri) ? uri.toString() : '';
      if (name.isEmpty && children.isEmpty && url.isEmpty) return null;
      return CatalogItem(
        name: name.isEmpty
            ? (uri?.pathSegments.lastOrNull ?? 'Sin título')
            : name,
        url: url,
        image: _imageUrl(
            value['image'] ?? value['logo'] ?? value['tvg-logo'], base),
        children: children,
      );
    }

    if (decoded is List) {
      return decoded.map(convert).whereType<CatalogItem>().toList();
    }
    if (decoded is Map) {
      final root = convert(decoded);
      return root?.children.isNotEmpty == true
          ? root!.children
          : [if (root != null) root];
    }
    throw const FormatException('El catálogo no contiene un objeto JSON.');
  }

  static String sourceLogo(String body, Uri base) {
    final trimmed = body.trimLeft();
    if (trimmed.startsWith('{')) {
      final decoded = _decodeW3u(body);
      if (decoded is Map) {
        return _imageUrl(
            decoded['image'] ??
                decoded['logo'] ??
                decoded['icon'] ??
                decoded['cover'],
            base);
      }
    }
    final firstLine = const LineSplitter().convert(body).firstOrNull ?? '';
    if (!firstLine.startsWith('#EXTM3U')) return '';
    return _imageUrl(
        _attribute(firstLine, 'logo') ??
            _attribute(firstLine, 'tvg-logo') ??
            _attribute(firstLine, 'image') ??
            _attribute(firstLine, 'cover') ??
            _attribute(firstLine, 'icon'),
        base);
  }

  static List<MediaEntry> parse(String body, Uri base) {
    final trimmed = body.trimLeft();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      return parseW3u(body, base);
    }
    return parseM3u(body, base);
  }

  static List<MediaEntry> parseM3u(String body, Uri base) {
    final result = <MediaEntry>[];
    String? name;
    var group = '';
    var logo = '';
    for (final rawLine in const LineSplitter().convert(body)) {
      final line = rawLine.trim();
      if (line.startsWith('#EXTINF:')) {
        final comma = _nameSeparator(line);
        name = comma >= 0 ? line.substring(comma + 1).trim() : 'Sin título';
        group = _attribute(line, 'group-title') ?? '';
        logo = _attribute(line, 'tvg-logo') ?? '';
      } else if (line.startsWith('#EXTGRP:')) {
        group = line.substring(8).trim();
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        final uri = _resolve(base, line);
        if (uri != null && _isPlayable(uri)) {
          result.add(MediaEntry(
              name: name?.isNotEmpty == true
                  ? name!
                  : (uri.pathSegments.lastOrNull ?? 'Sin título'),
              url: uri.toString(),
              group: group,
              logo: _imageUrl(logo, base)));
        }
        name = null;
        group = '';
        logo = '';
      }
    }
    return result;
  }

  static List<MediaEntry> parseW3u(String body, Uri base) {
    final decoded = _decodeW3u(body);
    final result = <MediaEntry>[];
    void visit(dynamic node, String inheritedGroup) {
      if (node is List) {
        for (final child in node) {
          visit(child, inheritedGroup);
        }
      } else if (node is Map) {
        final name = (node['name'] ?? node['title'] ?? '').toString();
        final url = node['url']?.toString().trim() ?? '';
        final children = node['groups'] ?? node['stations'] ?? node['items'];
        if (children != null) {
          visit(children, name.isEmpty ? inheritedGroup : name);
        }
        if (url.isNotEmpty && children == null) {
          final uri = _resolve(base, url);
          if (uri != null && _isPlayable(uri)) {
            result.add(MediaEntry(
                name: name.isEmpty
                    ? (uri.pathSegments.lastOrNull ?? 'Sin título')
                    : name,
                url: uri.toString(),
                group: inheritedGroup,
                logo: _imageUrl(
                    node['image'] ?? node['logo'] ?? node['tvg-logo'], base)));
          }
        }
      }
    }

    visit(decoded, '');
    return result;
  }

  /// La coma que precede al nombre, sin contar las que van dentro de un
  /// atributo entre comillas.
  static int _nameSeparator(String line) {
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      if (line[i] == '"') quoted = !quoted;
      if (line[i] == ',' && !quoted) return i;
    }
    return line.indexOf(',');
  }

  static String? _attribute(String text, String key) {
    final match = RegExp('${RegExp.escape(key)}="([^"]*)"').firstMatch(text);
    return match?.group(1);
  }

  static String _imageUrl(Object? value, Uri base) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return '';
    final uri = _resolve(base, raw);
    return uri != null && _isPlayable(uri) ? uri.toString() : '';
  }

  /// Devuelve null si la URL está vacía o mal escrita, para que una sola
  /// entrada rota no impida cargar el resto de la lista.
  static Uri? _resolve(Uri base, String raw) {
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    return uri == null ? null : base.resolveUri(uri);
  }

  static dynamic _decodeW3u(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      final withoutTrailingCommas = _removeTrailingCommas(body);
      try {
        return jsonDecode(withoutTrailingCommas);
      } on FormatException catch (error) {
        final offset = error.offset;
        if (offset != null &&
            offset < withoutTrailingCommas.length &&
            RegExp(r'^[\s\]\}]+$')
                .hasMatch(withoutTrailingCommas.substring(offset))) {
          return jsonDecode(withoutTrailingCommas.substring(0, offset));
        }
        rethrow;
      }
    }
  }

  static String _removeTrailingCommas(String body) {
    final output = StringBuffer();
    var quoted = false;
    var escaped = false;
    for (var i = 0; i < body.length; i++) {
      final character = body[i];
      if (quoted) {
        output.write(character);
        if (escaped) {
          escaped = false;
        } else if (character == '\\') {
          escaped = true;
        } else if (character == '"') {
          quoted = false;
        }
      } else if (character == '"') {
        quoted = true;
        output.write(character);
      } else if (character == ',') {
        var next = i + 1;
        while (next < body.length && body[next].trim().isEmpty) {
          next++;
        }
        if (next >= body.length || (body[next] != ']' && body[next] != '}')) {
          output.write(character);
        }
      } else {
        output.write(character);
      }
    }
    return output.toString();
  }

  static bool _isPlayable(Uri uri) =>
      uri.scheme == 'https' || uri.scheme == 'http';
}
