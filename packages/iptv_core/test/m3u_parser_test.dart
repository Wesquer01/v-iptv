import 'dart:convert';

import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

import 'support/synthetic_m3u.dart';

// Calculado no Windows (Dart VM) em 10/11/2026; o teste em JavaScript precisa dar o mesmo.
const _checksum1000 = 954153059;

void main() {
  test('lê cabeçalho com EPG e itens básicos', () {
    final p = <M3uEntry>[];
    final parser = M3uParser(p.add);
    for (final l in const LineSplitter().convert(
        '#EXTM3U url-tvg="http://epg.invalid/guia.xml"\n'
        '#EXTINF:-1 tvg-id="globo.br" tvg-name="Globo HD" tvg-logo="http://x.invalid/g.png" group-title="Abertos",Globo HD\n'
        'http://s.invalid:80/live/u/p/1.ts\n')) {
      parser.addLine(l);
    }
    parser.close();
    expect(parser.header.epgUrl, 'http://epg.invalid/guia.xml');
    expect(p, hasLength(1));
    expect(p[0].title, 'Globo HD');
    expect(p[0].tvgId, 'globo.br');
    expect(p[0].logo, 'http://x.invalid/g.png');
    expect(p[0].group, 'Abertos');
    expect(p[0].kind, ContentKind.live);
    expect(p[0].duration, -1);
  });

  test('vírgula dentro de atributo entre aspas não corta o título', () {
    final e = parseM3uString(
        '#EXTM3U\n#EXTINF:-1 group-title="Filmes, Ação",Duro de Matar, Parte 2\nhttp://h.invalid/movie/u/p/9.mkv\n');
    expect(e.single.group, 'Filmes, Ação');
    expect(e.single.title, 'Duro de Matar, Parte 2');
    expect(e.single.kind, ContentKind.movie);
  });

  test('aceita BOM, CRLF, linhas vazias e maiúsculas/minúsculas', () {
    final e = parseM3uString(
        '﻿#EXTM3U\r\n\r\n#extinf:-1 TVG-ID="a",Canal A\r\nhttp://h.invalid/a.m3u8\r\n');
    expect(e.single.title, 'Canal A');
    expect(e.single.tvgId, 'a');
    expect(e.single.kind, ContentKind.live);
  });

  test('usa #EXTGRP quando não há group-title', () {
    final e = parseM3uString(
        '#EXTM3U\n#EXTINF:-1,Canal B\n#EXTGRP:Esportes\n#EXTVLCOPT:http-user-agent=X\nhttp://h.invalid/b.ts\n');
    expect(e.single.group, 'Esportes');
  });

  test('preserva atributos desconhecidos e valores sem aspas', () {
    final e = parseM3uString(
        '#EXTM3U\n#EXTINF:-1 catchup="default" catchup-days=7 tvg-shift=-3,Canal C\nhttp://h.invalid/series/u/p/3.mp4\n');
    expect(e.single.extraAttrs, {'catchup': 'default', 'catchup-days': '7', 'tvg-shift': '-3'});
    expect(e.single.kind, ContentKind.series);
  });

  test('conta problemas sem quebrar: URL sem EXTINF, EXTINF sem URL, sem título', () {
    final out = <M3uEntry>[];
    final p = M3uParser(out.add);
    for (final l in [
      '#EXTM3U',
      'http://solta.invalid/1.ts', // URL sem EXTINF
      '#EXTINF:-1,Sem URL', // seguido de outro EXTINF
      '#EXTINF:-1 tvg-name="Só nome"', // sem vírgula/título
      'http://h.invalid/2.ts',
    ]) {
      p.addLine(l);
    }
    p.close();
    expect(p.issues.urlsWithoutExtinf, 1);
    expect(p.issues.entriesWithoutUrl, 1);
    expect(p.issues.malformedExtinf, 1);
    expect(out.single.title, 'Só nome'); // cai para tvg-name
  });

  test('lista sem cabeçalho #EXTM3U ainda é lida', () {
    final e = parseM3uString('#EXTINF:-1,X\nhttp://h.invalid/x.ts\n');
    expect(e, hasLength(1));
  });

  test('leitura em fluxo dá o mesmo resultado que a leitura em memória', () async {
    final text = syntheticM3uLines(2000).join('\n');
    final mem = parseM3uString(text);
    final bytes = utf8.encode(text);
    // quebra em pedaços de tamanho estranho, cortando caracteres UTF-8 ao meio
    final chunks = <List<int>>[];
    for (var i = 0; i < bytes.length; i += 777) {
      chunks.add(bytes.sublist(i, i + 777 > bytes.length ? bytes.length : i + 777));
    }
    final streamed = await parseM3uBytes(Stream.fromIterable(chunks)).toList();
    expect(streamed.length, mem.length);
    for (var i = 0; i < mem.length; i++) {
      expect(streamed[i].title, mem[i].title);
      expect(streamed[i].group, mem[i].group);
      expect(streamed[i].url, mem[i].url);
    }
  });

  test('soma de verificação fixa: o mesmo valor no Windows e em JavaScript', () {
    // Valor obtido no teste de 10/11/2026 (Windows nativo e Node.js deram 428643121 para 100k).
    // Aqui usamos 1000 itens para o teste ser rápido; o valor é o mesmo em qualquer plataforma.
    final e = parseM3uString(syntheticM3uLines(1000).join('\n'));
    var sum = 0;
    for (final x in e) {
      sum = (sum + checksumEntry(x)) % 1000000007;
    }
    expect(sum, _checksum1000);
  });

  test('lista sintética: 2000 itens com tipos variados', () {
    final e = parseM3uString(syntheticM3uLines(2000).join('\n'));
    expect(e, hasLength(2000));
    final kinds = e.map((x) => x.kind).toSet();
    expect(kinds, containsAll([ContentKind.live, ContentKind.movie, ContentKind.series]));
  });
}
