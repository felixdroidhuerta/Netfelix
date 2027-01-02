import 'channel_countries.dart';
import 'library_cards.dart';

enum LibrarySection { home, tv, movies, series, favorites }

class LibraryTaxonomy {
  static const other = 'Otros';
  static const adult = 'XXX';

  static const themeOptions = [
    'Generalistas',
    'Deportes',
    'Noticias',
    'Cine',
    'Series',
    'Entretenimiento',
    'Documentales',
    'Infantil',
    'Música',
    'Estilo de vida',
    'Religión',
    adult,
    other,
  ];

  /// Temas conocidos, después los creados por el usuario y al final «Otros».
  static List<String> ordered(Iterable<String> themes) {
    final present = themes.toSet();
    final custom = present.where((item) => !themeOptions.contains(item));
    return [
      ...themeOptions.where((item) => item != other && present.contains(item)),
      ...custom.toList()..sort(),
      if (present.contains(other)) other,
    ];
  }

  static final _marks = RegExp(r'[áàäâéèëêíìïîóòöôúùüûñ]');

  static String _plain(String value) => value.toLowerCase().replaceAllMapped(
        _marks,
        (match) => const {
          'á': 'a',
          'à': 'a',
          'ä': 'a',
          'â': 'a',
          'é': 'e',
          'è': 'e',
          'ë': 'e',
          'ê': 'e',
          'í': 'i',
          'ì': 'i',
          'ï': 'i',
          'î': 'i',
          'ó': 'o',
          'ò': 'o',
          'ö': 'o',
          'ô': 'o',
          'ú': 'u',
          'ù': 'u',
          'ü': 'u',
          'û': 'u',
          'ñ': 'n',
        }[match.group(0)]!,
      );

  static bool _has(String text, String pattern) =>
      RegExp(pattern, caseSensitive: false).hasMatch(text);

  static final _year = RegExp(r'\((?:19|20)\d\d\)');

  /// «Título (2024)» es la forma habitual de nombrar películas en las listas.
  static bool hasYear(String title) => _year.hasMatch(title);

  static LibrarySection section(LibraryCard card, String sourceName) {
    final metadata =
        _plain('${card.subtitle} ${card.grouped ? card.title : ''}');
    final source = _plain(sourceName);
    if (_has(metadata, r'\b(series?|temporada|episodios?|anime)\b')) {
      return LibrarySection.series;
    }
    if (_has(metadata,
        r'\b(cine|cinema|cinexin|sagas?|estrenos|peliculas?|films?|movies?|vod)\b')) {
      return LibrarySection.movies;
    }
    if (_has(metadata,
        r'\b(tv|television|canales?|live|directo|noticias|deportes|asia)\b')) {
      return LibrarySection.tv;
    }
    if (hasYear(card.title) ||
        _has(metadata, r'^(netflix|amazon|disney|hbo|apple|paramount)\s*\|')) {
      return LibrarySection.movies;
    }
    if (_has(source, r'\b(series?|anime)\b')) return LibrarySection.series;
    if (card.grouped ||
        _has(source, r'\b(cine|cinema|peliculas?|movies?|vod)\b')) {
      return LibrarySection.movies;
    }
    return LibrarySection.tv;
  }

  static String? country(LibraryCard card) =>
      ChannelCountries.find(_plain(card.title), _plain(card.subtitle));

  /// Tema según el grupo; si no lo aclara, según el nombre del canal, y por
  /// último según el nombre de la lista.
  static String topic(LibraryCard card, String sourceName) {
    final title = _plain(card.title);
    final group = _plain('${card.subtitle} ${card.grouped ? card.title : ''}');
    if (isAdult(title, group)) return adult;
    for (final (theme, pattern) in _groupRules) {
      if (pattern.hasMatch(group)) return theme;
    }
    if (hasYear(card.title)) return 'Cine';
    for (final (theme, pattern) in _titleRules) {
      if (pattern.hasMatch(title)) return theme;
    }
    if (_entertainmentGroup.hasMatch(group)) return 'Entretenimiento';
    final source = _plain(sourceName);
    for (final (theme, pattern) in _groupRules) {
      if (pattern.hasMatch(source)) return theme;
    }
    return other;
  }

  static bool isAdult(String title, String group) =>
      _adultGroup.hasMatch(_plain(group)) ||
      _adultTitle.hasMatch(_plain(title));

  static final _adultGroup =
      RegExp(r'\bxxx\b|\badultos?\b|\badults\b|18\s*\+|\+\s*18');
  static final _adultTitle = RegExp(
      r'^xxx\s*[:|]|\b(porn\w*|brazzers|hustler|penthouse|playboy|dorcel|redlight|hqporner)\b');

  static RegExp _words(String pattern) => RegExp('\\b(?:$pattern)\\b');

  static final _groupRules = [
    (
      'Deportes',
      _words(r'deportes?|sports?|esportes|sporttotal|futbol|football|laliga|'
          r'liga de campeones|baloncesto|bundesliga|ligue ?1|uefa|ufc|dazn|nba|'
          r'formula|formel 1|f1|motogp|ppv|events?|viaplay')
    ),
    (
      'Noticias',
      _words(r'noticias?|news|informativos?|information|nachrichten|notizie|'
          r'aktualno\S*')
    ),
    (
      'Documentales',
      _words(r'documentales?|documentary|documentaries|documentaire|'
          r'documentario|docu|doku|dokumentarni|dokumentalne')
    ),
    (
      'Infantil',
      _words(
          r'infantil(?:es)?|kids|ninos|dibujos|cartoon|kinder(?:en)?|bambini|'
          r'dzieci|deca|crian\S*|enfant')
    ),
    (
      'Música',
      _words(r'musica|music|radio|muzika|muziek|muzyka|musik|musique')
    ),
    ('Series', _words(r'series?|temporada|episodios?|anime')),
    (
      'Cine',
      _words(r'cine|cinema|cinexin|sagas?|estrenos|peliculas?|films?|filmski|'
          r'filmy|movies?|vod|drama|comedy|comedies|comedia|horror|terror|'
          r'thriller|suspense|romance|romantic|action|accion|adventure|'
          r'science fiction|mystery|crime|fantasy|western')
    ),
    ('Estilo de vida', _words(r'estilo de vida|lifestyle')),
  ];

  /// Este grupo es un cajón de sastre: el nombre del canal dice más.
  static final _entertainmentGroup =
      _words(r'entretenimiento|entretenimento|entertainment|intrattenimento|'
          r'divertissement|variedades?');

  /// Palabras y cadenas conocidas. El orden importa: «Sky Sport News» es de
  /// deportes y «Disney Cinema», de cine.
  static final _titleRules = [
    // Emisoras locales de EE. UU.: «ABC Little Rock KATV» no es de música.
    (
      'Generalistas',
      RegExp(r'^usa: (?:abc|nbc|cbs|fox|cw|pbs)\b(?!.*(?:news|sport)).*'
          r'\b[kw][a-z]{2,3}\d?$')
    ),
    (
      'Deportes',
      RegExp(r'(?<!tran|pas)sport|\b(?:'
          r'deportes?|futbol|futebol|football|fotbal\w*|fotboll|fussball|soccer|'
          r'la ?liga|liga|ligue ?1|bundesliga|serie a|epl|efl|spfl|champions|'
          r'campeones|uefa|fifa|ncaa\w*|w?nba|nfl|nhl|mlb|mls|ahl|whl|ufc|wwe|'
          r'aew|box(?:ing|eo)|fight\w*|mma|rugby\w*|cricket|tennis|golf\w*|'
          r'hockey|racing|motogp|formula|f1|nascar|dirtvision|drivers cam|'
          r'espn\w*|sony (?:six|ten)|champs|'
          r'bein(?!-tod| (?:dreamworks|movies|drama|series|gourmet|home|junior|box))|dazn|setanta|match|gol|olympic\w*|flo|floracing|darts|'
          r'equidia|tsn\d?|viaplay|events? ?\d*|ppv|tdn|tudn|tyc|cdf|acb|'
          r'red ?bull|triller|basket\w*|volley\w*|handball|al ?kass|ssc|stadium|'
          r'premiere clubes|(?:real madrid|barca|mufc|lfc) ?tv)\b|^br: ?premiere')
    ),
    (
      'Noticias',
      _words(r'\w*news\w*|noticias?|informativos?|cnn\w*|cnbc\w*|msnbc|'
          r'al ?jazz?eera|euronews|24 ?h(?:oras)?|bloomberg|france ?24|haber\w*|'
          r'vesti|nachrichten|info|bfm\w*|lci|tvn ?24|tgcom ?24|al ?arabiya|'
          r'al ?hadath|al ?[ei]kh?bari?y?a\w*|cgtn|i24\w*|c-?span\d?|parliament|senado|'
          r'congreso|senate|welt|phoenix|weather\w*|meteo\w*|aaj tak|ndtv|'
          r'court tv')
    ),
    (
      'Religión',
      _words(r'quran|qouran|coran|kuran|islam\w*|church|iglesia|catholic|'
          r'catolic\w*|christian(?! bale)|cristian\w*|ewtn|jesus|gospel|biblia|bible|'
          r'god ?tv|radio maria|makkah|mecca|madina|sunnah|diyanet|faith|'
          r'trinity|tbn|daystar|bhakti|sanskar|aastha|peace tv|al ?karma|'
          r'aghapy|coptic|3abn|enlace|jerusalem|hermon|noursat|nour|dios')
    ),
    (
      'Infantil',
      _words(
          r'nick\w*|hugo|animation|disney (?:channel|junior|jr|xd)|\w*cartoon\w*|boomerang|'
          r'\w*kids\w*|kidzone|baby\w*|junior|duck ?tv|minimax|\w*toons?\w*|'
          r'toonami|jim ?jam|gulli|tiji|piwi|karusel|clan|dreamworks|cbeebies|'
          r'cbbc|barbie|pokemon|peppa|paw patrol|spongebob|cocuk|minika|anime\w*|'
          r'naruto|dragon ball|crunchyroll|svt barn|kika|super rtl|majid|'
          r'strawberry shortcake|treehouse|mangas|tom (?:&|and) jerry')
    ),
    (
      'Cine',
      _words(
          r'cine\w*|kino\w*|kinema\w*|film\w*|movies?\w*|peliculas?|hbo\w*|cinemax|'
          r'showtime|starz\w*|tcm|amc|mgm\w*|aflam|epix|maxcro|hollywood|'
          r'bollywood|premieres?|thriller|horror|western|action|accion|encore|'
          r'tnt|paramount|golden|studio universal|sky store|crave|c more')
    ),
    (
      'Documentales',
      _words(r'documenta\w*|documentary|docu\w*|dokument\w*|doku|discovery|'
          r'national geographic|nat ?geo\w*|history\w*|historia|historie|'
          r'animal\w*|animaux|planeta|nature|natura|wild\w*|earth|science|'
          r'explorer?|investigation|crime|smithsonian|curiosity\w*|quest|'
          r'spektrum|da vinci|odisea|odyssey|outdoors?|fishing|hunting|military|'
          r'ushuaia|xplore|geographic')
    ),
    (
      'Música',
      _words(r'\w*music\w*|musica|musik|mu[sz]+[iy]k\w*|mtv\w*|vh1|vevo|trace|'
          r'stingray|mezzo|folk\w*|hits?|radio\w*|clubbing|dance|rock|jazz|'
          r'classica|4fun|kral|powerturk|number ?one|karaoke|concert|jukebox|'
          r'cmt|eska|disco|nuta|balkanika|mcm|nrj|bandamax|ritmoson|telehit|'
          r'now (?:70|80|90)s?')
    ),
    (
      'Estilo de vida',
      _words(r'food\w*|kitchen|cocina|gourmet|cucina|cuisine|travel\w*|trip|'
          r'viajes?|hgtv|home\w{0,5}|garden|garage\w*|fashion\w*|moda|tlc|'
          r'lifestyle|living|style|\w*shop\w*|qvc\w*|hsn|hse\d*|tienda|'
          r'compras|health|salud|wellness|yoga|agro\w*|rural|motor\w*|'
          r'magnolia|hobby')
    ),
    (
      'Series',
      _words(r'series?|drama\w*|\w*novelas?|dizi|axn|syfy|sci ?-?fi|warner|'
          r'universal|fxx?|star (?:channel|life|world)|fox (?:life|crime)|'
          r'hallmark|soap|diva|(?<!and )friends|sitcom|serije|hekayat|sony')
    ),
    (
      'Entretenimiento',
      RegExp(r'\b(?:comedy|humou?r|entertainment|entretenimiento|variety|'
          r'reality|bravo|vix|hulu|peacock|netflix|pluto|tbs|a&e|lifetime|'
          r'oxygen|bet|we ?tv|own|tru ?tv|comedia|show|fun|magic|paranormal|'
          r'dmax|ion|mystery|usa network|tlnovelas|galavision)\b|'
          r'\be!|\[s.{1,4}\+\]')
    ),
    (
      'Generalistas',
      _words(r'abc|nbc|cbs|fox|cw|pbs|ctv|cbc|telemundo|univision|bbc|itv\d?|'
          r'rtl\w*|sat\.? ?1|pro ?7|zdf|ard|das erste|wdr|ndr|mdr|swr|'
          r'kabel ?(?:eins|1)|vox|rai ?\d|canale ?5|italia ?1|rete ?4|la ?7|tf1|'
          r'france ?\d|f3|m6|tve|la ?[12]|antena ?3|cuatro|telecinco|la ?sexta|'
          r'tvp\d?|polsat|tvn|trt ?\d?|atv\d?|star tv|(?:euro|kanal) ?d|svt ?\d?|'
          r'tv ?\d{1,2}|dr ?\d|nrk ?\d?|yle ?\w*|npo ?\d?|sbs ?\d?|rtp ?\d?|'
          r'sic|tvi|ert ?\d?|hrt ?\d?|rts ?\d?|nova|prima|pro ?tv|btv|bnt ?\d?|'
          r'duna|orf ?\d?|srf|rtk|top channel|klan|vtv\d?|azteca|las estrellas|'
          r'caracol|rcn|globo|record|sbt|(?:canal|kanal|channel|tele) ?\d+|'
          r'mbc ?\d?|rtv\w*')
    ),
  ];
}
