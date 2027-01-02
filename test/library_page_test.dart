import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/main.dart';
import 'package:netfelix/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// La unión de listas se calcula en otro hilo, fuera del reloj de la prueba.
Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
  expect(finder, findsOneWidget);
}

void main() {
  testWidgets('un canal repetido muestra una ficha y todas sus opciones',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const url = 'netfelix://collection/1';
    const group = 'TV';
    SharedPreferences.setMockInitialValues({
      'sources.v1': jsonEncode([
        {'name': 'Mis canales', 'url': url}
      ]),
      'entries.v1.$url': jsonEncode([
        {
          'name': 'La 1',
          'url': 'https://a.org/1',
          'group': group,
          'source': 'Lista A'
        },
        {
          'name': 'La 1 HD',
          'url': 'https://b.org/1',
          'group': group,
          'source': 'Lista B'
        },
      ]),
      // Favorito guardado sobre el segundo enlace antes de unir los canales.
      'favorites.v1': ['$url\tla 1 hd\ttv'],
    });
    await tester.pumpWidget(const NetfelixApp());
    await waitFor(tester, find.text('1 fichas · 2 enlaces'));
    expect(find.text('2 opciones'), findsOneWidget);
    expect(find.byTooltip('Quitar de favoritos'), findsOneWidget);

    await tester.tap(find.byTooltip('Reproducir otra opción'));
    await tester.pumpAndSettle();
    expect(find.text('Opción 1 · La 1 · Lista A'), findsOneWidget);
    expect(find.text('Opción 2 · La 1 HD · Lista B'), findsOneWidget);
  });

  testWidgets('la búsqueda recorre todas las listas', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, String> entry(String name, String host) =>
        {'name': name, 'url': 'https://$host.org/$name', 'group': 'TV'};
    SharedPreferences.setMockInitialValues({
      'sources.v1': jsonEncode([
        {'name': 'Lista A', 'url': 'https://a.org/l.m3u'},
        {'name': 'Lista B', 'url': 'https://b.org/l.m3u'},
      ]),
      'entries.v1.https://a.org/l.m3u':
          jsonEncode([entry('Uno', 'a'), entry('Común', 'a')]),
      'entries.v1.https://b.org/l.m3u':
          jsonEncode([entry('Dos', 'b'), entry('Común', 'b')]),
    });
    await tester.pumpWidget(const NetfelixApp());
    await waitFor(tester, find.text('3 fichas · 4 enlaces'));

    await tester.tap(find.text('Lista A'));
    await tester.pumpAndSettle();
    expect(find.text('2 fichas · 2 enlaces'), findsOneWidget);
    expect(find.text('Dos'), findsNothing);

    await tester.enterText(find.byType(TextField), 'dos');
    await tester.pumpAndSettle();
    expect(find.text('Resultados en todas las listas'), findsOneWidget);
    expect(find.text('1 fichas · 1 enlaces'), findsOneWidget);
    expect(find.text('Dos'), findsOneWidget);

    // Un favorito marcado en la vista unificada vale también en su lista.
    await tester.enterText(find.byType(TextField), 'comun');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Añadir a favoritos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lista B'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Quitar de favoritos'), findsOneWidget);

    // Quitarla desde la vista unificada la quita de las dos listas.
    await tester.tap(find.text('Todas las listas'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'comun');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Quitar canal de esta lista'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quitar canal'));
    await tester.pump(const Duration(
        milliseconds: 500)); // Netsy sigue animada sin resultados.
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('2 fichas · 2 enlaces'), findsOneWidget);
    await tester.tap(find.text('Lista B'));
    await tester.pumpAndSettle();
    expect(find.text('1 fichas · 1 enlaces'), findsOneWidget);
  });

  testWidgets('País agrupa los países y convive con los temas', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, String> entry(String name) =>
        {'name': name, 'url': 'https://a.org/${name.hashCode}', 'group': 'VIP'};
    SharedPreferences.setMockInitialValues({
      'sources.v1': jsonEncode([
        {'name': 'Lista A', 'url': 'https://a.org/l.m3u'},
      ]),
      'entries.v1.https://a.org/l.m3u': jsonEncode([
        entry('ES: DAZN 1'),
        entry('ES: Zeta'),
        entry('PT: Zeta Dos'),
        entry('Zeta Tres'),
      ]),
      // Antes el país se guardaba como si fuera una categoría.
      'themes.v1': jsonEncode({'https://a.org/l.m3u\tzeta tres\tvip': 'Perú'}),
      'labels.v1': jsonEncode({
        'pt: zeta dos': ['tv', 'Toros', 'Portugal']
      }),
    });
    await tester.pumpWidget(const NetfelixApp());
    await waitFor(tester, find.text('4 fichas · 4 enlaces'));
    Finder tile(String name) => find.byKey(ValueKey('categoria-$name'));
    expect(tile('Deportes'), findsOneWidget);
    expect(tile('Toros'), findsOneWidget);
    expect(tile('España'), findsNothing);

    await tester.tap(find.text('País'));
    await tester.pumpAndSettle();
    expect(find.text('España (2)'), findsOneWidget);
    expect(find.text('Perú (1)'), findsOneWidget);
    await tester.tap(tile('España'));
    await tester.pumpAndSettle();
    expect(find.text('2 fichas · 2 enlaces'), findsOneWidget);
    await tester.tap(tile('Toros'));
    await tester.pumpAndSettle();
    expect(find.text('1 fichas · 1 enlaces'), findsOneWidget);
  });

  test('solo 404 y 410 ofrecen eliminar', () {
    expect(describeFailure(404)!.gone, isTrue);
    expect(describeFailure(410)!.gone, isTrue);
    expect(describeFailure(401)!.gone, isFalse);
    expect(describeFailure(403), isNull);
    expect(describeFailure(503), isNull);
    expect(describeFailure(200), isNull);
  });

  testWidgets('eliminar un vídeo pide confirmación', (tester) async {
    var removed = 0;
    const video = MediaEntry(name: 'Uno', url: 'https://a.org/1');
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                            body: RemoveVideoButton(
                                entry: video,
                                onRemove: () async => removed++)))),
                child: const Text('abrir')))));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar este vídeo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(removed, 0);
    await tester.tap(find.text('Eliminar este vídeo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(removed, 1);
    expect(find.text('abrir'), findsOneWidget);
  });

  testWidgets('el control parental oculta XXX hasta poner la contraseña',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const list = 'https://a.org/l.m3u';
    SharedPreferences.setMockInitialValues({
      'sources.v1': jsonEncode([
        {'name': 'Lista A', 'url': list},
      ]),
      'entries.v1.$list': jsonEncode([
        {'name': 'Zeta', 'url': 'https://a.org/1', 'group': 'TV'},
        {'name': 'Prohibido', 'url': 'https://a.org/2', 'group': 'XXX 18+'},
      ]),
      'favorites.v1': ['$list\tprohibido\txxx 18+'],
    });
    await tester.pumpWidget(const NetfelixApp());
    await waitFor(tester, find.text('2 fichas · 2 enlaces'));
    final clave = find.byKey(const ValueKey('parental-clave'));
    final adult = find.byKey(const ValueKey('categoria-XXX'));
    Future<void> accept() async {
      await tester.tap(find.text('Aceptar'));
      await tester.pumpAndSettle();
    }

    // Activarlo por primera vez obliga a definir la contraseña.
    await tester.tap(find.byTooltip('Configuración'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.enterText(clave, '1234');
    await tester.enterText(
        find.byKey(const ValueKey('parental-repetir')), '9999');
    await accept();
    expect(find.text('Las contraseñas no coinciden.'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('parental-repetir')), '1234');
    await accept();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // No aparece en el inicio, en la búsqueda ni dentro de su lista.
    expect(find.text('1 fichas · 1 enlaces'), findsOneWidget);
    expect(find.text('Prohibido'), findsNothing);
    await tester.tap(find.text('Lista A'));
    await tester.pumpAndSettle();
    expect(find.text('Prohibido'), findsNothing);
    await tester.enterText(find.byType(TextField), 'prohibido');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('0 fichas · 0 enlaces'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();

    // La categoría pide la contraseña y se cierra al salir de ella.
    await tester.tap(adult);
    await tester.pumpAndSettle();
    await tester.enterText(clave, '0000');
    await accept();
    expect(find.text('Contraseña incorrecta.'), findsOneWidget);
    await tester.enterText(clave, '1234');
    await accept();
    expect(find.text('Prohibido'), findsOneWidget);
    await tester.tap(find.text('Todo el contenido'));
    await tester.pumpAndSettle();
    expect(find.text('Prohibido'), findsNothing);
    await tester.tap(adult);
    await tester.pumpAndSettle();
    expect(clave, findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Prohibido'), findsNothing);

    // Para quitarlo hace falta la contraseña; después queda libre.
    await tester.tap(find.byTooltip('Configuración'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.enterText(clave, '1234');
    await accept();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Prohibido'), findsOneWidget);
  });
}
