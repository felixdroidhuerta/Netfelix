import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Vídeo a pantalla completa manejable con el mando: OK pausa o continúa y
/// Atrás sale.
class FullscreenVideo extends StatefulWidget {
  const FullscreenVideo(
      {required this.video,
      required this.onExit,
      required this.onPlayPause,
      this.status,
      super.key});
  final Widget video;
  final VoidCallback onExit;
  final VoidCallback onPlayPause;
  final String? status;

  @override
  State<FullscreenVideo> createState() => _FullscreenVideoState();
}

class _FullscreenVideoState extends State<FullscreenVideo> {
  static final _playKeys = {
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.gameButtonA,
    LogicalKeyboardKey.mediaPlayPause,
  };
  Timer? _timer;
  bool _help = true;

  @override
  void initState() {
    super.initState();
    _hideLater();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _hideLater() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _help = false);
    });
  }

  void _showHelp() {
    setState(() => _help = true);
    _hideLater();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    // Atrás lo gestiona la página; el volumen, el sistema.
    final isPlay = _playKeys.contains(key);
    final isArrow = key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight;
    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) widget.onExit();
      return KeyEventResult.handled;
    }
    if (!isPlay && !isArrow) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      if (isPlay) widget.onPlayPause();
      _showHelp();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _showHelp,
          onDoubleTap: widget.onExit,
          child: ColoredBox(
            color: Colors.black,
            child: Stack(fit: StackFit.expand, children: [
              IgnorePointer(child: widget.video),
              if (widget.status != null)
                Align(
                  alignment: Alignment.topCenter,
                  child: _label(widget.status!),
                ),
              if (_help)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _label('OK: pausar o continuar  ·  Atrás: salir'),
                    ExcludeFocus(
                      child: IconButton.filledTonal(
                          tooltip: 'Salir de pantalla completa',
                          onPressed: widget.onExit,
                          icon: const Icon(Icons.fullscreen_exit)),
                    ),
                  ]),
                ),
            ]),
          ),
        ),
      );

  Widget _label(String text) => Container(
        margin: const EdgeInsets.all(20),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
            color: const Color(0xcc000000),
            borderRadius: BorderRadius.circular(8)),
        child: Text(text),
      );
}
