import 'package:flutter_test/flutter_test.dart';
import 'package:netfelix/library_cards.dart';
import 'package:netfelix/library_taxonomy.dart';
import 'package:netfelix/models.dart';

LibraryCard card(String title, String group, {bool grouped = false}) =>
    LibraryCard(
      title: title,
      subtitle: group,
      options: [MediaEntry(name: title, url: 'https://example.org/video')],
      grouped: grouped,
    );

void main() {
  test('el grupo declarado prevalece sobre el nombre de la lista', () {
    final channel = card('AFG: Afghan Theatre TV', 'ASIA | AFGHANISTAN');
    expect(
        LibraryTaxonomy.section(channel, 'Lista de cine'), LibrarySection.tv);
    expect(LibraryTaxonomy.country(channel), 'Afganistán');
  });

  test('clasifica deportes, películas y series', () {
    expect(LibraryTaxonomy.topic(card('Canal', 'ES | LALIGA VIP'), ''),
        'Deportes');
    expect(LibraryTaxonomy.section(card('Opción 1', 'Películas'), ''),
        LibrarySection.movies);
    expect(LibraryTaxonomy.section(card('Capítulo', 'Series'), ''),
        LibrarySection.series);
  });

  test('reconoce películas por su año o su plataforma', () {
    final film = card('Hellboy (2019)', 'AMAZON | Mystery And Thriller');
    expect(LibraryTaxonomy.section(film, 'Lista 01'), LibrarySection.movies);
    expect(LibraryTaxonomy.topic(film, 'Lista 01'), 'Cine');
    expect(LibraryTaxonomy.section(card('USA: ESPN 2', 'USA VIP'), ''),
        LibrarySection.tv);
    expect(
        LibraryTaxonomy.topic(card('USA: ESPN 2', 'USA VIP'), ''), 'Deportes');
  });

  test('reconoce el país con independencia del tema', () {
    String? country(String title, String group) =>
        LibraryTaxonomy.country(card(title, group));
    expect(country('PE: Genios TV', 'LAME | PERU VIP'), 'Perú');
    expect(country('BH: Hayat', 'EU | BOSNIA VIP'), 'Bosnia');
    expect(country('AR-EG: CBC', 'ARAB VIP NEW'), 'Mundo árabe');
    expect(country('ES: La 1', ''), 'España');
    expect(country('Kanal 5', 'PL | OGÓLNYL VIP'), 'Polonia');
    expect(country('ES: DAZN 1', 'ES | TOP CANALES VIP'), 'España');
    expect(country('IN: Star Plus', 'ASIA | INDIA VIP'), 'India');
    expect(country('KR: KBS', 'ASIA | KOREA VIP'), 'Corea');
    expect(country('XXX: Canal', 'XXX | VIP 18+'), isNull);
  });

  test('separa el contenido para adultos', () {
    String theme(String title, String group) =>
        LibraryTaxonomy.topic(card(title, group), 'Lista 01');
    expect(theme('XXX: Canal', 'XXX | VIP 18+'), 'XXX');
    expect(theme('Canal (2008)', 'XXX 18+'), 'XXX');
    expect(theme('Canal', 'Adultos'), 'XXX');
    expect(theme('xXx (2002)', 'Acción'), 'Cine');
    expect(theme('Adult Swim', 'USA VIP'), isNot('XXX'));
  });

  test('deduce el tema por el nombre del canal', () {
    String theme(String title) =>
        LibraryTaxonomy.topic(card(title, 'USA VIP'), 'Lista 01');
    expect(theme('USA: NCAAF 127'), 'Deportes');
    expect(theme('UK: Sky Sport News'), 'Deportes');
    expect(theme('USA: ABC LITTLE ROCK KATV'), 'Generalistas');
    expect(theme('USA: CBS NEWS NEW YORK'), 'Noticias');
    expect(theme('AR: SAUDI QURAN'), 'Religión');
    expect(theme('PL: ESKA TV'), 'Música');
    expect(theme('AR: BEIN SPORTS 4'), 'Deportes');
    expect(theme('AR: BEIN DREAMWORKS'), 'Infantil');
    // «Entretenimiento» como grupo es menos preciso que el nombre.
    expect(LibraryTaxonomy.topic(card('PT: SYFY', 'PT | ENTRETENIMENTO'), ''),
        'Series');
    expect(LibraryTaxonomy.topic(card('PT: Zeta', 'PT | ENTRETENIMENTO'), ''),
        'Entretenimiento');
    expect(theme('UK: TRANSPORT TV'), 'Otros');
  });

  test('ordena los temas con los del usuario antes de Otros', () {
    expect(LibraryTaxonomy.ordered(['Otros', 'Toros', 'XXX', 'Cine']),
        ['Cine', 'XXX', 'Toros', 'Otros']);
  });

  test('no inventa un tema cuando faltan datos', () {
    expect(LibraryTaxonomy.topic(card('Zeta', ''), 'Lista 01'), 'Otros');
  });
}
