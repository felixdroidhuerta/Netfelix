import 'dart:convert';

/// Lo que se sabe de un recurso tras leer sus primeros bytes.
/// [unknown] no es un fallo: indica que faltan pruebas para decidir.
enum MediaKind { video, audio, notMedia, unknown }

/// Busca pruebas concluyentes en [bytes]. Devuelve null si todavía no las hay
/// y convendría leer más datos.
MediaKind? sniffMedia(List<int> bytes) {
  if (bytes.length < 4) return null;
  final head = _text(bytes, 0, 256)
      .replaceFirst(RegExp(r'^(\u00ef\u00bb\u00bf|\s)+'), '')
      .toLowerCase();
  if (head.startsWith('<!doctype html') || head.startsWith('<html')) {
    return MediaKind.notMedia;
  }
  if (head.startsWith('<?xml') || head.startsWith('<mpd')) {
    return _sniffDash(bytes);
  }
  if (_startsWith(bytes, [0x1a, 0x45, 0xdf, 0xa3])) {
    return _sniffMatroska(bytes);
  }
  if (_text(bytes, 4, 8) == 'ftyp') return _sniffMp4(bytes);
  if (_text(bytes, 0, 3) == 'FLV') {
    if (bytes.length < 5) return null;
    return bytes[4] & 1 != 0 ? MediaKind.video : null;
  }
  if (_text(bytes, 0, 4) == 'RIFF') {
    return switch (_text(bytes, 8, 12)) {
      'AVI ' => MediaKind.video,
      'WAVE' => MediaKind.audio,
      _ => null,
    };
  }
  if (_startsWith(bytes, [0, 0, 1, 0xba]) ||
      _startsWith(bytes, [0x30, 0x26, 0xb2, 0x75])) {
    return MediaKind.video;
  }
  if (_text(bytes, 0, 3) == 'ID3' ||
      _text(bytes, 0, 4) == 'fLaC' ||
      (bytes[0] == 0xff && (bytes[1] & 0xf6) == 0xf0)) {
    return MediaKind.audio;
  }
  return _sniffTransportStream(bytes);
}

/// Decide con todo lo leído, usando el tipo declarado cuando los bytes no
/// bastan.
MediaKind classifyMedia(String contentType, List<int> bytes) {
  final sniffed = sniffMedia(bytes);
  if (sniffed != null) return sniffed;
  final type = contentType.toLowerCase();
  if (bytes.isEmpty) {
    return type.startsWith('video/') ? MediaKind.unknown : MediaKind.notMedia;
  }
  if (type.startsWith('audio/')) return MediaKind.audio;
  // Un MP4 puede llevar su índice al final y un MKV describirlo más tarde:
  // el contenedor reconocido basta si nada indica que sea solo audio.
  if (type.startsWith('video/') ||
      _text(bytes, 4, 8) == 'ftyp' ||
      _startsWith(bytes, [0x1a, 0x45, 0xdf, 0xa3])) {
    return MediaKind.video;
  }
  if (type.startsWith('text/') || type.contains('application/json')) {
    return MediaKind.notMedia;
  }
  return MediaKind.unknown;
}

bool isPlaylist(List<int> bytes) =>
    RegExp(r'^(\u00ef\u00bb\u00bf|\s)*#EXTM3U', caseSensitive: false)
        .hasMatch(_text(bytes, 0, 64));

class HlsVariant {
  const HlsVariant(this.url, {required this.audioOnly});
  final String url;
  final bool audioOnly;
}

class HlsPlaylist {
  const HlsPlaylist({
    required this.variants,
    required this.segments,
    required this.isLive,
    required this.isEncrypted,
    required this.usesByteRanges,
    this.initSegment,
  });

  final List<HlsVariant> variants;
  final List<String> segments;
  final bool isLive;
  final bool isEncrypted;
  final bool usesByteRanges;
  final String? initSegment;

  factory HlsPlaylist.parse(String body) {
    final variants = <HlsVariant>[];
    final segments = <String>[];
    var ended = false;
    var encrypted = false;
    var byteRanges = false;
    var hls = false;
    String? init;
    String? pendingVariant;
    for (final raw in const LineSplitter().convert(body)) {
      final line = raw.trim();
      if (line.startsWith('#EXT-X-')) hls = true;
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        pendingVariant = line;
      } else if (line.startsWith('#EXT-X-ENDLIST') ||
          line.startsWith('#EXT-X-PLAYLIST-TYPE:VOD')) {
        ended = true;
      } else if (line.startsWith('#EXT-X-KEY:')) {
        encrypted = !line.contains('METHOD=NONE');
      } else if (line.startsWith('#EXT-X-BYTERANGE:')) {
        byteRanges = true;
      } else if (line.startsWith('#EXT-X-MAP:')) {
        init = RegExp('URI="([^"]+)"').firstMatch(line)?.group(1);
        if (line.contains('BYTERANGE=')) byteRanges = true;
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        if (pendingVariant != null) {
          variants.add(
              HlsVariant(line, audioOnly: _isAudioVariant(pendingVariant)));
          pendingVariant = null;
        } else {
          segments.add(line);
        }
      }
    }
    return HlsPlaylist(
      variants: variants,
      segments: segments,
      isLive: hls && !ended,
      isEncrypted: encrypted,
      usesByteRanges: byteRanges,
      initSegment: init,
    );
  }

  static bool _isAudioVariant(String line) {
    if (line.contains('RESOLUTION=')) return false;
    final codecs = RegExp('CODECS="([^"]+)"').firstMatch(line)?.group(1);
    if (codecs == null) return false;
    return codecs.split(',').every((codec) =>
        RegExp(r'^(mp4a|ac-3|ec-3|opus|flac|mp3)', caseSensitive: false)
            .hasMatch(codec.trim()));
  }
}

MediaKind? _sniffDash(List<int> bytes) {
  final text = _text(bytes, 0, bytes.length).toLowerCase();
  if (!text.contains('<mpd')) return null;
  if (RegExp('(mimetype|contenttype)="video').hasMatch(text)) {
    return MediaKind.video;
  }
  if (!text.contains('</mpd>')) return null;
  return RegExp('(mimetype|contenttype)="audio').hasMatch(text)
      ? MediaKind.audio
      : MediaKind.unknown;
}

MediaKind? _sniffMatroska(List<int> bytes) {
  final text = _text(bytes, 0, bytes.length);
  if (RegExp('V_(MPEG|VP8|VP9|AV1|MS/|THEORA|PRORES|REAL|UNCOMPRESSED)')
      .hasMatch(text)) {
    return MediaKind.video;
  }
  // El primer Cluster marca el final de la descripción de pistas.
  final cluster = text.indexOf('\u001f\u0043\u00b6\u0075');
  if (cluster < 0) return null;
  return RegExp('A_(AAC|MPEG|OPUS|VORBIS|AC3|EAC3|FLAC|DTS|PCM)')
          .hasMatch(text.substring(0, cluster))
      ? MediaKind.audio
      : null;
}

MediaKind? _sniffMp4(List<int> bytes) {
  final brand = _text(bytes, 8, 12);
  if (brand == 'M4A ' || brand == 'M4B ') return MediaKind.audio;
  var offset = 0;
  while (offset + 8 <= bytes.length) {
    final size = _uint32(bytes, offset);
    final type = _text(bytes, offset + 4, offset + 8);
    if (type == 'moov') {
      final complete = size >= 8 && offset + size <= bytes.length;
      final moov =
          _text(bytes, offset, complete ? offset + size : bytes.length);
      final handlers = RegExp(r'hdlr[\s\S]{8}([\s\S]{4})')
          .allMatches(moov)
          .map((match) => match.group(1))
          .toSet();
      if (handlers.contains('vide')) return MediaKind.video;
      return complete && handlers.contains('soun') ? MediaKind.audio : null;
    }
    if (size < 8) return null;
    offset += size;
  }
  return null;
}

MediaKind? _sniffTransportStream(List<int> bytes) {
  const packet = 188;
  var start = -1;
  for (var i = 0; i < packet && i + 2 * packet < bytes.length; i++) {
    if (bytes[i] == 0x47 &&
        bytes[i + packet] == 0x47 &&
        bytes[i + 2 * packet] == 0x47) {
      start = i;
      break;
    }
  }
  if (start < 0) return null;
  final pmtPids = <int>{};
  for (var p = start; p + packet <= bytes.length; p += packet) {
    if (bytes[p] != 0x47) return null;
    final startsUnit = bytes[p + 1] & 0x40 != 0;
    final pid = ((bytes[p + 1] & 0x1f) << 8) | bytes[p + 2];
    if (!startsUnit || (pid != 0 && !pmtPids.contains(pid))) continue;
    final end = p + packet;
    final adaptation = (bytes[p + 3] >> 4) & 3;
    if (adaptation & 1 == 0) continue;
    var s = p + 4;
    if (adaptation & 2 != 0) s += 1 + bytes[s];
    if (s >= end) continue;
    s += 1 + bytes[s];
    if (s + 12 > end) continue;
    final sectionEnd =
        s + 3 + (((bytes[s + 1] & 0x0f) << 8) | bytes[s + 2]) - 4;
    final limit = sectionEnd < end ? sectionEnd : end;
    if (pid == 0) {
      if (bytes[s] != 0) continue;
      for (var i = s + 8; i + 4 <= limit; i += 4) {
        if (bytes[i] == 0 && bytes[i + 1] == 0) continue;
        pmtPids.add(((bytes[i + 2] & 0x1f) << 8) | bytes[i + 3]);
      }
      continue;
    }
    if (bytes[s] != 2) continue;
    var onlyAudio = true;
    var streams = 0;
    var i = s + 12 + (((bytes[s + 10] & 0x0f) << 8) | bytes[s + 11]);
    while (i + 5 <= limit) {
      final type = bytes[i];
      if (const {0x01, 0x02, 0x10, 0x1b, 0x24, 0x33, 0x42, 0xd1, 0xea}
          .contains(type)) {
        return MediaKind.video;
      }
      if (const {0x03, 0x04, 0x0f, 0x11, 0x81, 0x87}.contains(type)) {
        streams++;
      } else if (type != 0x15) {
        // 0x15 son metadatos ID3, habituales en radios HLS.
        onlyAudio = false;
      }
      i += 5 + (((bytes[i + 3] & 0x0f) << 8) | bytes[i + 4]);
    }
    // Con varios programas, otro podría llevar vídeo.
    if (sectionEnd <= end && onlyAudio && streams > 0 && pmtPids.length == 1) {
      return MediaKind.audio;
    }
  }
  return null;
}

int _uint32(List<int> b, int i) =>
    (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];

bool _startsWith(List<int> bytes, List<int> prefix) {
  if (bytes.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[i] != prefix[i]) return false;
  }
  return true;
}

/// Un carácter por byte; recorta el rango a lo disponible.
String _text(List<int> bytes, int start, int end) => start >= bytes.length
    ? ''
    : String.fromCharCodes(
        bytes, start, end < bytes.length ? end : bytes.length);
