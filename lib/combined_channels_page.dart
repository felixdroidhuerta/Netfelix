import 'package:flutter/material.dart';

import 'combined_channels.dart';
import 'library_taxonomy.dart';
import 'models.dart';
import 'playlist_repository.dart';

class CombinedSelection {
  const CombinedSelection(this.name, this.entries, this.channelCount);
  final String name;
  final List<MediaEntry> entries;
  final int channelCount;
}

class CombinedChannelsPage extends StatefulWidget {
  const CombinedChannelsPage({
    super.key,
    required this.sources,
    required this.repository,
    required this.preferredUrl,
    this.hideAdult = false,
  });

  final List<PlaylistSource> sources;
  final PlaylistRepository repository;
  final String preferredUrl;

  /// Con el control parental activado no se ofrecen canales XXX.
  final bool hideAdult;

  @override
  State<CombinedChannelsPage> createState() => _CombinedChannelsPageState();
}

class _CombinedChannelsPageState extends State<CombinedChannelsPage> {
  final _search = TextEditingController();
  final _selectedSources = <String>{};
  final _selectedChannels = <String>{};
  final _channels = <String, CombinedChannel>{};
  final _errors = <String>[];
  String? _preferredUrl;
  String? _loadingSource;
  int _completed = 0;
  bool _loading = false;
  bool _loaded = false;

  List<PlaylistSource> get _eligible => widget.sources
      .where((source) =>
          !PlaylistRepository.isLocalCollection(source.url) &&
          !(Uri.tryParse(source.url)?.path.toLowerCase().endsWith('.db') ??
              false))
      .toList();

  @override
  void initState() {
    super.initState();
    _selectedSources.addAll(_eligible.map((source) => source.url));
    _preferredUrl = _selectedSources.contains(widget.preferredUrl)
        ? widget.preferredUrl
        : _eligible.firstOrNull?.url;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    if (_loading || _selectedSources.isEmpty) return;
    final sources = _eligible
        .where((source) => _selectedSources.contains(source.url))
        .toList();
    final preferred =
        sources.indexWhere((source) => source.url == _preferredUrl);
    if (preferred > 0) {
      sources.insert(0, sources.removeAt(preferred));
    }
    setState(() {
      _loading = true;
      _loaded = false;
      _completed = 0;
      _channels.clear();
      _selectedChannels.clear();
      _errors.clear();
    });
    for (final source in sources) {
      if (!mounted) return;
      setState(() => _loadingSource = source.name);
      try {
        var entries = await widget.repository.loadCached(source.url);
        if (entries.isEmpty && !PlaylistRepository.isLocalSource(source.url)) {
          entries = (await widget.repository.sync(source.url)).entries;
        }
        if (widget.hideAdult) {
          entries = entries
              .where(
                  (entry) => !LibraryTaxonomy.isAdult(entry.name, entry.group))
              .toList();
        }
        CombinedChannels.addSource(_channels, source, entries);
      } catch (_) {
        _errors.add(source.name);
      }
      if (!mounted) return;
      setState(() => _completed++);
    }
    if (mounted) {
      setState(() {
        _loading = false;
        _loaded = true;
        _loadingSource = null;
      });
    }
  }

  Future<void> _save() async {
    if (_selectedChannels.isEmpty) return;
    final name = TextEditingController(text: 'Mis canales');
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Crear lista única'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${_selectedChannels.length} canales seleccionados. '
              'Las listas originales se conservarán.'),
          const SizedBox(height: 12),
          TextField(
            controller: name,
            autofocus: true,
            maxLength: 100,
            decoration:
                const InputDecoration(labelText: 'Nombre de la nueva lista'),
          ),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final value = name.text.trim();
              if (value.isNotEmpty) Navigator.pop(context, value);
            },
            child: const Text('Crear'),
          ),
        ],
      ),
    );
    name.dispose();
    if (chosen == null || !mounted) return;
    final entries = _channels.entries
        .where((item) => _selectedChannels.contains(item.key))
        .expand((item) => item.value.options)
        .toList();
    Navigator.pop(
        context, CombinedSelection(chosen, entries, _selectedChannels.length));
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final visible = _channels.entries.where((item) {
      final entry = item.value.entry;
      return entry.name.toLowerCase().contains(query) ||
          entry.group.toLowerCase().contains(query);
    }).toList()
      ..sort((a, b) => a.value.entry.name.compareTo(b.value.entry.name));
    return Scaffold(
      appBar: AppBar(title: const Text('Unir canales')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: ExpansionTile(
            title: Text('Listas de origen: ${_selectedSources.length}'),
            subtitle:
                const Text('Cada canal guarda todos sus enlaces como opciones. '
                    'El origen preferido aporta la primera.'),
            children: [
              SizedBox(
                height: 190,
                child: ListView.builder(
                  itemCount: _eligible.length,
                  itemBuilder: (context, index) {
                    final source = _eligible[index];
                    return CheckboxListTile(
                      dense: true,
                      title: Text(source.name),
                      value: _selectedSources.contains(source.url),
                      onChanged: _loading
                          ? null
                          : (selected) => setState(() {
                                if (selected == true) {
                                  _selectedSources.add(source.url);
                                } else {
                                  _selectedSources.remove(source.url);
                                  if (_preferredUrl == source.url) {
                                    _preferredUrl =
                                        _selectedSources.firstOrNull;
                                  }
                                }
                                _loaded = false;
                              }),
                    );
                  },
                ),
              ),
              Wrap(spacing: 8, children: [
                TextButton(
                  onPressed: _loading
                      ? null
                      : () => setState(() {
                            _selectedSources
                                .addAll(_eligible.map((e) => e.url));
                            _loaded = false;
                          }),
                  child: const Text('Todas'),
                ),
                TextButton(
                  onPressed: _loading
                      ? null
                      : () => setState(() {
                            _selectedSources.clear();
                            _preferredUrl = null;
                            _loaded = false;
                          }),
                  child: const Text('Ninguna'),
                ),
              ]),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey(
                    '${_preferredUrl ?? ""}:${_selectedSources.join("|")}'),
                initialValue: _selectedSources.contains(_preferredUrl)
                    ? _preferredUrl
                    : null,
                decoration:
                    const InputDecoration(labelText: 'Origen preferido'),
                items: _eligible
                    .where((source) => _selectedSources.contains(source.url))
                    .map((source) => DropdownMenuItem(
                          value: source.url,
                          child: Text(source.name,
                              overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: _loading
                    ? null
                    : (value) => setState(() {
                          _preferredUrl = value;
                          _loaded = false;
                        }),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: _loading || _selectedSources.isEmpty ? null : _scan,
              icon: const Icon(Icons.merge_type),
              label: const Text('Cargar canales'),
            ),
          ]),
        ),
        if (_loading) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: _selectedSources.isEmpty
                ? null
                : _completed / _selectedSources.length,
          ),
          Text('Leyendo ${_loadingSource ?? "listas"}: '
              '$_completed/${_selectedSources.length}'),
        ],
        if (_errors.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('No se pudieron leer: ${_errors.join(", ")}'),
          ),
        if (_loaded) ...[
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Buscar canales o categorías',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              Expanded(
                child: Text('${_channels.length} canales únicos · '
                    '${_selectedChannels.length} seleccionados'),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _selectedChannels.addAll(visible.map((item) => item.key));
                }),
                child: const Text('Seleccionar visibles'),
              ),
              TextButton(
                onPressed: () => setState(_selectedChannels.clear),
                child: const Text('Limpiar'),
              ),
            ]),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final item = visible[index];
                final channel = item.value;
                return CheckboxListTile(
                  value: _selectedChannels.contains(item.key),
                  onChanged: (selected) => setState(() {
                    if (selected == true) {
                      _selectedChannels.add(item.key);
                    } else {
                      _selectedChannels.remove(item.key);
                    }
                  }),
                  title: Text(channel.entry.name),
                  subtitle: Text('${channel.entry.group} · '
                      '${channel.options.length} enlaces · '
                      '${channel.sourceCount} listas'),
                  secondary: channel.entry.logo.isEmpty
                      ? const Icon(Icons.live_tv)
                      : Image.network(channel.entry.logo,
                          width: 48,
                          height: 48,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) =>
                              const Icon(Icons.live_tv)),
                );
              },
            ),
          ),
        ] else
          Expanded(
            child: Center(
              child: Text(_loading
                  ? 'Agrupando canales…'
                  : 'Elige las listas y pulsa «Cargar canales».'),
            ),
          ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: _loaded && _selectedChannels.isNotEmpty ? _save : null,
            icon: const Icon(Icons.playlist_add_check),
            label: Text('Crear lista única (${_selectedChannels.length})'),
          ),
        ),
      ),
    );
  }
}
