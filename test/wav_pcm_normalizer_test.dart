import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_whisper_ggml/src/wav_pcm_decoder.dart';
import 'package:netfelix/wav_pcm_normalizer.dart';

void main() {
  test('convierte la cabecera extensible PCM16 de mpv para Whisper', () async {
    final directory =
        await Directory.systemTemp.createTemp('netfelix-wav-test-');
    final file = File('${directory.path}${Platform.pathSeparator}sample.wav');
    try {
      final bytes = Uint8List(72);
      final data = ByteData.sublistView(bytes);
      bytes.setRange(0, 4, 'RIFF'.codeUnits);
      data.setUint32(4, bytes.length - 8, Endian.little);
      bytes.setRange(8, 12, 'WAVE'.codeUnits);
      bytes.setRange(12, 16, 'fmt '.codeUnits);
      data.setUint32(16, 40, Endian.little);
      data.setUint16(20, 0xfffe, Endian.little);
      data.setUint16(22, 1, Endian.little);
      data.setUint32(24, 16000, Endian.little);
      data.setUint32(28, 32000, Endian.little);
      data.setUint16(32, 2, Endian.little);
      data.setUint16(34, 16, Endian.little);
      data.setUint16(36, 22, Endian.little);
      data.setUint16(38, 16, Endian.little);
      bytes.setRange(44, 60, const [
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
      ]);
      bytes.setRange(60, 64, 'data'.codeUnits);
      data.setUint32(64, 4, Endian.little);
      data.setInt16(68, 0, Endian.little);
      data.setInt16(70, 1000, Endian.little);
      await file.writeAsBytes(bytes);

      await normalizeWavPcmHeader(file);
      final normalized = await file.readAsBytes();
      expect(ByteData.sublistView(normalized).getUint16(20, Endian.little), 1);
      expect(decodeWavPcm(normalized), hasLength(2));
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
