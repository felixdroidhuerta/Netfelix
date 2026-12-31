class PlaylistSource {
  const PlaylistSource({required this.name, required this.url, this.logo = ''});
  final String name;
  final String url;
  final String logo;

  bool get isW3u => _path.endsWith('.w3u');

  /// Catálogo que se navega por secciones, sin una lista plana de enlaces.
  bool get isCatalog => _path.endsWith('.db');
  String get _path => Uri.tryParse(url)?.path.toLowerCase() ?? '';

  Map<String, String> toJson() => {'name': name, 'url': url, 'logo': logo};
  factory PlaylistSource.fromJson(Map<String, dynamic> json) => PlaylistSource(
        name: json['name'] as String? ?? '',
        url: json['url'] as String? ?? '',
        logo: json['logo'] as String? ?? '',
      );
}

class MediaEntry {
  const MediaEntry(
      {required this.name,
      required this.url,
      this.group = '',
      this.logo = '',
      this.source = ''});
  final String name;
  final String url;
  final String group;
  final String logo;

  /// Lista de la que procede, en las colecciones que unen varias.
  final String source;

  MediaEntry withSource(String value) =>
      MediaEntry(name: name, url: url, group: group, logo: logo, source: value);

  Map<String, String> toJson() => {
        'name': name,
        'url': url,
        'group': group,
        'logo': logo,
        if (source.isNotEmpty) 'source': source,
      };
  factory MediaEntry.fromJson(Map<String, dynamic> json) => MediaEntry(
        name: json['name'] as String? ?? '',
        url: json['url'] as String? ?? '',
        group: json['group'] as String? ?? '',
        logo: json['logo'] as String? ?? '',
        source: json['source'] as String? ?? '',
      );
}

class CatalogItem {
  const CatalogItem(
      {required this.name,
      this.url = '',
      this.image = '',
      this.children = const []});

  final String name;
  final String url;
  final String image;
  final List<CatalogItem> children;

  bool get isFolder => children.isNotEmpty;
}
