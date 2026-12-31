import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/playlist_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory folder;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('netfelix_test');
    PlaylistCache.directory = Directory('${folder.path}/listas');
  });
  tearDown(() async {
    PlaylistCache.directory = null;
    await folder.delete(recursive: true);
  });

  test('traslada a un archivo la copia de una versión anterior', () async {
    const url = 'https://example.org/l.m3u?user=x';
    SharedPreferences.setMockInitialValues({'entries.v1.$url': '[1]'});
    expect(await PlaylistCache.read(url), '[1]');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('entries.v1.$url'), isFalse);
    expect(await PlaylistCache.read(url), '[1]');
    await PlaylistCache.write(url, '[2]');
    expect(await PlaylistCache.read(url), '[2]');
    expect(await PlaylistCache.read('https://example.org/otra'), isNull);
    await PlaylistCache.remove(url);
    expect(await PlaylistCache.read(url), isNull);
  });

  test('una lista local se guarda en archivo y migra preferencias', () async {
    const url = 'netfelix://collection/1';
    SharedPreferences.setMockInitialValues({'entries.v1.$url': '[1]'});
    expect(await PlaylistCache.read(url), '[1]');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('entries.v1.$url'), isFalse);
    await PlaylistCache.write(url, '[2]');
    expect(await PlaylistCache.read(url), '[2]');
    await PlaylistCache.remove(url);
    expect(await PlaylistCache.read(url), isNull);
  });
}
