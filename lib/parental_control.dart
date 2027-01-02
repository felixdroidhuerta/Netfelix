import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tv_interface.dart';

/// Control parental. De la contraseña solo se guarda un resumen con sal.
class ParentalControl {
  const ParentalControl._(this.enabled, this._salt, this._hash);

  /// Sin contraseña y desactivado, como en una instalación nueva.
  static const off = ParentalControl._(false, '', '');
  static const minLength = 4;
  static const _key = 'parental.v1';
  static const _rounds = 20000;

  final bool enabled;
  final String _salt;
  final String _hash;

  bool get hasPassword => _hash.isNotEmpty;

  bool verify(String password) =>
      hasPassword && _digest(password, _salt) == _hash;

  ParentalControl withEnabled(bool value) =>
      ParentalControl._(value && hasPassword, _salt, _hash);

  ParentalControl withPassword(String password) {
    final random = Random.secure();
    final salt =
        base64Url.encode(List.generate(16, (_) => random.nextInt(256)));
    return ParentalControl._(enabled, salt, _digest(password, salt));
  }

  static String _digest(String password, String salt) {
    final mac = Hmac(sha256, utf8.encode(password));
    var block = mac.convert(utf8.encode(salt)).bytes;
    final result = [...block];
    for (var i = 1; i < _rounds; i++) {
      block = mac.convert(block).bytes;
      for (var j = 0; j < result.length; j++) {
        result[j] ^= block[j];
      }
    }
    return base64Url.encode(result);
  }

  static Future<ParentalControl> load() async {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    if (saved == null) return off;
    try {
      final data = jsonDecode(saved) as Map<String, dynamic>;
      return ParentalControl._(data['enabled'] as bool, data['salt'] as String,
          data['hash'] as String);
    } catch (_) {
      return off;
    }
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode({'enabled': enabled, 'salt': _salt, 'hash': _hash}));
  }
}

/// Pide la contraseña. Devuelve true solo si es correcta.
Future<bool> askParentalPassword(BuildContext context, ParentalControl control,
    {String reason = 'Introduce la contraseña del control parental.'}) async {
  final result = await showDialog<String>(
    context: context,
    builder: (_) => _PasswordDialog(
      title: 'Control parental',
      message: reason,
      validate: (password, _) =>
          control.verify(password) ? null : 'Contraseña incorrecta.',
    ),
  );
  return result != null;
}

Future<String?> _askNewPassword(BuildContext context) => showDialog<String>(
      context: context,
      builder: (_) => _PasswordDialog(
        title: 'Nueva contraseña',
        message: 'Usa al menos ${ParentalControl.minLength} caracteres. '
            'Apúntala: Netfelix no puede recuperarla.',
        repeat: true,
        validate: (password, repeated) {
          if (password.length < ParentalControl.minLength) {
            return 'Usa al menos ${ParentalControl.minLength} caracteres.';
          }
          return password == repeated ? null : 'Las contraseñas no coinciden.';
        },
      ),
    );

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog(
      {required this.title,
      required this.message,
      required this.validate,
      this.repeat = false});
  final String title;
  final String message;
  final bool repeat;
  final String? Function(String password, String repeated) validate;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  final _repeated = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _repeated.dispose();
    super.dispose();
  }

  void _accept() {
    final error = widget.validate(_password.text, _repeated.text);
    if (error == null) {
      Navigator.pop(context, _password.text);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(widget.message),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('parental-clave'),
                controller: _password,
                autofocus: true,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                    labelText: 'Contraseña',
                    errorText: widget.repeat ? null : _error),
                onSubmitted: widget.repeat ? null : (_) => _accept(),
              ),
              if (widget.repeat)
                TextField(
                  key: const ValueKey('parental-repetir'),
                  controller: _repeated,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                      labelText: 'Repite la contraseña', errorText: _error),
                  onSubmitted: (_) => _accept(),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar')),
          FilledButton(onPressed: _accept, child: const Text('Aceptar')),
        ],
      );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage(
      {required this.control, required this.onChanged, super.key});
  final ParentalControl control;
  final ValueChanged<ParentalControl> onChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late ParentalControl _control = widget.control;

  Future<void> _apply(ParentalControl value) async {
    await value.save();
    widget.onChanged(value);
    if (mounted) setState(() => _control = value);
  }

  Future<void> _toggle(bool enable) async {
    if (!enable) {
      if (await askParentalPassword(context, _control,
          reason: 'Introduce la contraseña para desactivar el control '
              'parental.')) {
        await _apply(_control.withEnabled(false));
      }
      return;
    }
    var next = _control;
    if (!next.hasPassword) {
      final password = await _askNewPassword(context);
      if (password == null) return;
      next = next.withPassword(password);
    }
    await _apply(next.withEnabled(true));
  }

  Future<void> _changePassword() async {
    if (!await askParentalPassword(context, _control,
        reason: 'Introduce la contraseña actual.')) {
      return;
    }
    if (!mounted) return;
    final password = await _askNewPassword(context);
    if (password != null) await _apply(_control.withPassword(password));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Configuración')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const UiScaleTile(),
          SwitchListTile(
            autofocus: true,
            secondary: const Icon(Icons.lock_outline),
            title: const Text('Control parental'),
            subtitle: Text(_control.enabled
                ? 'Activado: los canales XXX piden contraseña.'
                : 'Desactivado: los canales XXX se ven libremente.'),
            value: _control.enabled,
            onChanged: _toggle,
          ),
          if (_control.hasPassword)
            ListTile(
              leading: const Icon(Icons.password),
              title: const Text('Cambiar contraseña'),
              onTap: _changePassword,
            ),
        ]),
      );
}
