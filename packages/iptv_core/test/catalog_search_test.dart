import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

SearchEntry movie(String id, String name) => SearchEntry(kind: SearchKind.movie, id: id, name: name);

List<String> names(List<SearchEntry> r) => [for (final e in r) e.name];

void main() {
  group('searchKey', () {
    test('minúsculas, sem acento, sem pontuação', () {
      expect(searchKey('One Piece: Stampede!'), 'one piece stampede');
      expect(searchKey('AÇÃO  e   Aventura'), 'acao e aventura');
      expect(searchKey('Pokémon – O Filme'), 'pokemon o filme');
      expect(searchKey('  [4K] Coração/Valente  '), '4k coracao valente');
      expect(searchKey("Grey's Anatomy"), 'grey s anatomy');
    });

    test('outras escritas (japonês etc.) são mantidas', () {
      expect(searchKey('ワンピース'), 'ワンピース');
      expect(searchKey('Ñandú'), 'nandu');
    });
  });

  group('searchCatalog', () {
    final all = [
      movie('1', 'Barco: One Piece especial'),
      movie('2', 'One Piece Film Red'),
      movie('3', 'One Piece'),
      movie('4', 'Naruto'),
      movie('5', 'Xone Xpiece'),
      movie('6', 'ONE PIECE: Stampede'),
    ];

    test('acha em qualquer categoria, com as palavras em qualquer ordem', () {
      expect(names(searchCatalog(all, 'piece one')).toSet(),
          {'Barco: One Piece especial', 'One Piece Film Red', 'One Piece', 'Xone Xpiece', 'ONE PIECE: Stampede'});
      expect(searchCatalog(all, 'naruto').single.id, '4');
      expect(searchCatalog(all, 'bleach'), isEmpty);
    });

    test('mais parecidos primeiro: igual, começa com, palavras inteiras, o resto', () {
      expect(names(searchCatalog(all, 'One Piece')), [
        'One Piece', // igual
        'One Piece Film Red', // começa com (mesmo tamanho: ordem alfabética)
        'ONE PIECE: Stampede', // começa com
        'Barco: One Piece especial', // palavras inteiras
        'Xone Xpiece', // só contém
      ]);
    });

    test('sem acento e sem maiúscula', () {
      final r = searchCatalog([movie('1', 'Ação Total'), movie('2', 'Acao Final')], 'ACÃO');
      expect(names(r), ['Acao Final', 'Ação Total']);
    });

    test('busca vazia ou só pontuação não mostra nada; limite de resultados', () {
      expect(searchCatalog(all, ''), isEmpty);
      expect(searchCatalog(all, '  :!  '), isEmpty);
      expect(searchCatalog(all, 'piece', limit: 2), hasLength(2));
    });

    test('lista grande (50 mil itens) responde rápido', () {
      final big = [for (var i = 0; i < 50000; i++) movie('$i', 'Filme número $i da coleção')];
      big.add(movie('x', 'One Piece'));
      for (final e in big) {
        e.key; // o índice já guarda a chave pronta
      }
      final sw = Stopwatch()..start();
      final r = searchCatalog(big, 'one piece');
      sw.stop();
      expect(r.single.id, 'x');
      expect(sw.elapsedMilliseconds, lessThan(500));
    });
  });

  group('SearchEntry', () {
    test('guardar e ler de volta (formato compacto)', () {
      final e = SearchEntry.fromMovie(const XtreamMovie(
          streamId: '55', name: 'Filme', icon: 'http://img/x.jpg', rating: 7.5, containerExtension: 'mkv', categoryId: '10'));
      final back = SearchEntry.fromMap(e.toMap())!;
      expect(back.kind, SearchKind.movie);
      expect(back.toMovie().containerExtension, 'mkv');
      expect(back.toMovie().rating, 7.5);
      expect(back.categoryId, '10');
      expect(SearchEntry.fromMap({'k': 'movie', 'n': 'sem id'}), isNull);
      expect(SearchEntry.fromMap({'k': 'outro', 'i': '1', 'n': 'x'}), isNull);
    });

    test('série e canal', () {
      final s = SearchEntry.fromSeries(const XtreamSeries(seriesId: '9', name: 'One Piece', cover: 'c.jpg'));
      expect(s.toSeries().cover, 'c.jpg');
      final c = SearchEntry.fromMap(SearchEntry.fromLive(
              const XtreamLiveStream(streamId: '3', name: 'Canal', number: 12, categoryIds: [], hasArchive: false))
          .toMap())!;
      expect(c.kind, SearchKind.live);
      expect(c.number, 12);
    });
  });
}
