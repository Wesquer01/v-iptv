/// Busca por nome em TODA uma seção (TV ao vivo, Filmes ou Séries), sem precisar saber a categoria.
///
/// - [searchKey]: minúsculas, sem acento e sem pontuação ("Ação!" -> "acao").
/// - [searchCatalog]: acha os itens que têm TODAS as palavras digitadas, com os mais parecidos primeiro.
/// - [SearchEntry]: o mínimo de cada item para mostrar na lista e abrir (nada de usuário/senha/URL).
library;

import '../xtream/xtream_models.dart';

enum SearchKind { live, movie, series }

const _accentFrom = 'áàâãäåéèêëíìîïóòôõöúùûüçñýÿ';
const _accentTo = 'aaaaaaeeeeiiiiooooouuuucnyy';

/// Texto pronto para comparar: minúsculas, sem acentos, só letras/números separados por um espaço.
String searchKey(String s) {
  final b = StringBuffer();
  var pendingSpace = false;
  for (final rune in s.toLowerCase().runes) {
    var ch = String.fromCharCode(rune);
    final i = _accentFrom.indexOf(ch);
    if (i >= 0) ch = _accentTo[i];
    final c = ch.codeUnitAt(0);
    final isAlnum = ch.length == 1 && ((c >= 0x61 && c <= 0x7a) || (c >= 0x30 && c <= 0x39));
    // Outras letras (grego, japonês, emoji...) entram como estão; pontuação vira separador.
    final keep = isAlnum || (rune > 0x7f && i < 0 && !_isPunctuation(rune));
    if (!keep) {
      pendingSpace = b.isNotEmpty;
      continue;
    }
    if (pendingSpace) {
      b.write(' ');
      pendingSpace = false;
    }
    b.write(ch);
  }
  return b.toString();
}

bool _isPunctuation(int rune) =>
    (rune >= 0x2000 && rune <= 0x206f) || // pontuação geral (– — “ ” • …)
    (rune >= 0x3000 && rune <= 0x303f) || // pontuação japonesa/chinesa
    rune == 0x00a0 || // espaço não separável
    (rune >= 0x00a1 && rune <= 0x00bf) || // ¡ « » ° ´ · ¿ etc.
    rune == 0x00d7 ||
    rune == 0x00f7;

/// Um item que pode ser achado pela busca.
class SearchEntry {
  SearchEntry({
    required this.kind,
    required this.id,
    required this.name,
    this.categoryId,
    this.image,
    this.rating,
    this.extension,
    this.number,
  });

  factory SearchEntry.fromMovie(XtreamMovie m) => SearchEntry(
        kind: SearchKind.movie,
        id: m.streamId,
        name: m.name,
        categoryId: m.categoryId,
        image: m.icon,
        rating: m.rating,
        extension: m.containerExtension,
      );

  factory SearchEntry.fromSeries(XtreamSeries s) => SearchEntry(
        kind: SearchKind.series,
        id: s.seriesId,
        name: s.name,
        categoryId: s.categoryId,
        image: s.cover,
        rating: s.rating,
      );

  factory SearchEntry.fromLive(XtreamLiveStream c) => SearchEntry(
        kind: SearchKind.live,
        id: c.streamId,
        name: c.name,
        categoryId: c.categoryId,
        image: c.icon,
        number: c.number,
      );

  final SearchKind kind;
  final String id;
  final String name;
  final String? categoryId;
  final String? image;
  final double? rating;

  /// Filme: extensão do arquivo (mp4, mkv...), necessária para tocar.
  final String? extension;

  /// Canal: número na lista.
  final int? number;

  /// Nome já preparado para comparar (calculado uma vez só).
  late final String key = searchKey(name);

  XtreamMovie toMovie() => XtreamMovie(
      streamId: id, name: name, icon: image, rating: rating, containerExtension: extension, categoryId: categoryId);

  XtreamSeries toSeries() => XtreamSeries(seriesId: id, name: name, cover: image, rating: rating, categoryId: categoryId);

  /// Formato compacto para guardar no aparelho (SQLite no Windows/Android, IndexedDB na TV LG).
  Map<String, Object?> toMap() => {
        'k': kind.name,
        'i': id,
        'n': name,
        'c': ?categoryId,
        'img': ?image,
        'r': ?rating,
        'x': ?extension,
        'no': ?number,
      };

  /// Nulo se o registro estiver incompleto (ex.: cópia antiga ou corrompida).
  static SearchEntry? fromMap(Map<String, Object?> m) {
    final kind = SearchKind.values.asNameMap()[m['k']];
    final id = m['i'], name = m['n'];
    if (kind == null || id is! String || name is! String) return null;
    final r = m['r'], no = m['no'];
    return SearchEntry(
      kind: kind,
      id: id,
      name: name,
      categoryId: m['c'] is String ? m['c'] as String : null,
      image: m['img'] is String ? m['img'] as String : null,
      rating: r is num ? r.toDouble() : null,
      extension: m['x'] is String ? m['x'] as String : null,
      number: no is num ? no.toInt() : null,
    );
  }
}

/// Itens cujo nome contém TODAS as palavras de [query] (em qualquer ordem), do mais parecido ao menos:
///   1. nome igual ao digitado;  2. nome começa com o digitado;
///   3. cada palavra digitada começa uma palavra do nome;  4. o resto.
/// Empate: nome mais curto primeiro, depois ordem alfabética. Busca vazia = nenhum resultado.
List<SearchEntry> searchCatalog(Iterable<SearchEntry> entries, String query, {int limit = 200}) {
  final q = searchKey(query);
  if (q.isEmpty) return const [];
  final words = q.split(' ');
  final scored = <(int, SearchEntry)>[];
  for (final e in entries) {
    final key = e.key;
    var all = true;
    for (final w in words) {
      if (!key.contains(w)) {
        all = false;
        break;
      }
    }
    if (!all) continue;
    final int score;
    if (key == q) {
      score = 0;
    } else if (key.startsWith(q)) {
      score = 1;
    } else if (words.every((w) => key.startsWith(w) || key.contains(' $w'))) {
      score = 2;
    } else {
      score = 3;
    }
    scored.add((score, e));
  }
  scored.sort((a, b) {
    final s = a.$1.compareTo(b.$1);
    if (s != 0) return s;
    final l = a.$2.key.length.compareTo(b.$2.key.length);
    if (l != 0) return l;
    return a.$2.key.compareTo(b.$2.key);
  });
  return [for (final s in scored.take(limit)) s.$2];
}
