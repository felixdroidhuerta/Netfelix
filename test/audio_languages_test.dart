import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:netfelix/audio_languages.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('normaliza etiquetas de pistas y omite idioma ausente', () {
    expect(AudioLanguages.normalize('spa-ES'), 'es');
    expect(AudioLanguages.normalize('ENG'), 'en');
    expect(AudioLanguages.normalize('und'), isNull);
    final codes = AudioLanguages.fromTracks(const Tracks(audio: [
      AudioTrack('auto', null, null),
      AudioTrack('1', 'Principal', 'spa'),
      AudioTrack('2', 'Original', 'eng'),
    ]));
    expect(codes, ['es', 'en']);
  });

  test('conserva idioma declarado frente a una estimación', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AudioLanguageStore();
    const url = 'https://example.org/video.mp4';
    final inferred = await store.saveEstimate(url, 'en');
    expect(inferred?.label, 'Idioma estimado: Inglés');
    await store.saveTracks(url, ['spa']);
    final after = await store.saveEstimate(url, 'fr');
    expect(after?.label, 'Audio: Español');
    expect((await store.loadAll())[url]?.codes, ['es']);
  });
}
