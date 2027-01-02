# Netfelix

Aplicación Flutter para importar, sincronizar y reproducir listas M3U y W3U. Incluye Windows y Android TV. El instalador visual está en `dist/Netfelix-Instalador-Netsy-0.1.0.exe` y la APK en `dist/Netfelix-AndroidTV-0.1.0.apk`; ambos se publican en las releases del repositorio.

## Funciones

- Fuentes iniciales: TDTChannels TV, ChukyHood Deportes y Chuky Cine. Se pueden añadir y quitar listas por URL.
- Importación de M3U (`#EXTINF`, grupo, logo) desde URL o archivo local, y W3U (grupos y estaciones JSON). Los archivos M3U se copian al almacenamiento de Netfelix para que sigan disponibles al mover el original.
- Los archivos `.db` con estructura de catálogo JSON se abren por secciones. Al elegir un enlace, Netfelix detecta si contiene otra lista, un vídeo o una página web. Los enlaces que vuelven a un catálogo abierto se detienen para evitar bucles. Los catálogos se navegan sin pasar sus enlaces por la validación de vídeos.
- Sincronización manual, búsqueda y copia local de la última lista descargada.
- Reproducción integrada con `media_kit`. La disponibilidad de cada entrada depende de su servidor.
- Si un enlace abre una página de Internet Archive, PeerTube, Vidara, StreamRuby o una página HTML que declara un vídeo directo, Netfelix resuelve la dirección al reproducir. Si la página no publica un vídeo compatible, muestra una explicación y permite probar otra opción.
- Al añadir una lista se comprueban todos sus enlaces en segundo plano. En HLS se sigue la lista hasta un fragmento real y se busca una pista de vídeo. Las páginas HTML con vídeo declarado se comprueban; se descartan las que no tienen vídeo compatible, el audio puro y los enlaces inexistentes. Los fallos temporales, los directos cortados y los flujos cifrados quedan sin confirmar. La revisión muestra progreso, se puede detener y también iniciar manualmente en fuentes ya guardadas. Netfelix debe permanecer abierto hasta que termine.
- Reconexión automática de canales en directo cuando el servidor cierra el flujo.
- Vista previa de cada canal y acceso para ver o copiar la URL de la lista y del canal.
- Al iniciar se abre «Todas las listas»: une el contenido de todas las fuentes, sin repetirlo, en TV, Películas y Series con sus categorías. La búsqueda recorre siempre todas las listas. Los catálogos `.db` quedan fuera porque se navegan por secciones.
- Los canales con el mismo nombre se unen en una ficha y todos sus enlaces aparecen como opciones numeradas. Se ignoran mayúsculas, tildes y etiquetas de calidad como HD o FHD. «Unir canales de varias listas» crea una lista única que conserva los enlaces de todas las listas elegidas, empezando por la preferida.
- Las películas W3U agrupan sus opciones en una ficha con póster, reproducción principal y menú de alternativas; las miniaturas declaradas por fuentes y canales se muestran cuando existen.
- Las fichas usan un diseño horizontal con imagen grande, título y datos en la zona inferior y acción principal a la derecha. Se organizan en un mosaico que adapta el número de columnas al ancho disponible.
- Navegación con Inicio, TV, Películas, Series y Favoritos. Las categorías temáticas se deducen del grupo declarado por la fuente y, cuando falta, del nombre. «País» despliega todos los países, y cada uno reúne sus canales tengan o no tema. El contenido para adultos va en «XXX». Cada ficha permite corregir y guardar su sección, categoría y país.
- «Exportar etiquetas de canales» guarda `netfelix-canales.csv`, sin URL ni credenciales, para editar en Excel las columnas Sección, Categoría y País; «Importar etiquetas de canales» aplica los cambios. La columna ID identifica cada canal y no debe modificarse. Se pueden crear categorías nuevas. Las películas no se incluyen.
- En un televisor, un marco amarillo señala el elemento elegido con el mando. El reproductor tiene «Pantalla completa» (OK pausa o continúa, Atrás sale) y «Configuración» permite cambiar el tamaño de la interfaz del 50 al 130 %; en televisores empieza al 70 %.
- La unión de todas las listas se guarda y solo se rehace cuando cambia alguna.
- En «Configuración» se activa el control parental. Con él, los canales XXX no aparecen en el inicio, las listas, la búsqueda ni los favoritos, y su categoría pide la contraseña cada vez que se entra. Desactivarlo también la pide. La contraseña no se puede recuperar. No cubre los catálogos `.db`, que no están clasificados.
- Si el servidor responde que un vídeo ya no existe (404 o 410), o la página no ofrece un vídeo compatible, el reproductor permite eliminar ese enlace de las listas.
- La hora de la cabecera usa el reloj del equipo. No se muestran programas, horarios ni barras de progreso sin una guía EPG asociada a los canales.
- Al abrir o previsualizar un vídeo, Netfelix guarda el idioma de las pistas de audio si está declarado y lo muestra en la ficha. Cuando falta, el reproductor ofrece «Analizar idioma»: captura una muestra corta y usa un modelo local multilingüe descargado bajo demanda. El resultado se marca como estimado y puede fallar si hay silencio o música.
- La columna de listas permite desplazarse con una barra visible hasta la última fuente.
- El menú de importación y exportación guarda un archivo `netfelix-listas.json` con nombres, URL y miniaturas de las fuentes. Las colecciones locales incluyen sus canales seleccionados. La importación añade solo las URL nuevas y conserva las fuentes actuales. No se exportan los favoritos ni la caché completa de las listas remotas. Las URL pueden contener credenciales, por lo que el archivo debe guardarse de forma privada.

## Compilar Windows

Requiere Flutter y Visual Studio con herramientas de C++. El proyecto se compiló con Flutter 3.50.4 y Visual Studio Build Tools 2019. En este equipo se usó `C:\dev\flutter` y una ruta de compilación sin acentos: `C:\dev\netfelix-documents`, un enlace al proyecto en Documentos.

```powershell
& 'C:\dev\flutter\bin\flutter.bat' pub get
& 'C:\dev\flutter\bin\flutter.bat' test test\playlist_parser_test.dart
& 'C:\dev\flutter\bin\flutter.bat' build windows --release
& "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe" installer\netfelix.iss
& .\visual-installer\build-installer.ps1
```

El instalador visual usa Tauri y Rust. Muestra una interfaz propia con Netsy, permite elegir la carpeta y ejecuta el instalador base en silencio para conservar la desinstalación normal de Windows. La instalación predeterminada es para el usuario actual en `%LOCALAPPDATA%\Programs\Netfelix` y no requiere administrador.

## Android TV

Si la ruta del usuario tiene acentos, define antes `$env:PUB_CACHE = 'C:\dev\pub-cache'`, porque las herramientas de Android no los admiten. La APK para Android TV se genera con `flutter build apk --release --target-platform android-arm,android-arm64`. Una sola APK sirve para sistemas de 32 y 64 bits (ARM) con Android 7.0 o superior; muchos televisores usan un sistema de 32 bits aunque su procesador sea de 64. Requiere el SDK de Android, NDK y Java 17. El lanzador incluye la categoría Android TV y la app admite listas HTTP. La APK de prueba está firmada con la clave de depuración de este equipo.

## Páginas de vídeo abiertas

El resolutor de `lib/video_resolver.dart` consulta la API pública de Internet Archive y PeerTube, la API usada por el reproductor de Vidara, o las etiquetas estándar `<video>`, `og:video`, `contentUrl` y la configuración `sources.file` de JWPlayer en una página HTML. El enlace directo se obtiene al reproducir y no se conserva, ya que puede caducar. La revisión de enlaces usa el mismo resolutor y puede tardar más con listas de páginas web. La clase opcional para Jellyfin está disponible, pero no se usa hasta configurar un servidor y una clave de forma segura.

En «Servidores de vídeo» se puede añadir un dominio que use el mismo formato de Vidara (`/e/ID` y `/api/stream`), incluso desde el reproductor al encontrar un enlace nuevo. El dominio se guarda en la instalación y se vuelve a intentar reproducir el vídeo. Los servidores con otro protocolo necesitan un resolutor propio.
