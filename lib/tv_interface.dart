import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tamaño de la interfaz. Sin elegir, un televisor usa [tvDefault]: Android TV
/// la dibuja como si la pantalla midiera solo 960 × 540.
class UiScale {
  static const _key = 'ui.scale.v1';
  static const min = 50;
  static const max = 130;
  static const step = 10;
  static const tvDefault = 70;

  /// Porcentaje elegido, o null para el automático.
  static final chosen = ValueNotifier<int?>(null);

  static int automatic(Size size, {required bool android}) =>
      android && size.width >= 940 && size.height < 600 ? tvDefault : 100;

  static Future<void> load() async {
    final saved = (await SharedPreferences.getInstance()).getInt(_key);
    chosen.value = saved?.clamp(min, max);
  }

  static Future<void> save(int? value) async {
    chosen.value = value?.clamp(min, max);
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setInt(_key, chosen.value!);
    }
  }
}

/// Aplica el zoom a toda la aplicación y marca el elemento elegido con el
/// mando o el teclado.
class TvInterface extends StatelessWidget {
  const TvInterface({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final content = FocusRing(
      // En una tele no hay otra forma de salir de un campo de texto que subir
      // o bajar; por defecto esas teclas mueven el cursor del texto.
      child: Platform.isAndroid
          ? Shortcuts(shortcuts: const {
              SingleActivator(LogicalKeyboardKey.arrowUp):
                  DirectionalFocusIntent(TraversalDirection.up,
                      ignoreTextFields: false),
              SingleActivator(LogicalKeyboardKey.arrowDown):
                  DirectionalFocusIntent(TraversalDirection.down,
                      ignoreTextFields: false),
            }, child: child)
          : child,
    );
    return ValueListenableBuilder<int?>(
      valueListenable: UiScale.chosen,
      child: content,
      builder: (context, chosen, child) {
        final media = MediaQuery.of(context);
        final percent = chosen ??
            UiScale.automatic(media.size, android: Platform.isAndroid);
        final scale = percent / 100;
        final size = media.size / scale;
        return MediaQuery(
          data: media.copyWith(
            size: size,
            padding: media.padding / scale,
            viewPadding: media.viewPadding / scale,
            viewInsets: media.viewInsets / scale,
          ),
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox.fromSize(size: size, child: child),
          ),
        );
      },
    );
  }
}

/// Marco brillante alrededor del elemento con el foco. Aparece al usar el
/// mando o las flechas y se oculta al usar el ratón o tocar la pantalla.
class FocusRing extends StatefulWidget {
  const FocusRing({required this.child, super.key});
  final Widget child;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  static final _keys = {
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.select,
  };

  final _area = GlobalKey();
  final _rect = ValueNotifier<Rect?>(null);
  bool _byKeys = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    FocusManager.instance.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback(_afterFrame);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    FocusManager.instance.removeListener(_update);
    _rect.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyUpEvent && _keys.contains(event.logicalKey)) {
      _byKeys = true;
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    return false;
  }

  /// El elemento se mueve al desplazar la lista: se mide tras cada imagen, sin
  /// pedir ninguna de más.
  void _afterFrame(Duration _) {
    if (!mounted) return;
    _update();
    WidgetsBinding.instance.addPostFrameCallback(_afterFrame);
  }

  void _update() {
    if (mounted) _rect.value = _measure();
  }

  Rect? _measure() {
    final node = FocusManager.instance.primaryFocus;
    final area = _area.currentContext?.findRenderObject();
    if (!_byKeys || node == null || node is FocusScopeNode) return null;
    final box = node.context?.findRenderObject();
    if (area is! RenderBox || box is! RenderBox) return null;
    if (!box.attached || !box.hasSize || !area.hasSize) return null;
    final rect = MatrixUtils.transformRect(
        box.getTransformTo(area), Offset.zero & box.size);
    // El vídeo a pantalla completa no necesita marco.
    if (!rect.isFinite ||
        rect.width > area.size.width * .95 &&
            rect.height > area.size.height * .8) {
      return null;
    }
    return rect;
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          _byKeys = false;
          _update();
        },
        child: Stack(key: _area, fit: StackFit.expand, children: [
          widget.child,
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                  key: const ValueKey('marco-foco'),
                  painter: FocusRingPainter(_rect)),
            ),
          ),
        ]),
      );
}

class FocusRingPainter extends CustomPainter {
  FocusRingPainter(this.rect) : super(repaint: rect);
  final ValueNotifier<Rect?> rect;

  @override
  void paint(Canvas canvas, Size size) {
    final target = rect.value;
    if (target == null) return;
    // Pegado al borde de la pantalla, el marco se dibuja hacia dentro.
    final outline =
        target.inflate(3).intersect((Offset.zero & size).deflate(3));
    if (outline.width <= 0 || outline.height <= 0) return;
    final shape = RRect.fromRectAndRadius(outline, const Radius.circular(12));
    final paint = Paint()..style = PaintingStyle.stroke;
    canvas.drawRRect(
        shape,
        paint
          ..strokeWidth = 9
          ..color = const Color(0xcc000000));
    canvas.drawRRect(
        shape,
        paint
          ..strokeWidth = 5
          ..color = const Color(0xffffc233));
  }

  @override
  bool shouldRepaint(FocusRingPainter oldDelegate) => oldDelegate.rect != rect;
}

/// Ajuste del tamaño con dos botones, cómodo con el mando.
class UiScaleTile extends StatelessWidget {
  const UiScaleTile({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int?>(
        valueListenable: UiScale.chosen,
        builder: (context, chosen, _) {
          // El tamaño real de la pantalla, sin el zoom ya aplicado.
          final view = View.of(context);
          final percent = chosen ??
              UiScale.automatic(view.physicalSize / view.devicePixelRatio,
                  android: Platform.isAndroid);
          return ListTile(
            leading: const Icon(Icons.zoom_out_map),
            title: const Text('Tamaño de la interfaz'),
            subtitle: Text(chosen == null
                ? '$percent % (automático). Redúcelo para ver más contenido.'
                : '$percent %. Redúcelo para ver más contenido.'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (chosen != null)
                TextButton(
                    onPressed: () => UiScale.save(null),
                    child: const Text('Automático')),
              IconButton(
                tooltip: 'Reducir',
                icon: const Icon(Icons.remove),
                onPressed: percent <= UiScale.min
                    ? null
                    : () => UiScale.save(percent - UiScale.step),
              ),
              IconButton(
                tooltip: 'Ampliar',
                icon: const Icon(Icons.add),
                onPressed: percent >= UiScale.max
                    ? null
                    : () => UiScale.save(percent + UiScale.step),
              ),
            ]),
          );
        },
      );
}
