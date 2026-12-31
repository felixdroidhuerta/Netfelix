import 'dart:io';
import 'dart:typed_data';

/// mpv can label PCM samples as WAVE_FORMAT_EXTENSIBLE. The Whisper WAV
/// decoder accepts the same samples when the PCM subtype is identified as 1.
Future<void> normalizeWavPcmHeader(File file) async {
  final bytes = await file.readAsBytes();
  if (bytes.length < 44 ||
      String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
      String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
    throw const FormatException('La captura no es un archivo WAV válido.');
  }
  final view = ByteData.sublistView(bytes);
  var offset = 12;
  while (offset + 8 <= bytes.length) {
    final size = view.getUint32(offset + 4, Endian.little);
    final start = offset + 8;
    if (start + size > bytes.length) {
      throw const FormatException('La captura WAV está incompleta.');
    }
    if (String.fromCharCodes(bytes.sublist(offset, offset + 4)) == 'fmt ') {
      if (size < 16) {
        throw const FormatException('La cabecera WAV es inválida.');
      }
      final format = view.getUint16(start, Endian.little);
      if (format == 1) return;
      if (format != 0xfffe || size < 40) {
        throw const FormatException('El audio capturado no es PCM.');
      }
      const pcmSubtype = <int>[
        1,
        0,
        0,
        0,
        0,
        0,
        16,
        0,
        128,
        0,
        0,
        170,
        0,
        56,
        155,
        113,
      ];
      if (view.getUint16(start + 14, Endian.little) != 16 ||
          !listEquals(bytes.sublist(start + 24, start + 40), pcmSubtype)) {
        throw const FormatException('El audio capturado no es PCM de 16 bits.');
      }
      view.setUint16(start, 1, Endian.little);
      await file.writeAsBytes(bytes, flush: true);
      return;
    }
    offset = start + size + (size.isOdd ? 1 : 0);
  }
  throw const FormatException('Falta la cabecera de audio WAV.');
}

bool listEquals(List<int> left, List<int> right) {
  if (left.length != right.length) return false;
  for (var i = 0; i < left.length; i++) {
    if (left[i] != right[i]) return false;
  }
  return true;
}
