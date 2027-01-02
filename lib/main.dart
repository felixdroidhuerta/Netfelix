import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart' show compute;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'library_cards.dart';
import 'link_validator.dart';
import 'parental_control.dart';
import 'playlist_repository.dart';
import 'playlist_cache.dart';
import 'playlist_parser.dart';
import 'library_taxonomy.dart';
import 'source_transfer.dart';
import 'audio_languages.dart';
import 'audio_language_detector.dart';
import 'channel_countries.dart';
import 'channel_labels.dart';
import 'combined_channels.dart';
import 'combined_channels_page.dart';
import 'fullscreen_video.dart';
import 'tv_interface.dart';
import 'video_resolver.dart';
import 'local_hls.dart';
import 'video_server_registry.dart';
import 'video_server_settings.dart';
import 'unified_library.dart';

(List<MediaEntry>, String) parseLocalM3u((String, Uri) input) => (
      PlaylistParser.parseM3u(input.$1, input.$2),
      PlaylistParser.sourceLogo(input.$1, input.$2)
    );

class Netsy extends StatefulWidget {
  const Netsy(this.row, {super.key});
  final int row;
  @override
  State<Netsy> createState() => _NetsyState();
}

class _NetsyState extends State<Netsy> with SingleTickerProviderStateMixin {
  late final AnimationController clock = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2400))
    ..repeat();
  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
      dimension: 150,
      child: AnimatedBuilder(
          animation: clock,
          child: Image.asset('assets/netsy-sheet.png', fit: BoxFit.fill),
          builder: (context, child) {
            final tick = MediaQuery.disableAnimationsOf(context)
                ? 0
                : (clock.value * 24).floor() % 24;
            final i = switch (widget.row) {
              1 => tick % 4,
              2 => const [0, 1, 2, 2, 3, 3][tick % 6],
              _ => const [0, 1, 2, 1, 2, 1, 0, 3][tick ~/ 3]
            };
            return Transform.translate(
                offset: Offset(
                    0, widget.row == 2 ? const <double>[0, -8, -20, 0][i] : 0),
                child: ClipRect(
                    child: OverflowBox(
                        minWidth: 600,
                        maxWidth: 600,
                        minHeight: 450,
                        maxHeight: 450,
                        alignment: Alignment(i * 2 / 3 - 1, widget.row - 1.0),
                        child: child)));
          }));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  try {
    final support = await getApplicationSupportDirectory();
    PlaylistCache.directory =
        Directory('${support.path}${Platform.pathSeparator}listas');
  } catch (_) {
    // Sin carpeta de datos, las listas se guardan en las preferencias.
  }
  await UiScale.load();
  runApp(const NetfelixApp());
}

class NetfelixApp extends StatelessWidget {
  const NetfelixApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Netfelix',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorSchemeSeed: const Color(0xffd83336),
            scaffoldBackgroundColor: const Color(0xff141517)),
        builder: (context, child) => TvInterface(child: child!),
        home: const LibraryPage(),
      );
}

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  static const _favoritesKey = 'favorites.v1';
  static const _themesKey = 'themes.v1';
  static const _sectionsKey = 'sections.v1';
  static const _labelsKey = 'labels.v1';
  static const _countryTile = 'País';
  final _repository = PlaylistRepository(http.Client());
  final _search = TextEditingController();
  final _sourcesScroll = ScrollController();
  final _categoriesScroll = ScrollController();
  final _sectionCache = <LibraryCard, LibrarySection>{};
  final _themeCache = <LibraryCard, String>{};
  final _countryCache = <LibraryCard, String>{};
  List<PlaylistSource> _sources = [];
  List<MediaEntry> _entries = [];
  List<LibraryCard> _cards = [];
  List<LibraryCard> _unified = [];
  final _favoriteCache = <LibraryCard, bool>{};
  final _downloadAttempts = <String>{};
  bool _showAll = true;
  bool _unifying = false;
  bool _unifyAgain = false;
  Set<String> _favorites = {};
  Map<String, String> _themeOverrides = {};
  Map<String, String> _sectionOverrides = {};
  Map<String, ChannelLabel> _labels = {};
  Map<String, AudioLanguageInfo> _audioLanguages = {};
  LibrarySection _section = LibrarySection.home;
  String? _theme;
  String? _country;
  bool _countriesOpen = false;
  ParentalControl _parental = ParentalControl.off;

  /// Contraseña aceptada; vale hasta que se sale de la categoría XXX.
  bool _adultUnlocked = false;
  Timer? _clockTimer;
  int _selected = 0;
  bool _busy = false;
  String? _message;
  ValidationProgress? _validationProgress;
  String? _validationSourceName;
  String? _validationSummary;
  bool _cancelValidation = false;
  Future<void> _validationQueue = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final audioLanguages = await AudioLanguageStore().loadAll();
    final parental = await ParentalControl.load();
    if (mounted) {
      setState(() {
        _parental = parental;
        _favorites = prefs.getStringList(_favoritesKey)?.toSet() ?? {};
        _themeOverrides = _savedOverrides(prefs.getString(_themesKey));
        _sectionOverrides = _savedOverrides(prefs.getString(_sectionsKey));
        _labels = _savedLabels(prefs.getString(_labelsKey));
        _audioLanguages = audioLanguages;
      });
    }
    var sources = await _repository.loadSources();
    if (sources.isEmpty) {
      sources = const [
        PlaylistSource(
            name: 'TDTChannels TV',
            url: 'https://www.tdtchannels.com/lists/tv.w3u'),
        PlaylistSource(
            name: 'ChukyHood Deportes',
            url:
                'https://raw.githubusercontent.com/Chukymlapla/Deport/refs/heads/main/Deport'),
        PlaylistSource(
            name: 'Chuky Cine',
            url:
                'https://raw.githubusercontent.com/Chukymlapla/Cinexin/refs/heads/main/Cinexin'),
      ];
      await _repository.saveSources(sources);
    }
    if (!mounted) return;
    setState(() => _sources = sources);
    await _unify();
  }

  Map<String, ChannelLabel> _savedLabels(String? value) {
    if (value == null) return {};
    try {
      return {
        for (final item in (jsonDecode(value) as Map<String, dynamic>).entries)
          if (ChannelLabel.fromJson(item.value) case final label?)
            item.key: label
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveLabels() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _labelsKey,
        jsonEncode({
          for (final item in _labels.entries) item.key: item.value.toJson()
        }));
  }

  Map<String, String> _savedOverrides(String? value) {
    if (value == null) return {};
    try {
      return Map<String, String>.from(jsonDecode(value) as Map);
    } catch (_) {
      return {};
    }
  }

  void _clearCardCaches() {
    _sectionCache.clear();
    _themeCache.clear();
    _countryCache.clear();
    _favoriteCache.clear();
  }

  /// Rehace la vista de todas las listas. Si se pide mientras se está
  /// calculando, se repite al terminar para recoger los últimos cambios.
  Future<void> _unify() async {
    if (!mounted) return;
    if (_unifying) {
      _unifyAgain = true;
      return;
    }
    setState(() => _unifying = true);
    try {
      do {
        _unifyAgain = false;
        final sources = _sources.where((item) => !item.isCatalog).toList();
        final file = PlaylistCache.unified;
        final signature =
            file == null ? '' : await _repository.signature(sources);
        // Si las listas no han cambiado, vale la unión ya guardada.
        final saved = file == null || _unified.isNotEmpty
            ? null
            : await UnifiedLibrary.restore(
                file, signature, await _repository.hiddenOf(sources));
        if (!mounted) return;
        if (saved != null) {
          setState(() {
            _clearCardCaches();
            _unified = saved;
          });
          final pending = <PlaylistSource>[
            for (final source in sources)
              if (!PlaylistRepository.isLocalSource(source.url) &&
                  await PlaylistCache.stamp(source.url) == '-' &&
                  _downloadAttempts.add(source.url))
                source
          ];
          if (pending.isNotEmpty && await _syncSources(pending) > 0) {
            _unifyAgain = true;
          }
          continue;
        }
        final cached = <CachedPlaylist>[];
        final missing = <PlaylistSource>[];
        for (final source in sources) {
          final raw = await _repository.loadRaw(source);
          if (raw != null) {
            cached.add(raw);
          } else if (!PlaylistRepository.isLocalSource(source.url) &&
              _downloadAttempts.add(source.url)) {
            missing.add(source);
          }
        }
        final cards = await UnifiedLibrary.load(cached,
            snapshot: file, signature: signature);
        if (!mounted) return;
        setState(() {
          _clearCardCaches();
          _unified = cards;
        });
        if (missing.isNotEmpty) {
          if (await _syncSources(missing) > 0) _unifyAgain = true;
        }
      } while (_unifyAgain && mounted);
    } catch (error) {
      if (mounted) {
        setState(() => _message = 'No se pudieron unir las listas: $error');
      }
    } finally {
      if (mounted) setState(() => _unifying = false);
    }
  }

  /// Devuelve cuántas listas se han descargado.
  Future<int> _syncSources(List<PlaylistSource> sources) async {
    final failed = <String>[];
    var synced = 0;
    for (final source in sources) {
      if (!mounted) return synced;
      if (!_sources.any((item) => item.url == source.url)) continue;
      try {
        await _repository.sync(source.url);
        synced++;
      } catch (_) {
        failed.add(source.name);
      }
    }
    if (mounted && failed.isNotEmpty) {
      setState(
          () => _message = 'No se pudieron sincronizar: ${failed.join(', ')}.');
    }
    return synced;
  }

  Future<void> _syncAll() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    await _syncSources(_sources
        .where((source) =>
            !source.isCatalog && !PlaylistRepository.isLocalSource(source.url))
        .toList());
    if (mounted) setState(() => _busy = false);
    await _unify();
  }

  void _selectAll() => setState(() {
        _showAll = true;
        _theme = null;
        _country = null;
        _message = null;
      });

  List<LibraryCard> _cardsFor(
          PlaylistSource source, List<MediaEntry> entries) =>
      buildLibraryCards(entries,
          groupW3uOptions: source.isW3u,
          sourceName: source.name,
          onlyChannels: PlaylistRepository.isLocalCollection(source.url));

  Future<List<MediaEntry>?> _select(int index,
      {bool refresh = false,
      bool includeInvalid = false,
      bool saveCache = true}) async {
    if (index < 0 || index >= _sources.length) return null;
    if (_sources[index].isCatalog) {
      if (mounted) {
        setState(() {
          _showAll = false;
          _selected = index;
          _entries = [];
          _cards = [];
          _theme = null;
          _country = null;
        });
        Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => CatalogBrowserPage(source: _sources[index])));
      }
      return null;
    }
    setState(() {
      _showAll = false;
      _selected = index;
      _busy = true;
      _message = null;
      _entries = [];
      _cards = [];
      _clearCardCaches();
      _theme = null;
      _country = null;
    });
    final source = _sources[index];
    try {
      var entries =
          refresh ? <MediaEntry>[] : await _repository.loadCached(source.url);
      if (entries.isEmpty && !PlaylistRepository.isLocalSource(source.url)) {
        final synced = await _repository.sync(source.url,
            includeInvalid: includeInvalid, saveCache: saveCache);
        entries = synced.entries;
        if (synced.sourceLogo.isNotEmpty &&
            source.logo.isEmpty &&
            mounted &&
            index < _sources.length &&
            _sources[index].url == source.url) {
          final updated = [..._sources];
          updated[index] = PlaylistSource(
              name: source.name, url: source.url, logo: synced.sourceLogo);
          await _repository.saveSources(updated);
          if (mounted) setState(() => _sources = updated);
        }
      }
      if (mounted && _selected == index) {
        setState(() {
          _entries = entries;
          _clearCardCaches();
          _cards = _cardsFor(source, entries);
        });
      }
      return entries;
    } catch (error) {
      if (mounted && _selected == index) setState(() => _message = '$error');
      return null;
    } finally {
      if (mounted && _selected == index) setState(() => _busy = false);
    }
  }

  Future<void> _addSource() async {
    final name = TextEditingController();
    final url = TextEditingController();
    final logo = TextEditingController();
    final added = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Añadir lista o catálogo'),
        content: SizedBox(
            width: 440,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Nombre')),
              TextField(
                  controller: url,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                      labelText: 'URL M3U, W3U o catálogo .db')),
              TextField(
                  controller: logo,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                      labelText: 'Miniatura de la lista (URL opcional)')),
            ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar')),
          TextButton.icon(
              onPressed: () => Navigator.pop(context, 'file'),
              icon: const Icon(Icons.folder_open),
              label: const Text('Elegir archivo M3U o M3U8')),
          FilledButton(
              onPressed: () {
                final uri = Uri.tryParse(url.text.trim());
                final logoUri = Uri.tryParse(logo.text.trim());
                if (name.text.trim().isEmpty ||
                    uri == null ||
                    !uri.hasAuthority ||
                    !['http', 'https'].contains(uri.scheme) ||
                    (logo.text.trim().isNotEmpty &&
                        (logoUri == null ||
                            !logoUri.hasAuthority ||
                            !['http', 'https'].contains(logoUri.scheme)))) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text(
                          'Escribe un nombre y URL HTTP o HTTPS válidas.')));
                  return;
                }
                Navigator.pop(context, 'url');
              },
              child: const Text('Añadir'))
        ],
      ),
    );
    if (added == 'url') {
      final source = PlaylistSource(
          name: name.text.trim(), url: url.text.trim(), logo: logo.text.trim());
      final next = [
        ..._sources,
        source,
      ];
      await _repository.saveSources(next);
      setState(() => _sources = next);
      final entries =
          await _select(next.length - 1, refresh: true, includeInvalid: true);
      unawaited(_unify());
      if (entries != null && entries.isNotEmpty) {
        _enqueueValidation(source, entries);
      }
    } else if (added == 'file') {
      await _importM3uFile(name.text.trim());
    }
    name.dispose();
    url.dispose();
    logo.dispose();
  }

  Future<void> _importM3uFile(String preferredName) async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Elegir lista M3U',
        type: FileType.custom,
        allowedExtensions: const ['m3u', 'm3u8'],
      );
      if (file == null || !mounted) return;
      const maxBytes = 10 * 1024 * 1024;
      final length = await file.length();
      if (length != null && length > maxBytes) {
        throw const FormatException('El archivo supera el límite de 10 MB.');
      }
      final bytes = <int>[];
      await for (final chunk in file.readAsByteStream()) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) {
          throw const FormatException('El archivo supera el límite de 10 MB.');
        }
      }
      final body = utf8.decode(bytes, allowMalformed: true);
      if (body.contains('#EXT-X-')) {
        throw const FormatException(
            'El archivo es un vídeo HLS, no una lista de canales M3U.');
      }
      final base =
          Uri.parse('file:///netfelix/${Uri.encodeComponent(file.name)}');
      final (entries, logo) = await compute(parseLocalM3u, (body, base));
      if (entries.isEmpty) {
        throw const FormatException(
            'No se encontraron enlaces HTTP o HTTPS en el archivo.');
      }
      final name = preferredName.isNotEmpty
          ? preferredName
          : file.name
              .replaceFirst(RegExp(r'\.m3u8?$', caseSensitive: false), '');
      final sourceUrl = await _repository.createLocalPlaylist(entries);
      final source = PlaylistSource(name: name, url: sourceUrl, logo: logo);
      final next = [..._sources, source];
      await _repository.saveSources(next);
      if (!mounted) return;
      setState(() => _sources = next);
      await _select(next.length - 1);
      unawaited(_unify());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Row(children: [
        const SizedBox.square(dimension: 64, child: FittedBox(child: Netsy(2))),
        Expanded(child: Text('$name · ${entries.length} entradas importadas'))
      ])));
      _enqueueValidation(source, entries);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('No se pudo importar el archivo M3U: $error'),
        ));
      }
    }
  }

  Future<void> _exportSources() async {
    if (_sources.isEmpty) return;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Exportar listas'),
        content: Text(
            'Se guardarán ${_sources.length} listas con sus nombres, URL y miniaturas. '
            'Las listas y colecciones locales incluirán sus canales. '
            'Si alguna URL incluye usuario o contraseña, también aparecerán en el archivo. '
            'Guárdalo en un lugar privado.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Elegir archivo')),
        ],
      ),
    );
    if (proceed != true || !mounted) return;
    try {
      final collections = <String, List<MediaEntry>>{};
      for (final source in _sources) {
        if (PlaylistRepository.isLocalSource(source.url)) {
          collections[source.url] = await _repository.loadCached(source.url);
        }
      }
      final bytes = Uint8List.fromList(utf8
          .encode(SourceTransfer.export(_sources, collections: collections)));
      final saved = await FilePicker.saveFile(
        fileName: SourceTransfer.fileName,
        bytes: bytes,
        mimeType: 'application/json',
        dialogTitle: 'Guardar listas de Netfelix',
      );
      if (saved != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${_sources.length} listas exportadas.'),
        ));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('No se pudieron exportar las listas: $error'),
        ));
      }
    }
  }

  Future<void> _importSources() async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Importar listas de Netfelix',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (file == null || !mounted) return;
      final length = await file.length();
      if (length != null && length > SourceTransfer.maxBytes) {
        throw const FormatException('El archivo supera el límite de 20 MB.');
      }
      final bytes = <int>[];
      await for (final chunk in file.readAsByteStream()) {
        bytes.addAll(chunk);
        if (bytes.length > SourceTransfer.maxBytes) {
          throw const FormatException('El archivo supera el límite de 20 MB.');
        }
      }
      final body = utf8.decode(bytes);
      final result = SourceTransfer.parseAndMerge(body, _sources);
      if (!mounted) return;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Importar listas'),
          content: Text('${result.added} fuentes nuevas · '
              '${result.duplicates} ya existentes. '
              'Tus listas actuales se conservarán. Las colecciones locales incluyen sus canales.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar')),
            FilledButton(
              onPressed:
                  result.added == 0 ? null : () => Navigator.pop(context, true),
              child: const Text('Importar'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
      for (final collection in result.collections.entries) {
        await _repository.saveLocalEntries(collection.key, collection.value);
      }
      await _repository.saveSources(result.sources);
      if (!mounted) return;
      setState(() => _sources = result.sources);
      unawaited(_unify());
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${result.added} listas importadas.'),
      ));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('No se pudieron importar las listas: $error'),
        ));
      }
    }
  }

  void _enqueueValidation(PlaylistSource source, List<MediaEntry> entries) {
    _validationQueue =
        _validationQueue.then((_) => _validateSource(source, entries));
  }

  Future<void> _validateSource(
      PlaylistSource source, List<MediaEntry> entries) async {
    if (!mounted || !_sources.any((item) => item.url == source.url)) return;
    _cancelValidation = false;
    setState(() {
      _validationSourceName = source.name;
      _validationSummary = null;
      _validationProgress = ValidationProgress(
          checked: 0,
          total: entries.length,
          playable: 0,
          invalid: 0,
          uncertain: 0);
    });
    final client = http.Client();
    try {
      final extraVidaraHosts = await VideoServerRegistry.load();
      final result =
          await LinkValidator(client, extraVidaraHosts: extraVidaraHosts)
              .validateAll(
        entries,
        onProgress: (progress) {
          if (mounted) setState(() => _validationProgress = progress);
        },
        shouldCancel: () =>
            !mounted ||
            _cancelValidation ||
            !_sources.any((item) => item.url == source.url),
      );
      if (!mounted) return;
      if (result.cancelled) {
        setState(() => _validationSummary =
            'Revisión detenida: se conserva la versión guardada de la lista.');
        if (_sources.isNotEmpty && _sources[_selected].url == source.url) {
          final cached = await _repository.loadCached(source.url);
          if (cached.isNotEmpty && mounted) {
            setState(() {
              _entries = cached;
              _clearCardCaches();
              _cards = _cardsFor(source, cached);
            });
          }
        }
        return;
      }
      if (!_sources.any((item) => item.url == source.url)) return;
      await _repository.saveValidated(
          source.url, result.kept, result.invalidUrls);
      if (!mounted) return;
      final selectedUrl = _sources.isEmpty ? '' : _sources[_selected].url;
      setState(() {
        if (selectedUrl == source.url) {
          _entries = result.kept;
          _clearCardCaches();
          _cards = _cardsFor(source, result.kept);
        }
        _validationSummary = '${result.progress.playable} vídeos detectados · '
            '${result.progress.invalid} enlaces descartados · '
            '${result.progress.uncertain} sin confirmar conservados.';
      });
      unawaited(_unify());
    } catch (error) {
      if (mounted) {
        setState(() =>
            _validationSummary = 'No se pudo completar la revisión: $error');
      }
    } finally {
      client.close();
      if (mounted) setState(() => _validationProgress = null);
    }
  }

  Future<void> _recheckCurrentSource() async {
    if (_sources.isEmpty || _busy || _validationProgress != null) return;
    final index = _selected;
    final source = _sources[index];
    if (PlaylistRepository.isLocalCollection(source.url)) return;
    if (PlaylistRepository.isLocalSource(source.url)) {
      final entries = await _repository.loadCached(source.url);
      if (entries.isNotEmpty) _enqueueValidation(source, entries);
      return;
    }
    final entries = await _select(index,
        refresh: true, includeInvalid: true, saveCache: false);
    if (entries != null && entries.isNotEmpty) {
      _enqueueValidation(source, entries);
    }
  }

  Future<void> _removeSource() async {
    if (_sources.isEmpty) return;
    final source = _sources[_selected];
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text('Quitar ${source.name}'),
              content:
                  const Text('Se eliminará esta fuente y su copia guardada.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Quitar'))
              ],
            ));
    if (confirmed != true) return;
    final next = [..._sources]..removeAt(_selected);
    await _repository.saveSources(next);
    await _repository.removeCache(source.url);
    setState(() {
      _sources = next;
      _entries = [];
      _cards = [];
      _selected = next.isEmpty ? 0 : _selected.clamp(0, next.length - 1);
    });
    _selectAll();
    await _unify();
  }

  Future<void> _showSourceUrl() async {
    if (_sources.isEmpty) return;
    final source = _sources[_selected];
    if (PlaylistRepository.isLocalSource(source.url)) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(source.name),
          content: const Text('Esta lista está guardada en Netfelix. '
              'No depende de una URL de lista remota.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cerrar'),
            )
          ],
        ),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('URL de ${source.name}'),
        content: SizedBox(width: 560, child: SelectableText(source.url)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cerrar')),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: source.url));
              if (context.mounted) Navigator.pop(context);
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copiar URL'),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshAudioLanguages() async {
    final saved = await AudioLanguageStore().loadAll();
    if (mounted) setState(() => _audioLanguages = saved);
  }

  Future<void> _openEntry(MediaEntry entry) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) =>
                PlayerPage(entry: entry, onRemove: () => _removeVideo(entry))));
    await _refreshAudioLanguages();
  }

  Future<void> _previewEntry(MediaEntry entry) async {
    await showDialog<void>(
        context: context,
        builder: (_) =>
            PreviewDialog(entry: entry, onRemove: () => _removeVideo(entry)));
    await _refreshAudioLanguages();
  }

  Future<void> _createCombinedList() async {
    final result = await Navigator.push<CombinedSelection>(
      context,
      MaterialPageRoute(
        builder: (_) => CombinedChannelsPage(
          sources: _sources,
          repository: _repository,
          hideAdult: _parental.enabled,
          preferredUrl: _sources.isEmpty ? '' : _sources[_selected].url,
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final url = await _repository.createLocalCollection(result.entries);
      final source = PlaylistSource(
        name: result.name,
        url: url,
        logo: result.entries
            .firstWhere(
              (entry) => entry.logo.isNotEmpty,
              orElse: () => result.entries.first,
            )
            .logo,
      );
      final updated = [..._sources, source];
      await _repository.saveSources(updated);
      if (!mounted) return;
      setState(() => _sources = updated);
      await _select(updated.length - 1);
      unawaited(_unify());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              '${result.channelCount} canales guardados en ${result.name}, '
              'con ${result.entries.length} enlaces.'),
        ));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('No se pudo crear la lista: $error'),
        ));
      }
    }
  }

  Future<void> _removeCard(LibraryCard card) async {
    if (_sources.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Quitar ${card.title}'),
        content: Text('Se quitará de esta lista en Netfelix'
            '${card.options.length > 1 ? ', con sus ${card.options.length} enlaces' : ''}. '
            '${card.parts.isEmpty ? 'Las demás listas conservarán el canal.' : 'Desaparecerá de todas las listas que lo incluyen.'}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Quitar canal'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final parts =
        card.parts.isEmpty ? [CardPart(_sources[_selected], card)] : card.parts;
    final removed = <String, Set<String>>{};
    for (final part in parts) {
      removed
          .putIfAbsent(part.source.url, () => {})
          .addAll(part.card.options.map((option) => option.url));
    }
    await _applyRemoval(removed);
  }

  /// Quita un enlace de todas las listas que lo contienen.
  Future<void> _removeVideo(MediaEntry entry) async {
    final removed = <String, Set<String>>{};
    var left = 0;
    for (final card in _unified) {
      if (card.options.every((option) => option.url != entry.url)) continue;
      left = card.options.length - 1;
      for (final part in card.parts) {
        if (part.card.options.any((option) => option.url == entry.url)) {
          removed.putIfAbsent(part.source.url, () => {}).add(entry.url);
        }
      }
    }
    if (!_showAll && _entries.any((item) => item.url == entry.url)) {
      removed.putIfAbsent(_sources[_selected].url, () => {}).add(entry.url);
    }
    if (removed.isEmpty) return;
    await _applyRemoval(removed);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(left > 0
          ? 'Vídeo eliminado. Quedan $left opciones en la ficha.'
          : 'Vídeo eliminado.'),
    ));
  }

  /// [removed] indica las URL que se ocultan en cada lista.
  Future<void> _applyRemoval(Map<String, Set<String>> removed) async {
    final all = {for (final urls in removed.values) ...urls};
    setState(() {
      for (final card in _unified) {
        if (!card.options.any((option) => all.contains(option.url))) continue;
        for (final part in card.parts) {
          final urls = removed[part.source.url];
          if (urls != null) {
            part.card.options.removeWhere((item) => urls.contains(item.url));
          }
        }
        // Otra lista puede seguir teniendo el mismo enlace.
        final kept = {
          for (final part in card.parts)
            for (final option in part.card.options) option.url
        };
        card.options.removeWhere((option) => !kept.contains(option.url));
      }
      _unified = _unified.where((card) => card.options.isNotEmpty).toList();
      _clearCardCaches();
    });
    for (final item in removed.entries) {
      await _repository.hideEntries(item.key, item.value);
    }
    if (!mounted) return;
    if (_sources.isNotEmpty) {
      final urls = removed[_sources[_selected].url];
      if (urls != null) {
        setState(() {
          _entries =
              _entries.where((entry) => !urls.contains(entry.url)).toList();
          _clearCardCaches();
          _cards = _cardsFor(_sources[_selected], _entries);
        });
      }
    }
    if (_unifying) await _unify();
  }

  Widget _buildLibraryCard(LibraryCard card) {
    final menuOptions = card.menuOptions;
    final section = _sectionOf(card);
    final favorite = _isFavorite(card);
    final languageLabels = <String>{};
    for (final option in card.options) {
      final label = _audioLanguages[option.url]?.label;
      if (label != null) languageLabels.add(label);
    }
    final language = languageLabels.join(' · ');
    final subtitle = [
      if (language.isNotEmpty) language,
      if (card.subtitle.isNotEmpty) card.subtitle
    ].join(' · ');
    return _HeroCard(
      title: card.title,
      subtitle: subtitle,
      image: card.poster,
      badge: card.grouped || card.options.length > 1
          ? '${card.options.length} opciones'
          : section == LibrarySection.tv
              ? 'TV'
              : section == LibrarySection.series
                  ? 'SERIE'
                  : 'PELÍCULA',
      actionIcon: Icons.play_arrow_rounded,
      actionLabel: 'Reproducir',
      onAction: () => _openEntry(card.primary),
      topActions: [
        IconButton(
          tooltip: favorite ? 'Quitar de favoritos' : 'Añadir a favoritos',
          onPressed: () => _toggleFavorite(card),
          icon: Icon(favorite ? Icons.star_rounded : Icons.star_border_rounded),
        ),
        IconButton(
          tooltip: 'Cambiar clasificación',
          onPressed: () => _classifyCard(card),
          icon: const Icon(Icons.category_outlined),
        ),
        if (menuOptions.isNotEmpty)
          PopupMenuButton<MediaEntry>(
            tooltip: 'Reproducir otra opción',
            icon: const Icon(Icons.more_horiz),
            onSelected: _openEntry,
            itemBuilder: (_) => [
              for (final (option, label) in menuOptions)
                PopupMenuItem(value: option, child: Text(label)),
            ],
          ),
        IconButton(
          tooltip: 'Vista previa',
          onPressed: () => _previewEntry(card.primary),
          icon: const Icon(Icons.preview_outlined),
        ),
        IconButton(
          tooltip: 'Quitar canal de esta lista',
          onPressed: () => _removeCard(card),
          icon: const Icon(Icons.remove_circle_outline),
        ),
      ],
    );
  }

  static String _favoriteKey(String url, String title, String group) =>
      '$url\t${title.toLowerCase()}\t${group.toLowerCase()}';

  /// Claves de la ficha en cada lista y de los canales sueltos que reúne: así
  /// un favorito vale en su lista y en la vista unificada, y se conservan los
  /// guardados antes de unirlos.
  Iterable<String> _keysOf(LibraryCard card) sync* {
    final parts =
        card.parts.isEmpty ? [CardPart(_sources[_selected], card)] : card.parts;
    for (final part in parts) {
      yield _favoriteKey(part.source.url, part.card.title, part.card.subtitle);
      if (!part.card.isChannel) continue;
      for (final option in part.card.options) {
        yield _favoriteKey(part.source.url, option.name, option.group);
      }
    }
  }

  bool _isFavorite(LibraryCard card) => _favoriteCache.putIfAbsent(card,
      () => _favorites.isNotEmpty && _keysOf(card).any(_favorites.contains));

  String? _override(Map<String, String> values, LibraryCard card) {
    if (values.isEmpty) return null;
    for (final key in _keysOf(card)) {
      final value = values[key];
      if (value != null) return value;
    }
    return null;
  }

  LibrarySection _sectionOf(LibraryCard card) =>
      _sectionCache.putIfAbsent(card, () {
        final label = _labelOf(card);
        if (label != null) return label.section;
        final saved = _override(_sectionOverrides, card);
        for (final section in [
          LibrarySection.tv,
          LibrarySection.movies,
          LibrarySection.series
        ]) {
          if (section.name == saved) return section;
        }
        return card.section ??
            LibraryTaxonomy.section(card, _sources[_selected].name);
      });

  LibrarySection _automaticSection(LibraryCard card) =>
      card.section ?? LibraryTaxonomy.section(card, _sources[_selected].name);

  ChannelLabel? _labelOf(LibraryCard card) => _labels.isEmpty
      ? null
      : _labels[ChannelSheet.keyOf(card, _automaticSection(card))];

  String _themeOf(LibraryCard card) => _themeCache.putIfAbsent(card, () {
        final label = _labelOf(card);
        if (label != null) return label.theme;
        final saved = _override(_themeOverrides, card);
        // Antes los países se guardaban como categorías.
        if (saved != null && !ChannelCountries.options.contains(saved)) {
          return saved;
        }
        return card.theme ??
            LibraryTaxonomy.topic(card, _sources[_selected].name);
      });

  /// País del canal, o vacío si no se conoce o no es un canal.
  String _countryOf(LibraryCard card) => _countryCache.putIfAbsent(card, () {
        final label = _labelOf(card);
        if (label != null) return label.country;
        final saved = _override(_themeOverrides, card);
        if (saved != null && ChannelCountries.options.contains(saved)) {
          return saved;
        }
        if (_automaticSection(card) != LibrarySection.tv) return '';
        return card.country ??
            (card.parts.isEmpty ? LibraryTaxonomy.country(card) : null) ??
            '';
      });

  bool _isAdult(LibraryCard card) => _themeOf(card) == LibraryTaxonomy.adult;

  /// Las hojas de etiquetas muestran y pueden cambiar los canales XXX.
  Future<bool> _parentalAllows() async =>
      !_parental.enabled || await askParentalPassword(context, _parental);

  Future<void> _openAdult(bool compact) async {
    if (_parental.enabled && !_adultUnlocked) {
      if (!await askParentalPassword(context, _parental,
          reason: 'Introduce la contraseña para ver los canales XXX.')) {
        return;
      }
      if (!mounted) return;
    }
    setState(() {
      _adultUnlocked = true;
      _theme = LibraryTaxonomy.adult;
      _country = null;
    });
    if (compact) Navigator.pop(context);
  }

  void _openSettings() => Navigator.push(
      context,
      MaterialPageRoute<void>(
          builder: (_) => SettingsPage(
              control: _parental,
              onChanged: (value) => setState(() {
                    _parental = value;
                    _adultUnlocked = false;
                    if (_theme == LibraryTaxonomy.adult) _theme = null;
                  }))));

  Future<void> _exportLabels() async {
    if (!await _parentalAllows()) return;
    try {
      final bytes = Uint8List.fromList(ChannelSheet.encode(
          _unified,
          (card) => ChannelLabel(
              _sectionOf(card), _themeOf(card), _countryOf(card))));
      final saved = await FilePicker.saveFile(
        fileName: ChannelSheet.fileName,
        bytes: bytes,
        mimeType: 'text/csv',
        dialogTitle: 'Guardar etiquetas de canales',
      );
      if (saved != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Etiquetas exportadas. Edítalas en Excel, guarda el '
                'CSV y vuelve a importarlo.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('No se pudieron exportar las etiquetas: $error')));
      }
    }
  }

  Future<void> _importLabels() async {
    if (!await _parentalAllows()) return;
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Importar etiquetas de canales',
        type: FileType.custom,
        allowedExtensions: const ['csv'],
      );
      if (file == null || !mounted) return;
      final bytes = <int>[];
      await for (final chunk in file.readAsByteStream()) {
        bytes.addAll(chunk);
        if (bytes.length > SourceTransfer.maxBytes) {
          throw const FormatException('El archivo supera el límite de 20 MB.');
        }
      }
      final result = ChannelSheet.merge(bytes, _unified, _labels);
      if (!mounted) return;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Importar etiquetas'),
          content: Text([
            '${result.changed} canales cambian de clasificación.',
            if (result.newNames.isNotEmpty)
              'Se crearán estas categorías o países nuevos: '
                  '${result.newNames.take(20).join(', ')}'
                  '${result.newNames.length > 20 ? '…' : ''}. '
                  'Si alguno es una errata, cancela y corrígelo.',
            if (result.unknown > 0)
              '${result.unknown} filas son de canales que ya no están.',
            if (result.invalid > 0)
              '${result.invalid} filas se omiten: la sección debe ser TV, '
                  'Películas o Series.',
          ].join('\n\n')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: result.changed == 0
                    ? null
                    : () => Navigator.pop(context, true),
                child: const Text('Importar')),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
      setState(() {
        _labels = result.labels;
        _clearCardCaches();
        _theme = null;
        _country = null;
      });
      await _saveLabels();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('No se pudieron importar las etiquetas: $error')));
      }
    }
  }

  Future<void> _classifyCard(LibraryCard card) async {
    var section = _sectionOf(card);
    var theme = _themeOf(card);
    var country = _countryOf(card);
    final labelKey = ChannelSheet.keyOf(card, _automaticSection(card));
    final themes = LibraryTaxonomy.ordered({
      ...LibraryTaxonomy.themeOptions,
      ..._labels.values.map((label) => label.theme),
      theme,
    });
    final countries = {
      ...ChannelCountries.options,
      ..._labels.values.map((label) => label.country),
      country,
    }.where((item) => item.isNotEmpty);
    final values = await showDialog<(LibrarySection, String, String)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('Clasificar ${card.title}'),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<LibrarySection>(
                initialValue: section,
                decoration: const InputDecoration(labelText: 'Sección'),
                items: const [
                  DropdownMenuItem(
                      value: LibrarySection.tv, child: Text('TV en vivo')),
                  DropdownMenuItem(
                      value: LibrarySection.movies, child: Text('Películas')),
                  DropdownMenuItem(
                      value: LibrarySection.series, child: Text('Series')),
                ],
                onChanged: (value) {
                  if (value != null) update(() => section = value);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: theme,
                decoration: const InputDecoration(labelText: 'Categoría'),
                items: [
                  for (final item in themes)
                    DropdownMenuItem(value: item, child: Text(item)),
                ],
                onChanged: (value) {
                  if (value != null) update(() => theme = value);
                },
              ),
              if (labelKey != null) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: country,
                  decoration: const InputDecoration(labelText: 'País'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Sin país')),
                    for (final item in countries)
                      DropdownMenuItem(value: item, child: Text(item)),
                  ],
                  onChanged: (value) {
                    if (value != null) update(() => country = value);
                  },
                ),
              ],
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar')),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, (section, theme, country)),
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (values == null || !mounted) return;
    if (labelKey != null) {
      setState(() {
        _labels[labelKey] = ChannelLabel(values.$1, values.$2, values.$3);
        _clearCardCaches();
      });
      await _saveLabels();
      return;
    }
    final keys = _keysOf(card).toList();
    setState(() {
      for (final key in keys) {
        _sectionOverrides[key] = values.$1.name;
        _themeOverrides[key] = values.$2;
      }
      _clearCardCaches();
      _theme = null;
      _country = null;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sectionsKey, jsonEncode(_sectionOverrides));
    await prefs.setString(_themesKey, jsonEncode(_themeOverrides));
  }

  Future<void> _toggleFavorite(LibraryCard card) async {
    final favorite = _isFavorite(card);
    setState(() {
      if (favorite) {
        _favorites.removeAll(_keysOf(card));
      } else {
        _favorites.addAll(_keysOf(card));
      }
      _favoriteCache.clear();
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_favoritesKey, _favorites.toList());
  }

  Widget _categoryTile(String key, String label, bool selected, bool compact,
          VoidCallback select,
          {double indent = 0}) =>
      ListTile(
        key: ValueKey('categoria-$key'),
        dense: true,
        selected: selected,
        selectedTileColor: const Color(0xff3d3c3e),
        contentPadding: EdgeInsets.only(left: 16 + indent, right: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        title: Text(label),
        onTap: () {
          setState(select);
          if (compact) Navigator.pop(context);
        },
      );

  @override
  void dispose() {
    _clockTimer?.cancel();
    _search.dispose();
    _sourcesScroll.dispose();
    _categoriesScroll.dispose();
    _repository.client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 950;
    final query = CombinedChannels.plain(_search.text.trim());
    // La búsqueda recorre siempre todas las listas.
    final unifiedView = _showAll || query.isNotEmpty;
    final cards = unifiedView ? _unified : _cards;
    final sourceName = query.isNotEmpty
        ? 'Resultados en todas las listas'
        : _showAll
            ? 'Todas las listas'
            : _sources.isEmpty
                ? ''
                : _sources[_selected].name;
    final listActions =
        _sources.isNotEmpty && !_showAll && _selected < _sources.length;
    final sectionCards = cards.where((card) {
      if (_section == LibrarySection.home) return true;
      if (_section == LibrarySection.favorites) {
        return _isFavorite(card);
      }
      return _sectionOf(card) == _section;
    }).toList();
    if (_theme != LibraryTaxonomy.adult) _adultUnlocked = false;
    final adultLocked = _parental.enabled && !_adultUnlocked;
    final presentThemes = <String>{};
    final countryCounts = <String, int>{};
    for (final card in sectionCards) {
      final theme = _themeOf(card);
      final country = _countryOf(card);
      if (theme != LibraryTaxonomy.other || country.isEmpty) {
        presentThemes.add(theme);
      }
      if (country.isNotEmpty && !(adultLocked && _isAdult(card))) {
        countryCounts[country] = (countryCounts[country] ?? 0) + 1;
      }
    }
    final themes = LibraryTaxonomy.ordered(presentThemes);
    final countries = countryCounts.keys.toList()
      ..sort((a, b) =>
          CombinedChannels.plain(a).compareTo(CombinedChannels.plain(b)));
    final filtered = sectionCards.where((card) {
      if (adultLocked && _isAdult(card)) return false;
      if (_country != null && _countryOf(card) != _country) return false;
      if (_theme != null && _themeOf(card) != _theme) return false;
      // «Otros» reúne lo que no tiene ni tema ni país.
      if (_theme == LibraryTaxonomy.other && _countryOf(card).isNotEmpty) {
        return false;
      }
      return card.matches(query);
    }).toList();
    const sectionNames = [
      'Inicio',
      'TV en vivo',
      'Películas',
      'Series',
      'Favoritos'
    ];
    final sectionTitle = sectionNames[_section.index];
    final now = DateTime.now();
    final clock =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final sourcePanel =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
          padding: const EdgeInsets.all(16),
          child: Text(sectionTitle,
              style: Theme.of(context).textTheme.headlineSmall)),
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Text('CATEGORÍAS',
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: Colors.white54))),
      Flexible(
        flex: 3,
        child: Scrollbar(
          controller: _categoriesScroll,
          thumbVisibility: true,
          child: ListView(
            controller: _categoriesScroll,
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [
              ListTile(
                dense: true,
                selected: _theme == null && _country == null,
                selectedTileColor: const Color(0xff3d3c3e),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9)),
                title: Text(_section == LibrarySection.tv
                    ? 'Todos los canales'
                    : 'Todo el contenido'),
                onTap: () {
                  setState(() {
                    _theme = null;
                    _country = null;
                  });
                  if (compact) Navigator.pop(context);
                },
              ),
              for (final item in [
                ...themes.where((item) => item != LibraryTaxonomy.other),
                if (countries.isNotEmpty) _countryTile,
                if (countries.isNotEmpty && _countriesOpen) ...countries,
                if (themes.contains(LibraryTaxonomy.other))
                  LibraryTaxonomy.other,
              ])
                if (item == _countryTile)
                  ListTile(
                    dense: true,
                    title: const Text(_countryTile),
                    trailing: Icon(
                        _countriesOpen ? Icons.expand_less : Icons.expand_more),
                    onTap: () =>
                        setState(() => _countriesOpen = !_countriesOpen),
                  )
                else if (item == LibraryTaxonomy.adult)
                  ListTile(
                    key: const ValueKey('categoria-XXX'),
                    dense: true,
                    selected: _theme == item,
                    selectedTileColor: const Color(0xff3d3c3e),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9)),
                    title: Text(item),
                    trailing: _parental.enabled
                        ? Icon(
                            adultLocked ? Icons.lock_outline : Icons.lock_open,
                            size: 18)
                        : null,
                    onTap: () => _openAdult(compact),
                  )
                else if (themes.contains(item))
                  _categoryTile(item, item, _theme == item, compact, () {
                    _theme = item;
                    _country = null;
                  })
                else
                  _categoryTile(item, '$item (${countryCounts[item]})',
                      _country == item, compact, () {
                    _theme = null;
                    _country = item;
                  }, indent: 18),
            ],
          ),
        ),
      ),
      const Divider(height: 22),
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text('MIS LISTAS',
              style: Theme.of(context).textTheme.labelLarge)),
      Expanded(
        flex: 2,
        child: Scrollbar(
          controller: _sourcesScroll,
          thumbVisibility: true,
          trackVisibility: true,
          child: ListView.builder(
            controller: _sourcesScroll,
            padding: const EdgeInsets.only(right: 10),
            itemCount: _sources.length + 1,
            itemBuilder: (context, row) {
              final i = row - 1;
              if (i < 0) {
                return Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  child: ListTile(
                    selected: _showAll,
                    selectedTileColor: const Color(0xff4a2028),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    leading: const SizedBox(
                        width: 40, child: Icon(Icons.library_books_outlined)),
                    title: const Text('Todas las listas'),
                    onTap: () {
                      _selectAll();
                      if (compact) Navigator.pop(context);
                    },
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: ListTile(
                  selected: !_showAll && i == _selected,
                  selectedTileColor: const Color(0xff4a2028),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  leading: _NetworkThumbnail(
                      url: _sources[i].logo,
                      size: 40,
                      fallback: const Icon(Icons.playlist_play)),
                  title: Text(_sources[i].name,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () {
                    _search.clear();
                    _select(i);
                    if (compact) Navigator.pop(context);
                  },
                ),
              );
            },
          ),
        ),
      ),
      Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
              onPressed: _addSource,
              icon: const Icon(Icons.add),
              label: const Text('Añadir lista o catálogo'))),
    ]);
    return Scaffold(
      appBar: AppBar(
          title: Image.asset('assets/netfelix-logo.png',
              width: 190, height: 48, fit: BoxFit.contain),
          actions: [
            PopupMenuButton<String>(
                tooltip: 'Exportar o importar listas',
                icon: const Icon(Icons.import_export),
                onSelected: (action) {
                  switch (action) {
                    case 'export':
                      _exportSources();
                    case 'import':
                      _importSources();
                    case 'export-labels':
                      _exportLabels();
                    case 'import-labels':
                      _importLabels();
                  }
                },
                itemBuilder: (_) => [
                      const PopupMenuItem(
                          value: 'import', child: Text('Importar listas…')),
                      PopupMenuItem(
                          value: 'export',
                          enabled: _sources.isNotEmpty,
                          child: const Text('Exportar listas…')),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                          value: 'import-labels',
                          enabled: _unified.isNotEmpty && !_unifying,
                          child: const Text('Importar etiquetas de canales…')),
                      PopupMenuItem(
                          value: 'export-labels',
                          enabled: _unified.isNotEmpty && !_unifying,
                          child: const Text('Exportar etiquetas de canales…')),
                    ]),
            IconButton(
                tooltip: 'Configuración',
                onPressed: _openSettings,
                icon: const Icon(Icons.settings_outlined)),
            IconButton(
                tooltip: 'Servidores de vídeo',
                onPressed: () => showVideoServerSettings(context),
                icon: const Icon(Icons.dns_outlined)),
            IconButton(
                tooltip: 'Unir canales de varias listas',
                onPressed: _sources.isEmpty ? null : _createCombinedList,
                icon: const Icon(Icons.playlist_add_check)),
            IconButton(
                tooltip: 'Ver URL de lista',
                onPressed: listActions ? _showSourceUrl : null,
                icon: const Icon(Icons.link)),
            IconButton(
                tooltip: 'Revisar todos los enlaces de la lista',
                onPressed: !listActions ||
                        PlaylistRepository.isLocalSource(
                            _sources[_selected].url) ||
                        _busy ||
                        _validationProgress != null
                    ? null
                    : _recheckCurrentSource,
                icon: const Icon(Icons.fact_check_outlined)),
            IconButton(
                tooltip: _showAll
                    ? 'Sincronizar todas las listas'
                    : 'Sincronizar esta lista',
                onPressed: _sources.isEmpty ||
                        _busy ||
                        _unifying ||
                        _validationProgress != null ||
                        (!_showAll &&
                            PlaylistRepository.isLocalSource(
                                _sources[_selected].url))
                    ? null
                    : _showAll
                        ? _syncAll
                        : () async {
                            await _select(_selected, refresh: true);
                            await _unify();
                          },
                icon: const Icon(Icons.sync)),
            IconButton(
                tooltip: 'Quitar lista',
                onPressed: listActions ? _removeSource : null,
                icon: const Icon(Icons.delete_outline)),
          ]),
      drawer: compact ? Drawer(child: SafeArea(child: sourcePanel)) : null,
      body: Row(children: [
        if (!compact)
          NavigationRail(
            backgroundColor: const Color(0xff1a1b1d),
            selectedIndex: _section.index,
            labelType: NavigationRailLabelType.all,
            groupAlignment: -0.65,
            onDestinationSelected: (index) => setState(() {
              _section = LibrarySection.values[index];
              _theme = null;
              _country = null;
            }),
            destinations: const [
              NavigationRailDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: Text('Inicio')),
              NavigationRailDestination(
                  icon: Icon(Icons.tv_outlined),
                  selectedIcon: Icon(Icons.tv),
                  label: Text('TV')),
              NavigationRailDestination(
                  icon: Icon(Icons.movie_outlined),
                  selectedIcon: Icon(Icons.movie),
                  label: Text('Películas')),
              NavigationRailDestination(
                  icon: Icon(Icons.live_tv_outlined),
                  selectedIcon: Icon(Icons.live_tv),
                  label: Text('Series')),
              NavigationRailDestination(
                  icon: Icon(Icons.star_border_rounded),
                  selectedIcon: Icon(Icons.star_rounded),
                  label: Text('Favoritos')),
            ],
          ),
        if (!compact)
          SizedBox(
              width: 245,
              child:
                  Material(color: const Color(0xff202123), child: sourcePanel)),
        Expanded(
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Expanded(
                    child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(sectionTitle.toUpperCase(),
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.bold)),
                    Text(_country ?? _theme ?? sourceName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: Colors.white60)),
                  ],
                )),
                SizedBox(
                  width: compact ? 190 : 275,
                  child: TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Buscar en todas las listas',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 20),
                Text(clock, style: Theme.of(context).textTheme.titleLarge),
              ])),
          if (_busy) const LinearProgressIndicator(),
          if (_validationProgress != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(children: [
                LinearProgressIndicator(
                    value: _validationProgress!.total == 0
                        ? null
                        : _validationProgress!.checked /
                            _validationProgress!.total),
                Row(children: [
                  Expanded(
                    child: Text(
                        'Revisando ${_validationSourceName ?? "lista"}: '
                        '${_validationProgress!.checked}/${_validationProgress!.total} · '
                        '${_validationProgress!.invalid} descartados · '
                        '${_validationProgress!.uncertain} dudosos'),
                  ),
                  TextButton(
                      onPressed: _cancelValidation
                          ? null
                          : () => setState(() => _cancelValidation = true),
                      child: const Text('Detener')),
                ]),
                const Text(
                    'Mantén Netfelix abierto hasta terminar la revisión.'),
              ]),
            ),
          if (unifiedView && (_unifying || _busy))
            const LinearProgressIndicator(),
          if (_validationSummary != null)
            Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Text(_validationSummary!)),
          if (_message != null)
            Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_message!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error))),
          Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Netsy(_busy || _unifying ? 1 : 0),
                      const SizedBox(height: 8),
                      Text(_busy
                          ? 'Sincronizando…'
                          : unifiedView && _unifying
                              ? 'Uniendo tus listas…'
                              : _sources.isEmpty
                                  ? 'Añade una lista para empezar'
                                  : 'No hay resultados'),
                    ]))
                  : LayoutBuilder(builder: (context, constraints) {
                      final columns =
                          (constraints.maxWidth / 300).floor().clamp(1, 5);
                      return GridView.builder(
                        padding: const EdgeInsets.all(12),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisExtent: 205,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) =>
                            _buildLibraryCard(filtered[index]),
                      );
                    })),
          Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                  '${filtered.length} fichas · '
                  '${filtered.fold(0, (sum, card) => sum + card.options.length)} enlaces',
                  style: Theme.of(context).textTheme.bodySmall)),
        ])),
      ]),
      bottomNavigationBar: compact
          ? NavigationBar(
              selectedIndex: _section.index,
              onDestinationSelected: (index) => setState(() {
                _section = LibrarySection.values[index];
                _theme = null;
                _country = null;
              }),
              destinations: const [
                NavigationDestination(
                    icon: Icon(Icons.home_outlined), label: 'Inicio'),
                NavigationDestination(
                    icon: Icon(Icons.tv_outlined), label: 'TV'),
                NavigationDestination(
                    icon: Icon(Icons.movie_outlined), label: 'Películas'),
                NavigationDestination(
                    icon: Icon(Icons.live_tv_outlined), label: 'Series'),
                NavigationDestination(
                    icon: Icon(Icons.star_border_rounded), label: 'Favoritos'),
              ],
            )
          : null,
    );
  }
}

class CatalogBrowserPage extends StatefulWidget {
  const CatalogBrowserPage({required this.source, super.key});

  final PlaylistSource source;

  @override
  State<CatalogBrowserPage> createState() => _CatalogBrowserPageState();
}

class _CatalogFrame {
  const _CatalogFrame(this.title, this.uri, this.items, this.media);
  final String title;
  final Uri uri;
  final List<CatalogItem> items;
  final List<MediaEntry> media;
}

class _CatalogBrowserPageState extends State<CatalogBrowserPage> {
  final _repository = PlaylistRepository(http.Client());
  final _frames = <_CatalogFrame>[];
  Map<String, AudioLanguageInfo> _audioLanguages = {};
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    AudioLanguageStore().loadAll().then((saved) {
      if (mounted) setState(() => _audioLanguages = saved);
    });
    _openUrl(Uri.parse(widget.source.url), widget.source.name);
  }

  Future<void> _openUrl(Uri uri, String title) async {
    if (_frames.any((frame) => frame.uri == uri)) {
      setState(() => _error = 'Este enlace vuelve a un catálogo ya abierto.');
      return;
    }
    if (RegExp(r'\.(mp4|mkv|mov|avi|webm|m3u8|ts)$', caseSensitive: false)
        .hasMatch(uri.path)) {
      _play(MediaEntry(name: title, url: uri.toString()));
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final body = await _repository.fetchDocument(uri);
      final trimmed = body.trimLeft();
      List<CatalogItem> items = const [];
      List<MediaEntry> media = const [];
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        items = PlaylistParser.parseCatalog(body, uri);
      } else if (trimmed.startsWith('#EXTM3U')) {
        media = PlaylistParser.parseM3u(body, uri);
      } else {
        throw const FormatException(
            'El enlace abre una página u otro formato, no una lista compatible.');
      }
      if (items.isEmpty && media.isEmpty) {
        throw const FormatException('La lista está vacía.');
      }
      if (mounted) {
        setState(() => _frames.add(_CatalogFrame(title, uri, items, media)));
      }
    } on DirectMediaException {
      if (mounted) _play(MediaEntry(name: title, url: uri.toString()));
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openItem(CatalogItem item) {
    if (item.isFolder) {
      setState(() {
        _error = null;
        _frames.add(_CatalogFrame(
            item.name, _frames.last.uri, item.children, const []));
      });
    } else if (item.url.isNotEmpty) {
      _openUrl(Uri.parse(item.url), item.name);
    }
  }

  Future<void> _play(MediaEntry entry) async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => PlayerPage(entry: entry)));
    final saved = await AudioLanguageStore().loadAll();
    if (mounted) setState(() => _audioLanguages = saved);
  }

  @override
  void dispose() {
    _repository.client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frames.isEmpty ? null : _frames.last;
    final cards = frame?.media.isNotEmpty == true
        ? buildLibraryCards(frame!.media,
            groupW3uOptions: frame.uri.path.toLowerCase().endsWith('.w3u'),
            sourceName: widget.source.name)
        : <LibraryCard>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(frame?.title ?? widget.source.name),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (_frames.length > 1) {
              setState(() {
                _frames.removeLast();
                _error = null;
              });
            } else {
              Navigator.pop(context);
            }
          },
        ),
        actions: [
          IconButton(
            tooltip: 'Actualizar catálogo',
            onPressed: _loading
                ? null
                : () {
                    setState(() => _frames.clear());
                    _openUrl(Uri.parse(widget.source.url), widget.source.name);
                  },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(children: [
        if (_loading) const LinearProgressIndicator(),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: SelectableText(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        if (frame != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(_frames.map((item) => item.title).join('  ›  '),
                  maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ),
        Expanded(
          child: frame == null
              ? Center(
                  child: Text(_loading
                      ? 'Abriendo catálogo…'
                      : 'No se pudo abrir el catálogo'))
              : LayoutBuilder(builder: (context, constraints) {
                  final columns =
                      (constraints.maxWidth / 440).floor().clamp(1, 4);
                  final count = frame.items.isNotEmpty
                      ? frame.items.length
                      : cards.length;
                  return GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisExtent: 272,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    itemCount: count,
                    itemBuilder: (context, index) {
                      if (frame.items.isNotEmpty) {
                        final item = frame.items[index];
                        return _HeroCard(
                          title: item.name,
                          subtitle: item.isFolder
                              ? '${item.children.length} elementos'
                              : '',
                          image: item.image,
                          badge: item.isFolder
                              ? 'SECCIÓN'
                              : item.url.isNotEmpty
                                  ? 'LISTA'
                                  : 'AVISO',
                          actionIcon: item.isFolder
                              ? Icons.arrow_forward_rounded
                              : Icons.open_in_new,
                          actionLabel: 'Abrir',
                          onAction: item.isFolder || item.url.isNotEmpty
                              ? () => _openItem(item)
                              : null,
                        );
                      }
                      final card = cards[index];
                      final languages = <String>{};
                      for (final option in card.options) {
                        final label = _audioLanguages[option.url]?.label;
                        if (label != null) languages.add(label);
                      }
                      return _HeroCard(
                        title: card.title,
                        subtitle: [
                          ...languages,
                          if (card.subtitle.isNotEmpty) card.subtitle,
                        ].join(' · '),
                        image: card.poster,
                        badge: card.grouped || card.options.length > 1
                            ? '${card.options.length} opciones'
                            : null,
                        actionIcon: Icons.play_arrow_rounded,
                        actionLabel: 'Reproducir',
                        onAction: () => _play(card.primary),
                        topActions: [
                          if (card.menuOptions.isNotEmpty)
                            PopupMenuButton<MediaEntry>(
                              tooltip: 'Reproducir otra opción',
                              icon: const Icon(Icons.more_horiz),
                              onSelected: _play,
                              itemBuilder: (_) => [
                                for (final (option, label) in card.menuOptions)
                                  PopupMenuItem(
                                      value: option, child: Text(label)),
                              ],
                            ),
                        ],
                      );
                    },
                  );
                }),
        ),
      ]),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.title,
    required this.subtitle,
    required this.image,
    required this.actionIcon,
    required this.actionLabel,
    required this.onAction,
    this.badge,
    this.topActions = const [],
  });

  final String title;
  final String subtitle;
  final String image;
  final String? badge;
  final IconData actionIcon;
  final String actionLabel;
  final VoidCallback? onAction;
  final List<Widget> topActions;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xff12201e),
            border: Border.all(color: const Color(0x55ffffff)),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Stack(fit: StackFit.expand, children: [
            if (image.isNotEmpty)
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Opacity(
                  opacity: 0.28,
                  child: Image.network(image,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x22102020),
                    Color(0x9910171a),
                    Color(0xff111115)
                  ],
                  stops: [0, 0.48, 1],
                ),
              ),
            ),
            Positioned(
              top: 18,
              left: 18,
              right: 80,
              bottom: 92,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _NetworkThumbnail(
                  url: image,
                  size: 180,
                  height: 150,
                  fit: BoxFit.contain,
                  fallback: Icon(actionIcon, size: 72, color: Colors.white70),
                ),
              ),
            ),
            if (onAction != null)
              Positioned.fill(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: onAction,
                    canRequestFocus: true,
                    focusColor: const Color(0x33ffffff),
                    hoverColor: const Color(0x18ffffff),
                  ),
                ),
              ),
            if (topActions.isNotEmpty)
              Positioned(
                top: 8,
                right: 8,
                child:
                    Row(mainAxisSize: MainAxisSize.min, children: topActions),
              ),
            Positioned(
              left: 20,
              right: 92,
              bottom: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (badge != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xffb53438),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(badge!,
                          style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.white)),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 21,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          color: Colors.white)),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xffcccccc))),
                  ],
                ],
              ),
            ),
            if (onAction != null)
              Positioned(
                right: 18,
                bottom: 18,
                child: IconButton.filled(
                  tooltip: actionLabel,
                  onPressed: onAction,
                  icon: Icon(actionIcon, size: 32),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xff171015),
                  ),
                ),
              ),
          ]),
        ),
      );
}

class _NetworkThumbnail extends StatelessWidget {
  const _NetworkThumbnail({
    required this.url,
    required this.size,
    required this.fallback,
    this.height,
    this.fit = BoxFit.contain,
  });

  final String url;
  final double size;
  final double? height;
  final BoxFit fit;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !uri.hasAuthority ||
        !['http', 'https'].contains(uri.scheme)) {
      return SizedBox(
          width: size, height: height ?? size, child: Center(child: fallback));
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        url,
        width: size,
        height: height ?? size,
        fit: fit,
        errorBuilder: (_, __, ___) => SizedBox(
            width: size,
            height: height ?? size,
            child: Center(child: fallback)),
      ),
    );
  }
}

class PreviewDialog extends StatefulWidget {
  const PreviewDialog({required this.entry, this.onRemove, super.key});
  final MediaEntry entry;
  final Future<void> Function()? onRemove;

  @override
  State<PreviewDialog> createState() => _PreviewDialogState();
}

class _PreviewDialogState extends State<PreviewDialog> {
  late final _LivePlayback _playback;
  String? _status;
  AudioLanguageInfo? _language;

  @override
  void initState() {
    super.initState();
    _playback = _LivePlayback(widget.entry.url, (status) {
      if (mounted) setState(() => _status = status);
    }, onLanguage: (info) {
      if (mounted) setState(() => _language = info);
    })
      ..start();
    AudioLanguageStore().load(widget.entry.url).then((info) {
      if (mounted && info != null) setState(() => _language = info);
    });
  }

  @override
  void dispose() {
    _playback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(
                    child: Text(widget.entry.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium)),
                IconButton(
                    tooltip: 'Cerrar vista previa',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close)),
              ]),
              const SizedBox(height: 12),
              AspectRatio(aspectRatio: 16 / 9, child: _playback.surface()),
              if (_language != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_language!.label),
                ),
              if (_status != null)
                Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_status!)),
              if (widget.onRemove != null && _playback.removable)
                RemoveVideoButton(
                    entry: widget.entry, onRemove: widget.onRemove!),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: SelectableText(widget.entry.url, maxLines: 2)),
                IconButton(
                  tooltip: 'Copiar URL del canal',
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: widget.entry.url)),
                  icon: const Icon(Icons.copy),
                ),
              ]),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => PlayerPage(
                                entry: widget.entry,
                                onRemove: widget.onRemove)));
                  },
                  icon: const Icon(Icons.open_in_full),
                  label: const Text('Abrir reproductor'),
                ),
              ),
            ]),
          ),
        ),
      );
}

class PlayerPage extends StatefulWidget {
  const PlayerPage({required this.entry, this.onRemove, super.key});
  final MediaEntry entry;

  /// Quita el enlace de las listas; null si se abre desde un catálogo.
  final Future<void> Function()? onRemove;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final _LivePlayback _playback;
  String? _status;
  AudioLanguageInfo? _language;
  bool _analyzingLanguage = false;
  String? _analysisStatus;
  bool _fullscreen = false;

  void _setFullscreen(bool value) {
    if (_fullscreen == value) return;
    setState(() => _fullscreen = value);
    unawaited(
        value ? defaultEnterNativeFullscreen() : defaultExitNativeFullscreen());
  }

  @override
  void initState() {
    super.initState();
    _playback = _LivePlayback(widget.entry.url, (status) {
      if (mounted) setState(() => _status = status);
    }, onLanguage: (info) {
      if (mounted) setState(() => _language = info);
    })
      ..start();
    AudioLanguageStore().load(widget.entry.url).then((info) {
      if (mounted && info != null) setState(() => _language = info);
    });
  }

  @override
  void dispose() {
    if (_fullscreen) unawaited(defaultExitNativeFullscreen());
    _playback.dispose();
    super.dispose();
  }

  Future<void> _analyzeLanguage() async {
    if (_analyzingLanguage) return;
    setState(() {
      _analyzingLanguage = true;
      _analysisStatus = 'Preparando análisis local…';
    });
    try {
      final code = await AudioLanguageDetector().detect(
        _playback.analysisUrl,
        onStatus: (status) {
          if (mounted) setState(() => _analysisStatus = status);
        },
      );
      if (!mounted) return;
      if (code == null) {
        setState(() => _analysisStatus =
            'No se pudo identificar voz en esta muestra. Puedes probar más tarde.');
        return;
      }
      final saved =
          await AudioLanguageStore().saveEstimate(widget.entry.url, code);
      if (mounted) {
        setState(() {
          _language = saved;
          _analysisStatus = saved?.estimated == true
              ? 'Idioma estimado a partir del audio.'
              : 'El vídeo declara el idioma de su pista.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _analysisStatus = 'No se pudo analizar: $error');
      }
    } finally {
      if (mounted) setState(() => _analyzingLanguage = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_fullscreen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _setFullscreen(false);
        },
        child: _fullscreen
            ? Scaffold(
                backgroundColor: Colors.black,
                body: FullscreenVideo(
                  video: _playback.surface(controls: false),
                  status: _status,
                  onPlayPause: () => unawaited(_playback.player.playOrPause()),
                  onExit: () => _setFullscreen(false),
                ))
            : _buildPage(context),
      );

  Widget _buildPage(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.entry.name), actions: [
          IconButton(
            autofocus: true,
            tooltip: 'Pantalla completa',
            icon: const Icon(Icons.fullscreen),
            onPressed: () => _setFullscreen(true),
          ),
          IconButton(
            tooltip: 'Añadir servidor compatible',
            icon: const Icon(Icons.dns_outlined),
            onPressed: () async {
              final changed = await showVideoServerSettings(context,
                  currentUrl: widget.entry.url);
              if (changed && mounted) _playback.retry();
            },
          ),
        ]),
        body: Center(
            child:
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Expanded(
              child: Center(
                  child: AspectRatio(
                      aspectRatio: 16 / 9, child: _playback.surface()))),
          if (_language != null)
            Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_language!.label)),
          if (_language == null || _language!.estimated)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: FilledButton.icon(
                onPressed: _analyzingLanguage ? null : _analyzeLanguage,
                icon: const Icon(Icons.record_voice_over_outlined),
                label: Text(
                    _analyzingLanguage ? 'Analizando…' : 'Analizar idioma'),
              ),
            ),
          if (_language == null && !_analyzingLanguage)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('La primera vez se descarga un modelo de unos 31 MB. '
                  'El audio se analiza en este dispositivo.'),
            ),
          if (_analysisStatus != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(_analysisStatus!),
            ),
          if (_status != null)
            Padding(padding: const EdgeInsets.all(16), child: Text(_status!)),
          if (widget.onRemove != null && _playback.removable)
            RemoveVideoButton(entry: widget.entry, onRemove: widget.onRemove!),
        ])),
      );
}

/// Aviso para una respuesta que impide reproducir. Solo 404 y 410 indican que
/// el vídeo ya no existe; un 401 es un problema de la cuenta.
({String message, bool gone})? describeFailure(int status) => switch (status) {
      404 || 410 => (
          message: 'Este vídeo ya no existe en el servidor (HTTP $status). '
              'Puedes eliminarlo o probar otra opción de la ficha.',
          gone: true
        ),
      401 => (
          message: 'El servidor no autoriza el acceso (HTTP 401). Comprueba que '
              'la cuenta de esta lista siga activa y no esté en uso en otro '
              'dispositivo.',
          gone: false
        ),
      _ => null,
    };

/// Botón que aparece cuando un enlace no se puede reproducir.
class RemoveVideoButton extends StatelessWidget {
  const RemoveVideoButton(
      {required this.entry, required this.onRemove, super.key});
  final MediaEntry entry;
  final Future<void> Function() onRemove;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton.icon(
          icon: const Icon(Icons.delete_outline),
          label: const Text('Eliminar este vídeo'),
          onPressed: () async {
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Eliminar vídeo'),
                content:
                    Text('Se quitará este enlace de «${entry.name}» de tus '
                        'listas en Netfelix. Las demás opciones se conservan.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Eliminar')),
                ],
              ),
            );
            if (confirmed != true || !context.mounted) return;
            Navigator.pop(context);
            await onRemove();
          },
        ),
      );
}

class _LivePlayback {
  _LivePlayback(this.url, this.onStatus, {this.onLanguage})
      : player = Player(),
        isLive = _isLiveUrl(url) {
    video = VideoController(player);
  }

  final String url;
  final void Function(String?) onStatus;
  final void Function(AudioLanguageInfo)? onLanguage;
  final Player player;
  final bool isLive;
  late final VideoController video;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Timer? _retryTimer;
  DateTime? _lastOpen;
  int _quickFailures = 0;
  bool _disposed = false;
  bool _opening = false;
  bool _diagnosing = false;
  bool _unsupported = false;
  bool _gone = false;
  bool _resolvedPending = false;
  LocalHls? _relay;
  ResolvedVideo? _resolved;
  String _reportedLanguages = '';

  /// El enlace ha fallado de forma definitiva y se puede ofrecer quitarlo.
  bool get removable => _gone || _unsupported;

  String get analysisUrl => _resolved?.uri.toString() ?? url;

  Widget surface({bool controls = true}) => _unsupported
      ? Center(
          child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Netsy(0),
          FilledButton.icon(
              onPressed: retry,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'))
        ])))
      : Video(
          controller: video,
          controls: controls ? AdaptiveVideoControls : NoVideoControls);
  void retry() {
    if (_disposed) return;
    _retryTimer?.cancel();
    _retryTimer = null;
    _unsupported = false;
    _gone = false;
    _resolved = null;
    onStatus(null);
    if (_opening) {
      _resolvedPending = true;
    } else {
      unawaited(_open());
    }
  }

  static bool _isLiveUrl(String url) {
    final parts = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    return parts.length >= 3 &&
        parts.first != 'movie' &&
        parts.first != 'series';
  }

  void start() {
    _subscriptions
        .add(player.stream.tracks.listen((_) => _inspectAudioTracks()));
    _subscriptions
        .add(player.stream.track.listen((_) => _inspectAudioTracks()));
    _subscriptions.add(player.stream.completed.listen((completed) {
      if (completed) _scheduleReconnect();
    }));
    _subscriptions.add(player.stream.error.listen((error) {
      if (_disposed) return;
      onStatus('Error de reproducción: $error');
      _diagnoseResponse();
      _scheduleReconnect();
    }));
    _subscriptions.add(player.stream.buffering.listen((buffering) {
      if (!buffering && !_disposed && !_unsupported && !_gone && !_diagnosing) {
        onStatus(null);
      }
    }));
    // Un canal que daba error puede volver solo al reconectar.
    _subscriptions.add(player.stream.position.listen((position) {
      if (_gone && !_disposed && position > Duration.zero) {
        _gone = false;
        onStatus(null);
      }
    }));
    _open();
  }

  void _inspectAudioTracks() {
    if (_disposed) return;
    final codes = AudioLanguages.fromTracks(player.state.tracks,
        selected: player.state.track);
    if (codes.isEmpty) return;
    codes.sort();
    final signature = codes.join(',');
    if (_reportedLanguages == signature) return;
    _reportedLanguages = signature;
    AudioLanguageStore().saveTracks(url, codes).then((info) {
      if (!_disposed) onLanguage?.call(info);
    });
  }

  Future<void> _open() async {
    if (_disposed || _opening) return;
    _opening = true;
    _lastOpen = DateTime.now();
    try {
      if (_resolved == null && _shouldResolveBeforePlayback()) {
        final client = http.Client();
        try {
          _resolved = await VideoResolvers.open(client,
                  extraVidaraHosts: await VideoServerRegistry.load())
              .resolve(Uri.parse(url));
        } finally {
          client.close();
        }
      }
      if (_disposed) return;
      if (_resolved == null &&
          RegExp(r'\.html?$', caseSensitive: false)
              .hasMatch(Uri.parse(url).path)) {
        _unsupported = true;
        onStatus('No se pudo obtener el vídeo de esta página.');
        return;
      }
      final resolved = _resolved;
      _relay?.close();
      if (resolved != null &&
          resolved.uri.host.endsWith('.streamruby.net') &&
          resolved.uri.path.endsWith('.m3u8')) {
        final relay = _relay = LocalHls();
        final local = await relay.open(resolved);
        if (_disposed) {
          relay.close();
          return;
        }
        await player.open(Media(local));
      } else
        await player.open(resolved == null
            ? Media(url)
            : Media(resolved.uri.toString(), httpHeaders: resolved.headers));
      _inspectAudioTracks();
    } catch (error) {
      if (!_disposed) {
        onStatus('Error de reproducción: $error');
        _diagnoseResponse();
        _scheduleReconnect();
      }
    } finally {
      _opening = false;
      if (_resolvedPending && !_disposed) {
        _resolvedPending = false;
        unawaited(_open());
      }
    }
  }

  bool _shouldResolveBeforePlayback() {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final path = uri.path.toLowerCase();
    if (RegExp(r'\.(mp4|m4v|webm|mkv|m3u8|mpd|ts|php)$').hasMatch(path)) {
      return false;
    }
    return path.endsWith('.html') || path.endsWith('.htm') || !isLive;
  }

  void _scheduleReconnect() {
    if (!isLive ||
        _resolved != null ||
        _disposed ||
        _unsupported ||
        _retryTimer != null) {
      return;
    }
    final elapsed = DateTime.now().difference(_lastOpen ?? DateTime.now());
    _quickFailures = elapsed > const Duration(seconds: 15)
        ? 0
        : (_quickFailures + 1).clamp(0, 5).toInt();
    final delay = Duration(seconds: 1 << _quickFailures);
    if (!_gone) onStatus('Reconectando canal en ${delay.inSeconds} s…');
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      _open();
    });
  }

  Future<void> _diagnoseResponse() async {
    if (_disposed || _diagnosing) return;
    _diagnosing = true;
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      request.headers['Range'] = 'bytes=0-1023';
      request.headers['User-Agent'] = 'Mozilla/5.0';
      final response =
          await client.send(request).timeout(const Duration(seconds: 10));
      final subscription = response.stream.listen((_) {});
      await subscription.cancel();
      if (_disposed) return;
      final failure = describeFailure(response.statusCode);
      if (failure != null) {
        _gone = failure.gone;
        onStatus(failure.message);
        return;
      }
      final type = response.headers['content-type']?.toLowerCase() ?? '';
      if (type.contains('text/html')) {
        _retryTimer?.cancel();
        _retryTimer = null;
        final video = _resolved == null
            ? await VideoResolvers.open(client,
                    extraVidaraHosts: await VideoServerRegistry.load())
                .resolve(Uri.parse(url))
            : null;
        if (_disposed) return;
        if (video != null) {
          _resolved = video;
          _unsupported = false;
          onStatus(null);
          if (_opening) {
            _resolvedPending = true;
          } else {
            unawaited(_open());
          }
        } else {
          _unsupported = true;
          onStatus(_resolved != null
              ? 'Se encontró el vídeo, pero falló la reproducción. Vuelve a intentarlo.'
              : 'Esta página no ofrece un vídeo compatible. '
                  'Prueba otra opción de la ficha.');
        }
      } else if (response.statusCode >= 400) {
        onStatus(
            'El servidor no puede servir esta opción (HTTP ${response.statusCode}). Prueba otra de la ficha.');
      }
    } catch (_) {
      if (!_disposed && !isLive) {
        onStatus(
            'No se puede conectar con esta opción. Prueba otra de la ficha.');
      }
    } finally {
      client.close();
      _diagnosing = false;
    }
  }

  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _relay?.close();
    player.dispose();
  }
}
