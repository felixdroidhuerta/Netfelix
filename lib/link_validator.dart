import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'media_probe.dart';
import 'models.dart';
import 'video_resolver.dart';

enum MediaLinkVerdict { playable, invalid, uncertain }

class ValidationProgress {
  const ValidationProgress({
    required this.checked,
    required this.total,
    required this.playable,
    required this.invalid,
    required this.uncertain,
  });

  final int checked;
  final int total;
  final int playable;
  final int invalid;
  final int uncertain;
}

class ValidationResult {
  const ValidationResult({
    required this.kept,
    required this.invalidUrls,
    required this.progress,
    required this.cancelled,
  });

  final List<MediaEntry> kept;
  final Set<String> invalidUrls;
  final ValidationProgress progress;
  final bool cancelled;
}

class LinkValidator {
  LinkValidator(this.client,
      {this.workers = 4, this.extraVidaraHosts = const {}});

  final http.Client client;
  final int workers;
  final Set<String> extraVidaraHosts;

  static const _timeout = Duration(seconds: 8);
  static const _maxProbeBytes = 512 * 1024;
  static const _maxDepth = 3;

  Future<MediaLinkVerdict> check(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !_isHttp(uri)) return MediaLinkVerdict.invalid;
    var kind = await _probe(uri, 0);
    if (kind == MediaKind.notMedia) {
      final video =
          await VideoResolvers.open(client, extraVidaraHosts: extraVidaraHosts)
              .resolve(uri);
      if (video != null) {
        kind = await _probe(video.uri, 0, headers: {
          for (final header in video.headers.entries)
            if (const ['referer', 'user-agent']
                .contains(header.key.toLowerCase()))
              header.key: header.value,
        });
      }
    }
    return switch (kind) {
      MediaKind.video => MediaLinkVerdict.playable,
      MediaKind.audio || MediaKind.notMedia => MediaLinkVerdict.invalid,
      MediaKind.unknown => MediaLinkVerdict.uncertain,
    };
  }

  static bool _isHttp(Uri uri) =>
      uri.hasAuthority && (uri.scheme == 'http' || uri.scheme == 'https');

  /// Abre [uri] y, si es una lista HLS, la sigue hasta un fragmento real.
  /// Los errores de red o de permisos devuelven [MediaKind.unknown].
  Future<MediaKind> _probe(Uri uri, int depth,
      {bool encrypted = false, Map<String, String> headers = const {}}) async {
    try {
      final request = http.Request('GET', uri);
      request.headers['User-Agent'] = 'Netfelix/0.1';
      request.headers.addAll(headers);
      final response = await client.send(request).timeout(_timeout);
      final status = response.statusCode;
      if (status != 200 && status != 206) {
        await _stopResponse(response);
        return status == 404 || status == 410
            ? MediaKind.notMedia
            : MediaKind.unknown;
      }
      final type = response.headers['content-type'] ?? '';
      final bytes = await _readUntilKnown(response.stream);
      if (isPlaylist(bytes)) {
        // Las rutas relativas parten de la dirección final tras redirecciones.
        final base = response is http.BaseResponseWithUrl
            ? (response as http.BaseResponseWithUrl).url
            : uri;
        return await _probePlaylist(
            HlsPlaylist.parse(utf8.decode(bytes, allowMalformed: true)),
            base,
            depth,
            headers: headers);
      }
      final kind = classifyMedia(type, bytes);
      if (encrypted && kind != MediaKind.notMedia) return MediaKind.unknown;
      return kind;
    } catch (_) {
      return MediaKind.unknown;
    }
  }

  Future<MediaKind> _probePlaylist(HlsPlaylist playlist, Uri base, int depth,
      {Map<String, String> headers = const {}}) async {
    if (depth >= _maxDepth) return MediaKind.unknown;
    if (playlist.variants.isNotEmpty) {
      final candidates =
          playlist.variants.where((item) => !item.audioOnly).toList();
      if (candidates.isEmpty) return MediaKind.audio;
      final kinds = <MediaKind>[];
      for (final variant in candidates.take(2)) {
        final kind =
            await _probeRelative(base, variant.url, depth, headers: headers);
        if (kind == MediaKind.video) return kind;
        kinds.add(kind);
      }
      // Hay canales que solo emiten a ratos: su lista principal responde
      // aunque las variantes den 404, así que eso no basta para descartarlos.
      final allAudio = kinds.length == candidates.length &&
          kinds.every((kind) => kind == MediaKind.audio);
      return allAudio ? MediaKind.audio : MediaKind.unknown;
    }
    if (playlist.segments.isEmpty) return MediaKind.unknown;
    // En directo los fragmentos antiguos caducan: se prueba el más reciente.
    final target = playlist.usesByteRanges || playlist.isEncrypted
        ? playlist.segments.last
        : playlist.initSegment ??
            (playlist.isLive
                ? playlist.segments.last
                : playlist.segments.first);
    final kind = await _probeRelative(base, target, depth,
        encrypted: playlist.isEncrypted, headers: headers);
    // Un directo puede estar cortado solo un momento.
    return playlist.isLive && kind == MediaKind.notMedia
        ? MediaKind.unknown
        : kind;
  }

  Future<MediaKind> _probeRelative(Uri base, String url, int depth,
      {bool encrypted = false, Map<String, String> headers = const {}}) async {
    final relative = Uri.tryParse(url);
    if (relative == null) return MediaKind.unknown;
    final uri = base.resolveUri(relative);
    if (!_isHttp(uri)) return MediaKind.unknown;
    return _probe(uri, depth + 1, encrypted: encrypted, headers: headers);
  }

  Future<void> _stopResponse(http.StreamedResponse response) async {
    final subscription = response.stream.listen((_) {});
    await subscription.cancel();
  }

  /// Lee solo lo necesario para reconocer el contenido. Las listas se leen
  /// completas. Si el servidor se queda parado, decide con lo ya recibido.
  Future<List<int>> _readUntilKnown(Stream<List<int>> stream) async {
    final bytes = <int>[];
    final done = Completer<void>();
    var nextSniff = 1;
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    final subscription = stream.listen(
      (chunk) {
        if (done.isCompleted) return;
        bytes.addAll(chunk);
        if (bytes.length >= _maxProbeBytes) return finish();
        if (bytes.length < nextSniff || isPlaylist(bytes)) return;
        nextSniff = bytes.length * 2;
        if (sniffMedia(bytes) != null) finish();
      },
      onError: (Object error, StackTrace stack) {
        if (!done.isCompleted) done.completeError(error, stack);
      },
      onDone: finish,
    );
    try {
      await done.future.timeout(_timeout);
    } on TimeoutException {
      if (bytes.isEmpty) rethrow;
    } finally {
      await subscription.cancel();
    }
    return bytes;
  }

  Future<ValidationResult> validateAll(
    List<MediaEntry> entries, {
    void Function(ValidationProgress)? onProgress,
    bool Function()? shouldCancel,
  }) async {
    final verdicts = List<MediaLinkVerdict?>.filled(entries.length, null);
    final requests = <String, Future<MediaLinkVerdict>>{};
    var next = 0;
    var checked = 0;
    var playable = 0;
    var invalid = 0;
    var uncertain = 0;

    Future<void> worker() async {
      while (next < entries.length && !(shouldCancel?.call() ?? false)) {
        final index = next++;
        final verdict = await requests.putIfAbsent(
            entries[index].url, () => check(entries[index].url));
        verdicts[index] = verdict;
        checked++;
        switch (verdict) {
          case MediaLinkVerdict.playable:
            playable++;
          case MediaLinkVerdict.invalid:
            invalid++;
          case MediaLinkVerdict.uncertain:
            uncertain++;
        }
        if (checked % 50 == 0 || checked == entries.length) {
          onProgress?.call(ValidationProgress(
            checked: checked,
            total: entries.length,
            playable: playable,
            invalid: invalid,
            uncertain: uncertain,
          ));
        }
      }
    }

    await Future.wait(List.generate(workers, (_) => worker()));
    final progress = ValidationProgress(
      checked: checked,
      total: entries.length,
      playable: playable,
      invalid: invalid,
      uncertain: uncertain,
    );
    final cancelled = checked < entries.length;
    if (cancelled) {
      return ValidationResult(
          kept: entries,
          invalidUrls: const <String>{},
          progress: progress,
          cancelled: true);
    }
    final invalidUrls = <String>{};
    final kept = <MediaEntry>[];
    for (var i = 0; i < entries.length; i++) {
      if (verdicts[i] == MediaLinkVerdict.invalid) {
        invalidUrls.add(entries[i].url);
      } else {
        kept.add(entries[i]);
      }
    }
    return ValidationResult(
        kept: kept,
        invalidUrls: invalidUrls,
        progress: progress,
        cancelled: false);
  }
}
