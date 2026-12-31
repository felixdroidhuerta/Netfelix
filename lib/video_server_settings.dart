import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'video_server_registry.dart';
import 'video_resolver.dart';

Future<bool> showVideoServerSettings(BuildContext context,
    {String? currentUrl}) async {
  final input = TextEditingController(text: currentUrl ?? '');
  final hosts = await VideoServerRegistry.load();
  if (!context.mounted) {
    input.dispose();
    return false;
  }
  var changed = false;
  var checking = false;
  String? resultText;
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: const Text('Servidores de vídeo'),
        content: SizedBox(
          width: 470,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Pega un enlace de vídeo del servidor para probar '
                'automáticamente las formas de entrega compatibles. '
                'También puedes añadir solo el dominio; se comprobarán '
                'sus enlaces cuando los abras.'),
            const SizedBox(height: 12),
            TextField(
              controller: input,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Dominio o enlace de vídeo de ejemplo',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: checking
                    ? null
                    : () async {
                        final host = VideoServerRegistry.hostFrom(input.text);
                        if (host == null) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(const SnackBar(
                            content: Text('Introduce un dominio o URL válida.'),
                          ));
                          return;
                        }
                        final raw = input.text.trim();
                        final sample = Uri.tryParse(
                            raw.contains('://') ? raw : 'https://$raw');
                        update(() {
                          checking = true;
                          resultText = null;
                        });
                        ResolvedVideo? detected;
                        if (sample != null &&
                            sample.pathSegments.isNotEmpty &&
                            sample.pathSegments
                                .any((part) => part.isNotEmpty)) {
                          final client = http.Client();
                          try {
                            detected = await VideoResolvers.open(client,
                                    extraVidaraHosts: {...hosts, host})
                                .resolve(sample);
                          } finally {
                            client.close();
                          }
                        }
                        if (!context.mounted) return;
                        if (host == VideoServerRegistry.builtIn) {
                          update(() {
                            checking = false;
                            resultText = 'Este servidor ya está integrado.';
                          });
                          return;
                        }
                        await VideoServerRegistry.add(host);
                        if (!context.mounted) return;
                        update(() {
                          hosts.add(host);
                          changed = true;
                          checking = false;
                          resultText = detected != null
                              ? 'Vídeo detectado: ${detected.uri.pathSegments.last}'
                              : 'Servidor añadido. Se probarán los métodos '
                                  'compatibles al abrir sus enlaces.';
                        });
                      },
                icon: const Icon(Icons.add),
                label: const Text('Añadir servidor'),
              ),
            ),
            if (resultText != null) ...[
              const SizedBox(height: 8),
              Text(resultText!),
            ],
            const SizedBox(height: 8),
            const ListTile(
              dense: true,
              leading: Icon(Icons.check_circle_outline),
              title: Text('vidara.so'),
              subtitle: Text('Integrado en Netfelix'),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final host in hosts.toList()..sort())
                    ListTile(
                      dense: true,
                      title: Text(host),
                      trailing: IconButton(
                        tooltip: 'Quitar servidor',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await VideoServerRegistry.remove(host);
                          update(() {
                            hosts.remove(host);
                            changed = true;
                          });
                        },
                      ),
                    ),
                ],
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, changed),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    ),
  );
  input.dispose();
  return result ?? changed;
}
