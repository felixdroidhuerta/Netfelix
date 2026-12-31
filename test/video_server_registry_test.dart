import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/video_server_registry.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('guarda y quita dominios introducidos como URL', () async {
    await VideoServerRegistry.add('https://Otro.Example/e/abc');
    expect(await VideoServerRegistry.load(), {'otro.example'});
    await VideoServerRegistry.remove('otro.example');
    expect(await VideoServerRegistry.load(), isEmpty);
  });

  test('rechaza URL con credenciales', () {
    expect(VideoServerRegistry.hostFrom('https://user:pass@otro.example/e/abc'),
        isNull);
  });
}
