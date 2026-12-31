# Reproducir páginas de vídeo abiertas en Netfelix

Guía para que Netfelix acepte la **página** de un vídeo, además del enlace directo al archivo.

## Qué cubre

| Fuente | Cómo se obtiene el vídeo |
|---|---|
| Internet Archive | API pública |
| Cualquier servidor PeerTube | API pública |
| Vidara (`/e/...`) | API que usa su reproductor para obtener HLS al abrir |
| StreamRuby | URL HLS declarada en `sources.file` de JWPlayer |
| Tu servidor Jellyfin | API oficial, con tu clave |
| Páginas que declaran su vídeo | `<video src>`, `og:video` o `contentUrl` |

**No cubre** las webs que no ofrecen un vídeo o una API accesible. Vidara se añadió después de esta guía inicial: su página usa `/api/stream` para entregar un enlace HLS temporal, que Netfelix solicita al reproducir. No se garantiza que todos los enlaces de Cinexin estén activos.

Si tus vídeos ya tienen un enlace directo (`.mp4`, `.m3u8`…), no necesitas nada de esto: ponlos en una lista y funcionan.

## Cómo funciona

1. Pulsas reproducir.
2. Si el enlace es un archivo de vídeo, se abre como ahora.
3. Si es una página, se pregunta a cada resolutor, del más concreto al más general.
4. Si alguno devuelve una dirección, se reproduce. Si no, se muestra el aviso actual.

La dirección se busca en cada reproducción y no se guarda, porque muchas caducan.

## Paso 1. Añadir la dependencia

En `pubspec.yaml`, dentro de `dependencies`:

```yaml
  html: ^0.15.4
```

Después:

```powershell
& 'C:\dev\flutter\bin\flutter.bat' pub get
```

## Paso 2. Crear `lib/video_resolver.dart`

```dart
import 'dart:convert';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

class ResolvedVideo {
  const ResolvedVideo(this.uri, {this.headers = const {}});
  final Uri uri;
  final Map<String, String> headers;
}

/// Devuelve null si la dirección no es suya o no publica ningún vídeo.
abstract class VideoResolver {
  Future<ResolvedVideo?> resolve(Uri page);
}

const _timeout = Duration(seconds: 10);

Future<dynamic> _getJson(http.Client client, Uri uri) async {
  final response = await client.get(uri).timeout(_timeout);
  if (response.statusCode != 200) return null;
  try {
    return jsonDecode(utf8.decode(response.bodyBytes));
  } on FormatException {
    return null;
  }
}

class InternetArchiveResolver implements VideoResolver {
  InternetArchiveResolver(this.client);
  final http.Client client;

  @override
  Future<ResolvedVideo?> resolve(Uri page) async {
    final parts = page.pathSegments;
    if (page.host != 'archive.org' ||
        parts.length < 2 ||
        parts.first != 'details') {
      return null;
    }
    final data = await _getJson(
        client, Uri.https('archive.org', '/metadata/${parts[1]}'));
    final files = data is Map ? data['files'] : null;
    if (files is! List) return null;
    for (final file in files.whereType<Map>()) {
      final name = file['name']?.toString() ?? '';
      if (name.toLowerCase().endsWith('.mp4')) {
        return ResolvedVideo(Uri(
          scheme: 'https',
          host: 'archive.org',
          pathSegments: ['download', parts[1], ...name.split('/')],
        ));
      }
    }
    return null;
  }
}

class PeerTubeResolver implements VideoResolver {
  PeerTubeResolver(this.client);
  final http.Client client;

  @override
  Future<ResolvedVideo?> resolve(Uri page) async {
    final parts = page.pathSegments;
    final isVideo = (parts.length == 2 && parts.first == 'w') ||
        (parts.length == 3 && parts[0] == 'videos' && parts[1] == 'watch');
    if (!isVideo) return null;
    final data =
        await _getJson(client, page.resolve('/api/v1/videos/${parts.last}'));
    if (data is! Map) return null;
    final playlists = data['streamingPlaylists'];
    if (playlists is List && playlists.isNotEmpty) {
      return ResolvedVideo(Uri.parse(playlists.first['playlistUrl'] as String));
    }
    final files = data['files'];
    if (files is List && files.isNotEmpty) {
      return ResolvedVideo(Uri.parse(files.first['fileUrl'] as String));
    }
    return null;
  }
}

class JellyfinResolver implements VideoResolver {
  JellyfinResolver(this.server, this.apiKey);
  final Uri server;
  final String apiKey;

  @override
  Future<ResolvedVideo?> resolve(Uri page) async {
    // La clave solo puede viajar al servidor configurado.
    if (page.origin != server.origin) return null;
    final id = RegExp(r'[?&]id=([0-9a-fA-F-]+)').firstMatch(page.fragment);
    if (id == null) return null;
    return ResolvedVideo(
      server.resolve('/Videos/${id.group(1)}/stream?static=true'),
      headers: {'Authorization': 'MediaBrowser Token="$apiKey"'},
    );
  }
}

/// Lee solo lo que la página declara con etiquetas estándar.
class OpenPageResolver implements VideoResolver {
  OpenPageResolver(this.client);
  final http.Client client;

  @override
  Future<ResolvedVideo?> resolve(Uri page) async {
    final response =
        await client.send(http.Request('GET', page)).timeout(_timeout);
    final type = response.headers['content-type'] ?? '';
    if (response.statusCode != 200 || !type.contains('text/html')) {
      await response.stream.listen((_) {}).cancel();
      return null;
    }
    final bytes = <int>[];
    await for (final chunk in response.stream.timeout(_timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > 2 * 1024 * 1024) break;
    }
    return find(utf8.decode(bytes, allowMalformed: true), page);
  }

  static ResolvedVideo? find(String body, Uri page) {
    final document = html.parse(body);
    final candidates = <String?>[
      for (final node in document.querySelectorAll('video[src], video source'))
        node.attributes['src'],
      for (final node in document.querySelectorAll(
          'meta[property="og:video"], meta[property="og:video:url"], '
          'meta[property="og:video:secure_url"]'))
        node.attributes['content'],
      for (final node
          in document.querySelectorAll('script[type="application/ld+json"]'))
        ..._contentUrls(node.text),
    ];
    for (final value in candidates) {
      final relative = Uri.tryParse(value?.trim() ?? '');
      if (relative == null || relative.toString().isEmpty) continue;
      final uri = page.resolveUri(relative);
      // og:video a menudo apunta a otro reproductor web, no a un archivo.
      if (uri.scheme.startsWith('http') &&
          RegExp(r'\.(mp4|m4v|webm|mkv|m3u8|mpd)$', caseSensitive: false)
              .hasMatch(uri.path)) {
        return ResolvedVideo(uri);
      }
    }
    return null;
  }

  static Iterable<String> _contentUrls(String source) sync* {
    dynamic data;
    try {
      data = jsonDecode(source);
    } on FormatException {
      return;
    }
    final pending = <dynamic>[data];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (node is List) pending.addAll(node);
      if (node is Map) {
        if (node['contentUrl'] is String) yield node['contentUrl'] as String;
        pending.addAll(node.values);
      }
    }
  }
}

class VideoResolvers {
  VideoResolvers(this.resolvers);

  factory VideoResolvers.open(http.Client client) => VideoResolvers([
        InternetArchiveResolver(client),
        PeerTubeResolver(client),
        OpenPageResolver(client), // siempre el último: es el más genérico
      ]);

  final List<VideoResolver> resolvers;

  Future<ResolvedVideo?> resolve(Uri page) async {
    for (final resolver in resolvers) {
      try {
        final video = await resolver.resolve(page);
        if (video != null) return video;
      } catch (_) {
        // Una fuente caída no impide probar la siguiente.
      }
    }
    return null;
  }
}
```

## Paso 3. Usarlo en el reproductor

En `lib/main.dart`, importa el archivo nuevo:

```dart
import 'video_resolver.dart';
```

En la clase `_LivePlayback`, añade un campo:

```dart
ResolvedVideo? _resolved;
```

En `_open()`, cambia `await player.open(Media(url));` por:

```dart
final resolved = _resolved;
await player.open(resolved == null
    ? Media(url)
    : Media(resolved.uri.toString(), httpHeaders: resolved.headers));
```

En `_diagnoseResponse()`, sustituye el contenido de `if (type.contains('text/html')) { ... }` por:

```dart
_retryTimer?.cancel();
_retryTimer = null;
final video = _resolved == null
    ? await VideoResolvers.open(client).resolve(Uri.parse(url))
    : null;
if (_disposed) return;
if (video != null) {
  _resolved = video;
  onStatus(null);
  unawaited(_open());
} else {
  _unsupported = true;
  onStatus('Esta página no ofrece un vídeo compatible. '
      'Prueba otra opción de la ficha.');
}
```

Así los enlaces directos no pierden tiempo: solo se busca en la página cuando el reproductor ya ha fallado con ella.

Por último, evita que un vídeo resuelto se trate como un directo y se reinicie al acabar. En `_scheduleReconnect()`, la primera línea pasa a ser:

```dart
if (!isLive || _resolved != null || _disposed || _unsupported ||
    _retryTimer != null) {
  return;
}
```

## Paso 4. Usarlo en la revisión de enlaces

Sin este paso, la revisión descartaría esas páginas por ser HTML.

En `lib/link_validator.dart`, importa `video_resolver.dart` y cambia el final de `check()`:

```dart
var kind = await _probe(uri, 0);
if (kind == MediaKind.notMedia) {
  final video = await VideoResolvers.open(client).resolve(uri);
  if (video != null) kind = await _probe(video.uri, 0);
}
return switch (kind) {
  MediaKind.video => MediaLinkVerdict.playable,
  MediaKind.audio || MediaKind.notMedia => MediaLinkVerdict.invalid,
  MediaKind.unknown => MediaLinkVerdict.uncertain,
};
```

La revisión tardará más con listas que tengan muchas páginas web, porque cada una necesita peticiones adicionales.

## Paso 5. Jellyfin (opcional)

1. En Jellyfin, abre **Panel de control → Claves de API** y crea una para Netfelix.
2. Añade a Netfelix una pantalla para guardar la dirección del servidor y la clave.
3. Pon el resolutor el primero de la lista:

```dart
VideoResolvers([
  JellyfinResolver(Uri.parse(servidor), clave),
  InternetArchiveResolver(client),
  PeerTubeResolver(client),
  OpenPageResolver(client),
]);
```

Cuidado con la clave:

- No la escribas en el código ni en la lista: quien reciba el archivo tendría acceso a tu servidor.
- Las preferencias de Netfelix no van cifradas. Para guardarla mejor, usa `flutter_secure_storage`.
- Usa `https` si accedes desde fuera de casa.
- En el paso 4, `_probe` no envía cabeceras. Si vas a revisar enlaces de Jellyfin, pásale también `video.headers`; si no, quedarán «sin confirmar».

## Paso 6. Probarlo

Crea `test/video_resolver_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/video_resolver.dart';

void main() {
  final page = Uri.parse('https://example.org/a/b');

  test('encuentra el vídeo declarado en la página', () {
    final video = OpenPageResolver.find(
        '<video><source src="../v.mp4"></video>', page);
    expect(video?.uri.toString(), 'https://example.org/v.mp4');
  });

  test('una página sin vídeo no devuelve nada', () {
    expect(OpenPageResolver.find('<html>nada</html>', page), isNull);
  });

  test('la clave de Jellyfin no sale de su servidor', () async {
    final jellyfin = JellyfinResolver(Uri.parse('http://nas:8096'), 'clave');
    expect(
        await jellyfin.resolve(Uri.parse('http://otro/web/#/details?id=abc')),
        isNull);
  });
}
```

Y ejecuta:

```powershell
& 'C:\dev\flutter\bin\flutter.bat' test
```

Para probarlo a mano, añade una lista `.w3u` con una página real:

```json
{
  "name": "Prueba",
  "groups": [{
    "name": "Películas abiertas",
    "stations": [{
      "name": "Big Buck Bunny",
      "url": "https://archive.org/details/BigBuckBunny_124"
    }]
  }]
}
```

## Paso 7. Compilar

```powershell
& 'C:\dev\flutter\bin\flutter.bat' build windows --release
```

```powershell
& .\visual-installer\build-installer.ps1
```

## Lista de comprobación

- [ ] Un `.mp4` y un canal `.m3u8` se reproducen igual que antes.
- [ ] Una página de Internet Archive y otra de PeerTube se reproducen.
- [ ] Al terminar un vídeo resuelto, no vuelve a empezar.
- [ ] Una página sin vídeo muestra el aviso y no reintenta sin parar.
- [x] La revisión de enlaces conserva las páginas compatibles (prueba automatizada).

## Qué está comprobado

- El código del paso 2 se probó aparte el 30/12/2026. PeerTube devolvió un vídeo accesible. Internet Archive devolvió la dirección, pero su servidor de descargas no respondió en ese momento.
- La lectura de etiquetas y la dirección de Jellyfin se probaron con ejemplos, sin un servidor Jellyfin real.
- Los pasos 2, 3 y 4 se han aplicado en Netfelix. Las pruebas automatizadas del resolutor y la revisión pasan; Windows y Android TV compilan. La reproducción manual de las páginas de ejemplo en ambos dispositivos sigue pendiente.
- El enlace de Vidara compartido por el usuario devolvió un manifiesto HLS válido en una prueba de red. El resolutor específico tiene una prueba automatizada; falta confirmar la reproducción visual dentro de Netfelix.
- Netfelix permite añadir un dominio o un enlace de ejemplo. Con el enlace prueba los resolutores disponibles al guardarlo; al abrir cada vídeo vuelve a probarlos automáticamente. Las páginas con protocolos todavía desconocidos requieren un resolutor nuevo.
- El enlace de StreamRuby compartido por el usuario declara una URL HLS en JWPlayer. El servidor exige un User-Agent de navegador para el HLS: sin él devuelve 403. La página, el manifiesto principal, la variante y un fragmento respondieron correctamente con ese encabezado. Netfelix resuelve la página antes de abrirla y envía el User-Agent y Referer al reproductor; falta comprobar la reproducción visual dentro de la app.
- Jellyfin conserva únicamente el resolutor opcional. Falta configurar de forma segura el servidor y la clave antes de usarlo desde la interfaz.
