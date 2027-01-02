import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/parental_control.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('guarda el estado sin la contraseña en claro', () async {
    SharedPreferences.setMockInitialValues({});
    expect((await ParentalControl.load()).enabled, isFalse);
    // Sin contraseña no se puede activar.
    expect(ParentalControl.off.withEnabled(true).enabled, isFalse);
    await ParentalControl.off.withPassword('secreto').withEnabled(true).save();
    final saved =
        (await SharedPreferences.getInstance()).getString('parental.v1')!;
    expect(saved, isNot(contains('secreto')));
    final control = await ParentalControl.load();
    expect(control.enabled, isTrue);
    expect(control.verify('secreto'), isTrue);
    expect(control.verify('Secreto'), isFalse);
    expect(control.verify(''), isFalse);
    final changed = control.withPassword('otra');
    expect(changed.enabled, isTrue);
    expect(changed.verify('secreto'), isFalse);
    expect(changed.verify('otra'), isTrue);
  });
}
