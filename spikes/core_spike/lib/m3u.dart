/// Leitor de listas M3U/M3U8 (formato "Extended M3U" usado por IPTV).
///
/// REGRA: este arquivo é Dart puro — sem dart:io, sem Flutter — para poder ser
/// compilado também para JavaScript (LG webOS).
///
/// Lê linha a linha (em fluxo): nunca precisa ter o arquivo inteiro na memória.
library;

import 'dart:async';
import 'dart:convert';

enum ContentKind { live, movie, series, unknown }

class M3uEntry {
  M3uEntry({
    required this.title,
    required this.url,
    this.duration,
    this.tvgId,
    this.tvgName,
    this.logo,
    this.group,
    this.kind = ContentKind.unknown,
    this.extraAttrs = const {},
  });

  final String title;
  final String url;
  final double? duration;
  final String? tvgId;
  final String? tvgName;
  final String? logo;
  final String? group;
  final ContentKind kind;

  /// Atributos não reconhecidos (ex.: catchup, tvg-shift), preservados.
  final Map<String, String> extraAttrs;

  @override
  String toString() => 'M3uEntry($title, group: $group, kind: ${kind.name})';
}

class M3uHeader {
  /// Endereço do guia EPG declarado no cabeçalho (url-tvg / x-tvg-url).
  String? epgUrl;
  bool sawHeader = false;
}

/// Estatísticas de problemas encontrados (listas reais costumam ter erros).
class M3uIssues {
  int entriesWithoutUrl = 0;
  int urlsWithoutExtinf = 0;
  int malformedExtinf = 0;
}

/// Parser incremental: alimente com [addLine]; cada item completo vai para [onEntry].
class M3uParser {
  M3uParser(this.onEntry);

  final void Function(M3uEntry) onEntry;
  final header = M3uHeader();
  final issues = M3uIssues();

  // Nomes de grupo se repetem milhares de vezes: guardar uma única cópia
  // de cada texto economiza memória em listas grandes.
  final Map<String, String> _intern = {};

  _PendingInfo? _pending;
  String? _pendingExtGrp;
  bool _first = true;

  String _i(String s) => _intern.putIfAbsent(s, () => s);

  void addLine(String raw) {
    var line = raw;
    if (_first) {
      _first = false;
      if (line.startsWith('﻿')) line = line.substring(1); // BOM
    }
    line = line.trim();
    if (line.isEmpty) return;

    if (line.startsWith('#')) {
      if (_startsWithIgnoreCase(line, '#EXTM3U')) {
        header.sawHeader = true;
        final attrs = _parseAttributes(line, 7, null);
        header.epgUrl ??= attrs['url-tvg'] ?? attrs['x-tvg-url'];
      } else if (_startsWithIgnoreCase(line, '#EXTINF:')) {
        if (_pending != null) issues.entriesWithoutUrl++;
        _pending = _parseExtinf(line);
      } else if (_startsWithIgnoreCase(line, '#EXTGRP:')) {
        _pendingExtGrp = line.substring(8).trim();
      }
      // Outras diretivas (#EXTVLCOPT, #KODIPROP...) são ignoradas por enquanto.
      return;
    }

    // Linha que não começa com # = URL do item.
    final p = _pending;
    if (p == null) {
      issues.urlsWithoutExtinf++;
      return;
    }
    final attrs = p.attrs;
    final group = attrs.remove('group-title') ?? _pendingExtGrp;
    final tvgName = attrs.remove('tvg-name');
    onEntry(M3uEntry(
      title: p.title.isNotEmpty ? p.title : (tvgName ?? line),
      url: line,
      duration: p.duration,
      tvgId: _emptyToNull(attrs.remove('tvg-id')),
      tvgName: _emptyToNull(tvgName),
      logo: _emptyToNull(attrs.remove('tvg-logo')),
      group: group == null || group.isEmpty ? null : _i(group),
      kind: detectKind(line),
      extraAttrs: attrs.isEmpty ? const {} : attrs,
    ));
    _pending = null;
    _pendingExtGrp = null;
  }

  /// Chamar ao final do arquivo.
  void close() {
    if (_pending != null) issues.entriesWithoutUrl++;
    _pending = null;
  }

  _PendingInfo _parseExtinf(String line) {
    // #EXTINF:<duração> <atributos>,<título>
    var i = 8;
    final n = line.length;
    final durStart = i;
    while (i < n) {
      final c = line.codeUnitAt(i);
      if (c == _space || c == _comma || c == _tab) break;
      i++;
    }
    final duration = double.tryParse(line.substring(durStart, i));
    final titleOut = _TitleOut();
    final attrs = _parseAttributes(line, i, titleOut);
    if (titleOut.title == null) issues.malformedExtinf++;
    return _PendingInfo(duration, attrs, titleOut.title ?? '');
  }

  /// Lê pares chave="valor" a partir de [start]. Se [titleOut] não for nulo,
  /// a primeira vírgula fora de aspas marca o início do título.
  Map<String, String> _parseAttributes(String line, int start, _TitleOut? titleOut) {
    final attrs = <String, String>{};
    var i = start;
    final n = line.length;
    while (i < n) {
      final c = line.codeUnitAt(i);
      if (c == _space || c == _tab) {
        i++;
        continue;
      }
      if (c == _comma) {
        if (titleOut != null) titleOut.title = line.substring(i + 1).trim();
        return attrs;
      }
      // chave
      final keyStart = i;
      while (i < n) {
        final k = line.codeUnitAt(i);
        if (k == _equals || k == _space || k == _comma) break;
        i++;
      }
      final key = line.substring(keyStart, i).toLowerCase();
      if (i >= n || line.codeUnitAt(i) != _equals) {
        continue; // palavra solta sem valor: ignora
      }
      i++; // pula '='
      String value;
      if (i < n && line.codeUnitAt(i) == _quote) {
        final close = line.indexOf('"', i + 1);
        if (close < 0) {
          value = line.substring(i + 1);
          i = n;
        } else {
          value = line.substring(i + 1, close);
          i = close + 1;
        }
      } else {
        final vStart = i;
        while (i < n) {
          final v = line.codeUnitAt(i);
          if (v == _space || v == _comma) break;
          i++;
        }
        value = line.substring(vStart, i);
      }
      if (key.isNotEmpty) attrs[key] = value.trim();
    }
    return attrs;
  }
}

/// Descobre o tipo pelo endereço (padrão das listas geradas por painéis Xtream).
ContentKind detectKind(String url) {
  final u = url.toLowerCase();
  if (u.contains('/movie/')) return ContentKind.movie;
  if (u.contains('/series/')) return ContentKind.series;
  if (u.contains('/live/')) return ContentKind.live;
  final q = u.indexOf('?');
  final path = q >= 0 ? u.substring(0, q) : u;
  if (path.endsWith('.ts') || path.endsWith('.m3u8')) return ContentKind.live;
  if (path.endsWith('.mp4') || path.endsWith('.mkv') || path.endsWith('.avi')) {
    return ContentKind.movie;
  }
  return ContentKind.unknown;
}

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

/// Lê uma lista inteira já em memória (listas pequenas / testes).
List<M3uEntry> parseM3uString(String text) {
  final out = <M3uEntry>[];
  final p = M3uParser(out.add);
  for (final line in const LineSplitter().convert(text)) {
    p.addLine(line);
  }
  p.close();
  return out;
}

/// Lê uma lista em fluxo a partir de bytes (rede ou arquivo), sem carregá-la inteira.
/// Bytes UTF-8 inválidos são tolerados (listas reais às vezes têm).
Stream<M3uEntry> parseM3uBytes(Stream<List<int>> bytes, {void Function(M3uParser)? onDone}) {
  final controller = StreamController<M3uEntry>(sync: true);
  final parser = M3uParser(controller.add);
  bytes
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())
      .listen(parser.addLine,
          onError: controller.addError,
          onDone: () {
            parser.close();
            onDone?.call(parser);
            controller.close();
          },
          cancelOnError: true);
  return controller.stream;
}

class _PendingInfo {
  _PendingInfo(this.duration, this.attrs, this.title);
  final double? duration;
  final Map<String, String> attrs;
  final String title;
}

class _TitleOut {
  String? title;
}

const _space = 0x20, _tab = 0x09, _comma = 0x2C, _equals = 0x3D, _quote = 0x22;

/// Compara o início sem criar textos novos (prefix deve estar em MAIÚSCULAS).
bool _startsWithIgnoreCase(String s, String prefix) {
  if (s.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    var c = s.codeUnitAt(i);
    if (c >= 0x61 && c <= 0x7A) c -= 0x20; // a-z -> A-Z
    if (c != prefix.codeUnitAt(i)) return false;
  }
  return true;
}

String? _emptyToNull(String? s) => (s == null || s.isEmpty) ? null : s;
