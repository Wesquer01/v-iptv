/// Gerador de listas M3U SINTÉTICAS (falsas) para testes de desempenho.
/// Nenhum canal real; os endereços apontam para example.invalid.
/// Dart puro: roda no Windows e no navegador.
library;

import 'package:iptv_core/iptv_core.dart';

/// Soma de verificação simples (segura em JS: fica bem abaixo de 2^53), usada para
/// provar que Windows e JavaScript leem a mesma lista exatamente igual.
int checksumEntry(M3uEntry e) {
  var h = 0;
  for (final s in [e.title, e.url, e.group ?? '', e.logo ?? '', e.tvgId ?? '']) {
    for (var i = 0; i < s.length; i++) {
      h = (h * 31 + s.codeUnitAt(i)) % 1000000007;
    }
  }
  return (h + e.kind.index) % 1000000007;
}

/// Gera [count] itens: ~10% TV ao vivo, ~55% filmes, ~35% episódios de séries,
/// em ~450 grupos, com acentos e atributos parecidos com os de listas reais.
Iterable<String> syntheticM3uLines(int count, {int seed = 42}) sync* {
  var s = seed;
  int rnd(int max) {
    // Gerador determinístico (Park–Miller). ATENÇÃO: os produtos ficam abaixo de
    // 2^53 de propósito. Em JavaScript (webOS) todo número é double; um gerador com
    // multiplicações maiores (ex.: 1103515245) dá resultados DIFERENTES no Windows e
    // no navegador. Regra para o núcleo: nada de aritmética inteira acima de 2^53.
    s = (s * 48271) % 2147483647;
    return s % max;
  }

  const liveGroups = ['Notícias', 'Esportes', 'Filmes 24h', 'Infantil', 'Documentários', 'Música', 'Abertos', 'Variedades'];
  const genres = ['Ação', 'Comédia', 'Drama', 'Terror', 'Ficção Científica', 'Animação', 'Romance', 'Suspense', 'Aventura', 'Família'];
  yield '#EXTM3U url-tvg="http://example.invalid/xmltv.php?username=USER&password=PASS" x-tvg-url=""';
  for (var i = 0; i < count; i++) {
    final r = rnd(100);
    if (r < 10) {
      final g = '${liveGroups[rnd(liveGroups.length)]} ${rnd(40) + 1}';
      yield '#EXTINF:-1 tvg-id="canal$i.br" tvg-name="Canal Sintético $i HD" '
          'tvg-logo="http://example.invalid/logos/canal_$i.png" group-title="$g",Canal Sintético $i HD';
      yield 'http://example.invalid:8080/live/USER/PASS/$i.ts';
    } else if (r < 65) {
      final g = 'Filmes | ${genres[rnd(genres.length)]} ${rnd(20) + 1}';
      final year = 1970 + rnd(55);
      yield '#EXTINF:-1 tvg-id="" tvg-name="Filme Ação e Emoção nº $i ($year)" '
          'tvg-logo="http://example.invalid/images/posters/w600_and_h900_bestv2/poster_$i.jpg" '
          'group-title="$g",Filme Ação e Emoção nº $i ($year)';
      yield 'http://example.invalid:8080/movie/USER/PASS/$i.${rnd(3) == 0 ? 'mkv' : 'mp4'}';
    } else {
      final serie = rnd(3000);
      final g = 'Séries | ${genres[rnd(genres.length)]} ${rnd(20) + 1}';
      final t = rnd(8) + 1, e = rnd(24) + 1;
      final se = 'S${t.toString().padLeft(2, '0')} E${e.toString().padLeft(2, '0')}';
      yield '#EXTINF:-1 tvg-id="" tvg-name="Série Número $serie $se" '
          'tvg-logo="http://example.invalid/images/series/cover_$serie.jpg" '
          'group-title="$g",Série Número $serie $se';
      yield 'http://example.invalid:8080/series/USER/PASS/$i.mp4';
    }
  }
}
