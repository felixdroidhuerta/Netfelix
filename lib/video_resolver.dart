import 'dart:async';
import 'dart:convert';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

class ResolvedVideo {
  const ResolvedVideo(this.uri, {this.headers = const {}});

  final Uri uri;
  final Map<String, String> headers;
}

abstract class VideoResolver {
  Future<ResolvedVideo?> resolve(Uri page);
}

const _timeout = Duration(seconds: 10);
const browserUserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
    'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

bool _isHttp(Uri uri) =>
    uri.hasAuthority && (uri.scheme == 'http' || uri.scheme == 'https');

Future<dynamic> _getJson(http.Client client, Uri uri) async {
  final response = await client.get(uri).timeout(_timeout);
  if (response.statusCode != 200 ||
      response.bodyBytes.length > 2 * 1024 * 1024) {
    return null;
  }
  try {
    return jsonDecode(utf8.decode(response.bodyBytes));
  } on FormatException {
    return null;
  }
}

class InternetArchiveResolver implements VideoResolver {
  InternetArchiveResolver(this.client);
  final http.Client client;

  @override
  Future<ResolvedVideo?> resolve(Uri page) async {
    final parts = page.pathSegments;
    if (page.host != 'archive.org' ||
        parts.length < 2 ||
        parts.first != 'details') {
      return null;
    }
    final data = await _getJson(
        client, Uri.https('archive.org', '/metadata/${parts[1]}'));
    final files = data is Map ? data['files'] : null;
    if (files is! List) return null;
    for (final file in files.whereType<Map>()) {
      final name = file['name']?.toString() ?? '';
      if (name.toLowerCase().endsWith('.mp4')) {
        return ResolvedVideo(Uri(
          scheme: 'https',
          host: 'archive.org',
          pathSegments: ['download', parts[1], ...name.split('/')],
        ));
      }
    }
    return null;
  }
}

class PeerTubeResolver implements VideoResolver {
  PeerTubeResolver(this.client);
  final http.Client client;

  @override
  Future<ResolvedVideo?> resolve(Uri page) async {
    final parts = page.pathSegments;
    final isVideo = (parts.length == 2 && parts.first == 'w') ||
        (parts.length == 3 && parts[0] == 'videos' && parts[1] == 'watch');
    if (!isVideo) return null;
    final data =
        await _getJson(client, page.resolve('/api/v1/videos/${parts.last}'));
    if (data is! Map) return null;
    final playlists = data['streamingPlaylists'];
    if (playlists is List) {
      for (final playlist in playlists.whereType<Map>()) {
        final uri = Uri.tryParse(playlist['playlistUrl']?.toString() ?? '');
        if (uri != null && _isHttp(uri)) return ResolvedVideo(uri);
      }
    }
    final files = data['files'];
    if (files is List) {
      for (final file in files.whereType<Map>()) {
        final uri = Uri.tryParse(file['fileUrl']?.toString() ?? '');
        if (uri != null && _isHttp(uri)) return ResolvedVideo(uri);
      }
    }
    return null;
  }
}

class VidaraResolver implements VideoResolver {
  VidaraResolver(this.client, {this.extraHosts = const {}});
  final http.Client client;
  final Set<String> extraHosts;

  @override
  Future<ResolvedVideo?> resolve(Uri page) async {
    final parts = page.pathSegments;
    if ((page.host != 'vidara.so' && !extraHosts.contains(page.host)) ||
        parts.length != 2 ||
        parts.first != 'e' ||
        !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(parts.last)) {
      return null;
    }
    final query = Map<String, String>.from(page.queryParameters)
      ..remove('filecode');
    final api = page.replace(
        path: '/api/stream', queryParameters: query.isEmpty ? null : query);
    final response = await client
        .post(
          api,
          headers: {
            'Content-Type': 'application/json',
            'Referer': page.toString(),
          },
          body: jsonEncode({
            'filecode': parts.last,
            'device': 'web',
            'codecs': <String, Object>{},
          }),
        )
        .timeout(_timeout);
    if (response.statusCode != 200 ||
        response.bodyBytes.length > 2 * 1024 * 1024) {
      return null;
    }
    final dynamic data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
    if (data is! Map) return null;
    final stream = Uri.tryParse(data['streaming_url']?.toString() ?? '');
    if (stream == null || !_isHttp(stream)) return null;
    return ResolvedVideo(stream, headers: {
      'Referer': '${page.origin}/',
      'User-Agent': 'Mozilla/5.0',
    });
  }
}

class JellyfinResolver implements VideoResolver {
  JellyfinResolver(this.server, this.apiKey);
  final Uri server;
  final String apiKey;

  @override
  Future<ResolvedVideo?> resolve(Uri page) async {
    if (!_isHttp(server) || page.origin != server.origin) return null;
    final id = RegExp(r'[?&]id=([0-9a-fA-F-]+)').firstMatch(page.fragment);
    if (id == null) return null;
    return ResolvedVideo(
      server.resolve('/Videos/${id.group(1)}/stream?static=true'),
      headers: {'Authorization': 'MediaBrowser Token="$apiKey"'},
    );
  }
}

class OpenPageResolver implements VideoResolver {
  OpenPageResolver(this.client);
  final http.Client client;

  @override
  Future<ResolvedVideo?> resolve(Uri page) async {
    if (!_isHttp(page)) return null;
    final response = await client
        .send(
            http.Request('GET', page)..headers['User-Agent'] = browserUserAgent)
        .timeout(_timeout);
    final type = response.headers['content-type']?.toLowerCase() ?? '';
    if (response.statusCode != 200 || !type.contains('text/html')) {
      await response.stream.listen((_) {}).cancel();
      return null;
    }
    final bytes = <int>[];
    try {
      await for (final chunk in response.stream.timeout(_timeout)) {
        bytes.addAll(chunk);
        if (bytes.length >= 2 * 1024 * 1024) break;
      }
    } on TimeoutException {
      // Partial HTML can still declare a usable video.
    }
    return find(utf8.decode(bytes, allowMalformed: true), page);
  }

  static ResolvedVideo? find(String body, Uri page) {
    final document = html.parse(body);
    final candidates = <String?>[
      for (final node in document.querySelectorAll('video[src], video source'))
        node.attributes['src'],
      for (final node in document.querySelectorAll(
          'meta[property="og:video"], meta[property="og:video:url"], '
          'meta[property="og:video:secure_url"]'))
        node.attributes['content'],
      for (final node
          in document.querySelectorAll('script[type="application/ld+json"]'))
        ..._contentUrls(node.text),
      for (final script in document.querySelectorAll('script'))
        if (script.text.contains('jwplayer(') &&
            script.text.contains('.setup('))
          for (final match in RegExp(
                  r'''["']?sources["']?\s*:\s*\[\s*\{\s*["']?file["']?\s*:\s*["']([^"']+)["']''',
                  caseSensitive: false)
              .allMatches(script.text))
            match.group(1),
    ];
    for (final value in candidates) {
      final relative = Uri.tryParse(value?.trim() ?? '');
      if (relative == null || relative.toString().isEmpty) continue;
      final uri = page.resolveUri(relative);
      if (_isHttp(uri) &&
          RegExp(r'\.(mp4|m4v|webm|mkv|m3u8|mpd)$', caseSensitive: false)
              .hasMatch(uri.path)) {
        return ResolvedVideo(uri, headers: {
          'User-Agent': browserUserAgent,
          'Referer': '${page.origin}/',
        });
      }
    }
    return null;
  }

  static Iterable<String> _contentUrls(String source) sync* {
    dynamic data;
    try {
      data = jsonDecode(source);
    } on FormatException {
      return;
    }
    final pending = <dynamic>[data];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (node is List) pending.addAll(node);
      if (node is Map) {
        if (node['contentUrl'] is String) yield node['contentUrl'] as String;
        pending.addAll(node.values);
      }
    }
  }
}

class VideoResolvers {
  VideoResolvers(this.resolvers);

  factory VideoResolvers.open(http.Client client,
          {Set<String> extraVidaraHosts = const {}}) =>
      VideoResolvers([
        InternetArchiveResolver(client),
        PeerTubeResolver(client),
        VidaraResolver(client, extraHosts: extraVidaraHosts),
        OpenPageResolver(client),
      ]);

  final List<VideoResolver> resolvers;

  Future<ResolvedVideo?> resolve(Uri page) async {
    if (!_isHttp(page)) return null;
    for (final resolver in resolvers) {
      try {
        final video = await resolver.resolve(page);
        if (video != null) return video;
      } catch (_) {
        // A failed source does not prevent the next resolver from trying.
      }
    }
    return null;
  }
}
