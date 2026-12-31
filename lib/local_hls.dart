import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'video_resolver.dart';

class LocalHls {
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  HttpServer? _server;
  final _paths = <String, Uri>{};
  final _nonce = Random.secure();
  void close() {
    _server?.close(force: true);
    _client.close(force: true);
  }

  Future<String> open(ResolvedVideo media) async {
    final server =
        _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    String local(String value, Uri base) {
      final u = base.resolve(value);
      if (u.scheme != 'https' ||
          u.host != media.uri.host ||
          u.port != 443 ||
          u.userInfo.isNotEmpty) throw FormatException();
      final path =
          '/${base64Url.encode(List.generate(16, (_) => _nonce.nextInt(256)))}/${u.pathSegments.last}';
      _paths[path] = u;
      return 'http://127.0.0.1:${server.port}$path';
    }

    server.listen((req) async {
      final out = req.response;
      try {
        final uri = _paths[req.uri.path];
        if (uri == null || req.method != 'GET') {
          out.statusCode = 404;
          return;
        }
        final get = await _client.getUrl(uri);
        get.followRedirects = false;
        media.headers.forEach((k, v) => get.headers.set(k, v));
        final range = req.headers.value('range');
        final list = uri.path.endsWith('.m3u8');
        if (!list && range != null) get.headers.set('range', range);
        final res = await get.close().timeout(const Duration(seconds: 20));

        out.statusCode = res.statusCode;
        if (res.statusCode != 200 && res.statusCode != 206) {
          await res.drain<void>();
          return;
        }
        if (list) {
          final body = StringBuffer();
          await for (final line
              in res.transform(utf8.decoder).transform(const LineSplitter())) {
            body.writeln(line.startsWith('#')
                ? line.replaceAllMapped(RegExp(r'URI="([^"]+)"'),
                    (m) => 'URI="${local(m[1]!, uri)}"')
                : line.trim().isEmpty
                    ? ''
                    : local(line.trim(), uri));
          }
          out.headers.set('content-type', 'application/vnd.apple.mpegurl');
          out.add(utf8.encode(body.toString()));
        } else {
          for (final h in [
            'content-type',
            'content-range',
            'content-length',
            'accept-ranges'
          ]) {
            final v = res.headers.value(h);
            if (v != null) out.headers.set(h, v);
          }
          await out.addStream(res);
        }
      } catch (_) {
        try {
          out.statusCode = 502;
        } catch (_) {}
      } finally {
        try {
          await out.close();
        } catch (_) {}
      }
    });
    return local(media.uri.toString(), media.uri);
  }
}
