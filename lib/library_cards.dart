import 'combined_channels.dart';
import 'library_taxonomy.dart';
import 'models.dart';

/// Ficha original de una lista que forma parte de una ficha unificada.
class CardPart {
  const CardPart(this.source, this.card);
  final PlaylistSource source;
  final LibraryCard card;
}

class LibraryCard {
  LibraryCard({
    required this.title,
    required this.subtitle,
    required this.options,
    required this.grouped,
    this.isChannel = false,
    this.section,
    this.theme,
    this.country,
    this.parts = const [],
  });

  final String title;
  final String subtitle;
  final List<MediaEntry> options;
  final bool grouped;

  /// Canal cuyos enlaces repetidos se han unido por nombre.
  final bool isChannel;

  /// Clasificación ya calculada; solo en fichas unificadas.
  final LibrarySection? section;
  final String? theme;
  final String? country;

  /// Fichas de cada lista que se han unido; vacío si es de una sola lista.
  final List<CardPart> parts;

  late final String searchText = CombinedChannels.plain({
    title,
    subtitle,
    for (final option in options) option.name,
  }.join('\n'));

  MediaEntry get primary {
    for (final option in options) {
      if (RegExp(r'^(opci[oó]n|option)\s*1\b', caseSensitive: false)
          .hasMatch(option.name.trim())) {
        return option;
      }
    }
    for (final option in options) {
      if (!option.name.toLowerCase().contains('trailer')) return option;
    }
    return options.first;
  }

  List<MediaEntry> get alternatives =>
      options.where((option) => !identical(option, primary)).toList();

  /// Opciones del menú. En un canal salen todas, numeradas y con su origen,
  /// porque suelen llamarse igual.
  List<(MediaEntry, String)> get menuOptions {
    if (options.length < 2) return const [];
    if (!isChannel && parts.length < 2) {
      return [for (final option in alternatives) (option, option.name)];
    }
    return [
      for (final (index, option) in options.indexed)
        (
          option,
          'Opción ${index + 1} · ${option.name} · '
              '${option.source.isNotEmpty ? option.source : Uri.tryParse(option.url)?.host ?? ''}'
        )
    ];
  }

  String get poster {
    for (final option in options) {
      if (option.logo.isNotEmpty) return option.logo;
    }
    return '';
  }

  /// [query] debe venir de [CombinedChannels.plain].
  bool matches(String query) => searchText.contains(query);
}

List<LibraryCard> buildLibraryCards(
  List<MediaEntry> entries, {
  required bool groupW3uOptions,
  String sourceName = '',
  bool onlyChannels = false,
}) {
  final source = PlaylistSource(name: sourceName, url: '');
  final keys = [for (final entry in entries) CombinedChannels.key(entry.name)];
  final repeats = <String, int>{};
  for (final key in keys) {
    repeats[key] = (repeats[key] ?? 0) + 1;
  }
  final channels = <String, LibraryCard>{};
  final cards = <LibraryCard>[];
  final grouped = <String, LibraryCard>{};
  final optionName =
      RegExp(r'^(opci[oó]n|option)\s*\d+\b', caseSensitive: false);

  for (final (index, entry) in entries.indexed) {
    final title = entry.group.trim();
    final isAlternative = optionName.hasMatch(entry.name.trim()) ||
        entry.name.toLowerCase().contains('trailer');
    if (groupW3uOptions && title.isNotEmpty && isAlternative) {
      final key = title.toLowerCase();
      final card = grouped.putIfAbsent(key, () {
        final created = LibraryCard(
          title: title,
          subtitle: '',
          options: [],
          grouped: true,
        );
        cards.add(created);
        return created;
      });
      card.options.add(entry);
    } else if (repeats[keys[index]]! > 1 &&
        !CombinedChannels.isGenericName(keys[index]) &&
        (onlyChannels ||
            LibraryTaxonomy.hasYear(entry.name) ||
            CombinedChannels.isChannel(entry, source))) {
      final card = channels.putIfAbsent(keys[index], () {
        final created = LibraryCard(
          title: entry.name,
          subtitle: entry.group,
          options: [],
          grouped: false,
          isChannel: true,
        );
        cards.add(created);
        return created;
      });
      if (card.options.every((option) => option.url != entry.url)) {
        card.options.add(entry);
      }
    } else {
      cards.add(LibraryCard(
        title: entry.name,
        subtitle: entry.group,
        options: [entry],
        grouped: false,
      ));
    }
  }
  return cards;
}
