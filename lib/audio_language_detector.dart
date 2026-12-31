import 'dart:async';
import 'dart:io';

import 'package:flutter_whisper_ggml/flutter_whisper.dart';
import 'package:media_kit/media_kit.dart';

import 'audio_languages.dart';
import 'wav_pcm_normalizer.dart';

/// Samples the current stream without sending its audio to a server.
class AudioLanguageDetector {
  Future<String?> detect(String url, {void Function(String)? onStatus}) async {
    final directory =
        await Directory.systemTemp.createTemp('netfelix-language-');
    final wav = File('${directory.path}${Platform.pathSeparator}sample.wav');
    FlutterWhisper? whisper;
    try {
      onStatus?.call('Capturando unos segundos de voz…');
      await captureSample(url, wav);
      onStatus?.call('Preparando detector local…');
      whisper = await FlutterWhisper.loadModel(
        model: WhisperModels.tinyQ5_1,
        config: const WhisperModelConfig(useGpu: false),
        onDownloadProgress: (progress) {
          onStatus?.call('Preparando modelo local: ${progress.percent}%');
        },
      );
      onStatus?.call('Analizando idioma…');
      final result = await whisper.transcribeFile(
        wav.path,
        config:
            const WhisperTranscribeConfig(language: 'auto', noContext: true),
      );
      final spoken = result.text.trim();
      if (spoken.length < 5 ||
          (spoken.startsWith('[') && spoken.endsWith(']'))) {
        return null;
      }
      return AudioLanguages.normalize(result.language);
    } finally {
      await whisper?.dispose();
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    }
  }

  Future<void> captureSample(String url, File wav) async {
    final player = Player(configuration: const PlayerConfiguration(vo: 'null'));
    try {
      final native = player.platform;
      if (native is! NativePlayer) {
        throw UnsupportedError(
            'La captura local requiere el reproductor nativo.');
      }
      await native.setProperty('options/ao-pcm-file', wav.path);
      await native.setProperty('options/ao', 'pcm');
      await native.setProperty('options/audio-samplerate', '16000');
      await native.setProperty('options/audio-channels', 'mono');
      await native.setProperty('options/audio-format', 's16');
      await native.setProperty('options/vid', 'no');
      final enoughAudio = Completer<void>();
      final subscription = player.stream.position.listen((position) {
        if (position >= const Duration(seconds: 12) &&
            !enoughAudio.isCompleted) {
          enoughAudio.complete();
        }
      });
      try {
        await player.open(Media(url));
        try {
          await enoughAudio.future.timeout(const Duration(seconds: 35));
        } on TimeoutException {
          // A live stream may not publish a position; inspect its audio file.
        }
      } finally {
        await subscription.cancel();
      }
      await player.stop();
    } finally {
      await player.dispose();
    }
    if (!await wav.exists() || await wav.length() < 16000) {
      throw const FormatException('No se pudo capturar voz de este vídeo.');
    }
    await normalizeWavPcmHeader(wav);
  }
}
