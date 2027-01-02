import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/fullscreen_video.dart';
import 'package:netfelix/tv_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    UiScale.chosen.value = null;
  });
  tearDown(() => UiScale.chosen.value = null);

  Widget app(Widget home) => MaterialApp(
      builder: (_, child) => TvInterface(child: child!),
      home: Scaffold(body: home));
  Rect? ring(WidgetTester tester) => (tester
          .widget<CustomPaint>(find.byKey(const ValueKey('marco-foco')))
          .painter! as FocusRingPainter)
      .rect
      .value;

  testWidgets('el marco sigue al foco con las flechas', (tester) async {
    await tester.pumpWidget(app(Column(children: [
      for (final name in ['uno', 'dos'])
        SizedBox(
            width: 200,
            height: 60,
            child: TextButton(onPressed: () {}, child: Text(name)))
    ])));
    expect(ring(tester), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final first = ring(tester);
    expect(first, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(ring(tester)!.top, greaterThan(first!.top));
    // Con el ratón o el dedo no estorba.
    await tester.tap(find.text('uno'));
    await tester.pumpAndSettle();
    expect(ring(tester), isNull);
  });

  testWidgets('reducir la interfaz deja más espacio y se guarda',
      (tester) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late Size seen;
    var taps = 0;
    await tester.pumpWidget(app(Builder(builder: (context) {
      seen = MediaQuery.sizeOf(context);
      return ListView(children: [
        const UiScaleTile(),
        TextButton(onPressed: () => taps++, child: const Text('pulsar')),
      ]);
    })));
    expect(seen, const Size(960, 540));
    await tester.tap(find.byTooltip('Reducir'));
    await tester.tap(find.byTooltip('Reducir'));
    await tester.pumpAndSettle();
    expect(UiScale.chosen.value, lessThan(100));
    expect(seen.width, greaterThan(960));
    // Con el zoom, los toques siguen cayendo en su sitio.
    await tester.tap(find.text('pulsar'));
    expect(taps, 1);
    final saved = UiScale.chosen.value;
    UiScale.chosen.value = null;
    await UiScale.load();
    expect(UiScale.chosen.value, saved);
  });

  test('el tamaño automático solo reduce en televisores', () {
    expect(UiScale.automatic(const Size(960, 540), android: true), 70);
    expect(UiScale.automatic(const Size(412, 915), android: true), 100);
    expect(UiScale.automatic(const Size(915, 412), android: true), 100);
    expect(UiScale.automatic(const Size(960, 540), android: false), 100);
  });

  testWidgets('la pantalla completa se maneja con el mando', (tester) async {
    var plays = 0;
    var exits = 0;
    await tester.pumpWidget(app(FullscreenVideo(
        video: const SizedBox.expand(),
        onPlayPause: () => plays++,
        onExit: () => exits++)));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(plays, 1);
    await tester.pump(const Duration(seconds: 4));
    expect(find.textContaining('Atrás: salir'), findsNothing);
    expect(ring(tester), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(find.textContaining('Atrás: salir'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(exits, 1);
    await tester.pump(const Duration(seconds: 4));
  });
}
