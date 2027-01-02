import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'combined_channels.dart';
import 'library_cards.dart';
import 'library_taxonomy.dart';
import 'models.dart';
import 'unified_snapshot.dart';

/// Copia guardada de una lista, sin decodificar.
class CachedPlaylist {
  const CachedPlaylist(this.source, this.data, this.hidden,
      {required this.isLocal});
  final PlaylistSource source;
  final String data;
  final Set<String> hidden;
  final bool isLocal;
}

class UnifiedLibrary {
  /// Une las listas en otro hilo: con cientos de miles de enlaces tarda
  /// segundos y bloquearía la ventana.
  ///
  /// Con [snapshot] guarda además el resultado para el próximo arranque.
  static Future<List<LibraryCard>> load(List<CachedPlaylist> playlists,
          {File? snapshot, String signature = ''}) =>
      Isolate.run(() {
        final cards = build(playlists);
        if (snapshot != null) {
          try {
            UnifiedSnapshot.write(snapshot, signature, cards);
          } on FileSystemException {
            // Sin espacio se vuelve a unir la próxima vez.
          }
        }
        return cards;
      });

  static Future<List<LibraryCard>?> restore(
          File snapshot, String signature, Map<String, Set<String>> hidden) =>
      Isolate.run(() => UnifiedSnapshot.read(snapshot, signature, hidden));

  static List<LibraryCard> build(List<CachedPlaylist> playlists) {
    final merged = <String, List<CardPart>>{};
    final sections = <String, LibrarySection>{};
    for (final playlist in playlists) {
      final source = playlist.source;
      final List<LibraryCard> cards;
      try {
        final entries = <MediaEntry>[];
        for (final row in jsonDecode(playlist.data) as List) {
          final entry = MediaEntry.fromJson(row as Map<String, dynamic>);
          if (playlist.hidden.contains(entry.url)) continue;
          entries.add(_repaired(
              entry.source.isEmpty ? entry.withSource(source.name) : entry));
        }
        cards = buildLibraryCards(entries,
            groupW3uOptions: source.isW3u,
            sourceName: source.name,
            onlyChannels: playlist.isLocal);
      } catch (_) {
        // Una copia dañada no debe ocultar las demás listas.
        continue;
      }
      // La sección de una ficha suelta depende de su grupo, su lista y si el
      // título lleva año.
      final byGroup = <String, LibrarySection>{};
      for (final card in cards) {
        final section = playlist.isLocal
            ? LibrarySection.tv
            : card.grouped
                ? LibraryTaxonomy.section(card, source.name)
                : byGroup.putIfAbsent(
                    '${card.subtitle}\t${LibraryTaxonomy.hasYear(card.title)}',
                    () => LibraryTaxonomy.section(card, source.name));
        final title = CombinedChannels.key(card.title);
        // Fuera de TV el grupo también cuenta: hay episodios y películas
        // distintos con el mismo nombre, salvo que lleven el año.
        final byTitle = !CombinedChannels.isGenericName(title) &&
            (section == LibrarySection.tv ||
                section == LibrarySection.movies &&
                    LibraryTaxonomy.hasYear(card.title));
        final identity = byTitle
            ? '${section.name}\t$title'
            : '${section.name}\t$title\t${CombinedChannels.key(card.subtitle)}';
        merged.putIfAbsent(identity, () => []).add(CardPart(source, card));
        sections[identity] ??= section;
      }
    }
    return [
      for (final MapEntry(key: identity, value: parts) in merged.entries)
        _join(parts, sections[identity]!),
    ];
  }

  /// Las copias antiguas cortaban mal los nombres con comas y dejaban restos
  /// de atributos delante. Se corrige sin tener que descargarlas de nuevo.
  static MediaEntry _repaired(MediaEntry entry) {
    final cut = entry.name.lastIndexOf('",');
    if (cut < 0 || cut + 2 >= entry.name.length) return entry;
    return MediaEntry(
        name: entry.name.substring(cut + 2).trim(),
        url: entry.url,
        group: entry.group,
        logo: entry.logo,
        source: entry.source);
  }

  static LibraryCard _join(List<CardPart> parts, LibrarySection section) {
    final first = parts.first.card;
    final urls = <String>{};
    final options = [
      for (final part in parts)
        for (final option in part.card.options)
          if (urls.add(option.url)) option,
    ];
    var theme = LibraryTaxonomy.topic(first, parts.first.source.name);
    for (final part in parts.skip(1)) {
      // Otra lista puede dar un tema más preciso que «Generalistas».
      if (theme != LibraryTaxonomy.other && theme != 'Generalistas') break;
      if (part.card.subtitle == first.subtitle) continue;
      final next = LibraryTaxonomy.topic(part.card, part.source.name);
      if (next != LibraryTaxonomy.other) theme = next;
    }
    String? country;
    if (section == LibrarySection.tv) {
      for (final part in parts) {
        country = LibraryTaxonomy.country(part.card);
        if (country != null) break;
      }
    }
    return LibraryCard(
      title: first.title,
      subtitle: first.subtitle,
      options: options,
      grouped: first.grouped,
      isChannel: section == LibrarySection.tv,
      section: section,
      theme: theme,
      country: country,
      parts: parts,
    )..searchText;
  }
}
