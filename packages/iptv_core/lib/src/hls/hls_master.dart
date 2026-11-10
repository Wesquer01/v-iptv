/// Leitor de playlist HLS "master" (a que lista várias qualidades) — RFC 8216.
///
/// Motivo (decisão 0001): entregar a master direto ao libmpv faz o FFmpeg sondar
/// TODAS as qualidades antes de começar (50 s no teste). O app lê a master, escolhe
/// uma variante e entrega só ela ao player.
library;

/// Uma qualidade de vídeo (linha #EXT-X-STREAM-INF + URI da linha seguinte).
class HlsVariant {
  const HlsVariant({
    required this.uri,
    this.bandwidth,
    this.averageBandwidth,
    this.width,
    this.height,
    this.frameRate,
    this.codecs,
    this.audioGroup,
    this.subtitlesGroup,
  });

  final Uri uri;
  final int? bandwidth;
  final int? averageBandwidth;
  final int? width;
  final int? height;
  final double? frameRate;
  final String? codecs;
  final String? audioGroup;
  final String? subtitlesGroup;

  /// Banda usada para decidir (média, se informada; senão a de pico).
  int? get effectiveBandwidth => averageBandwidth ?? bandwidth;

  @override
  String toString() =>
      'HlsVariant(${width ?? '?'}x${height ?? '?'} @ ${bandwidth ?? '?'} bps, $uri)';
}

enum HlsMediaType { audio, subtitles, video, closedCaptions, unknown }

/// Faixa alternativa (#EXT-X-MEDIA): áudio em outro idioma, legendas etc.
class HlsMedia {
  const HlsMedia({
    required this.type,
    required this.groupId,
    required this.name,
    this.language,
    this.uri,
    this.isDefault = false,
    this.autoselect = false,
    this.forced = false,
  });

  final HlsMediaType type;
  final String groupId;
  final String name;
  final String? language;

  /// Nulo quando a faixa já vem embutida no vídeo da variante.
  final Uri? uri;
  final bool isDefault;
  final bool autoselect;
  final bool forced;
}

class HlsMasterPlaylist {
  const HlsMasterPlaylist({required this.variants, required this.media});

  /// Variantes na ordem do arquivo. Linhas #EXT-X-I-FRAME-STREAM-INF (só para
  /// miniaturas/avanço rápido) não entram aqui.
  final List<HlsVariant> variants;
  final List<HlsMedia> media;

  List<HlsMedia> mediaFor(HlsMediaType type, String? groupId) => [
        for (final m in media)
          if (m.type == type && groupId != null && m.groupId == groupId) m
      ];
}

/// Verdadeiro se o texto é uma playlist HLS master (e não uma playlist de segmentos).
bool isHlsMaster(String text) => text.contains('#EXT-X-STREAM-INF');

/// Lê uma playlist master. Retorna `null` se o texto não for uma master
/// (por exemplo, já é uma playlist de segmentos — pode ir direto ao player).
/// [baseUri] é o endereço de onde a playlist foi baixada (para resolver caminhos relativos).
HlsMasterPlaylist? parseHlsMaster(String text, Uri baseUri) {
  if (!isHlsMaster(text)) return null;
  final variants = <HlsVariant>[];
  final media = <HlsMedia>[];
  Map<String, String>? pendingStreamInf;

  for (final raw in text.split('\n')) {
    var line = raw.trim();
    if (line.startsWith('﻿')) line = line.substring(1);
    if (line.isEmpty) continue;

    if (line.startsWith('#EXT-X-STREAM-INF:')) {
      pendingStreamInf = parseHlsAttributes(line.substring(18));
    } else if (line.startsWith('#EXT-X-MEDIA:')) {
      final a = parseHlsAttributes(line.substring(13));
      final uri = a['URI'];
      media.add(HlsMedia(
        type: _mediaType(a['TYPE']),
        groupId: a['GROUP-ID'] ?? '',
        name: a['NAME'] ?? '',
        language: a['LANGUAGE'],
        uri: uri == null ? null : baseUri.resolve(uri),
        isDefault: a['DEFAULT'] == 'YES',
        autoselect: a['AUTOSELECT'] == 'YES',
        forced: a['FORCED'] == 'YES',
      ));
    } else if (line.startsWith('#')) {
      // outras tags (#EXT-X-VERSION, #EXT-X-I-FRAME-STREAM-INF, ...) ignoradas
      continue;
    } else if (pendingStreamInf != null) {
      final a = pendingStreamInf;
      final res = a['RESOLUTION'];
      int? w, h;
      if (res != null) {
        final x = res.toLowerCase().indexOf('x');
        if (x > 0) {
          w = int.tryParse(res.substring(0, x));
          h = int.tryParse(res.substring(x + 1));
        }
      }
      variants.add(HlsVariant(
        uri: baseUri.resolve(line),
        bandwidth: int.tryParse(a['BANDWIDTH'] ?? ''),
        averageBandwidth: int.tryParse(a['AVERAGE-BANDWIDTH'] ?? ''),
        width: w,
        height: h,
        frameRate: double.tryParse(a['FRAME-RATE'] ?? ''),
        codecs: a['CODECS'],
        audioGroup: a['AUDIO'],
        subtitlesGroup: a['SUBTITLES'],
      ));
      pendingStreamInf = null;
    }
  }
  return HlsMasterPlaylist(variants: variants, media: media);
}

/// Escolhe a variante a tocar.
///
/// Regra: a de MAIOR banda que respeite [maxHeight] (tela) e [maxBandwidth] (rede).
/// Se nenhuma couber, a de MENOR banda (melhor tocar em qualidade baixa do que não tocar).
/// Variantes sem banda informada ficam por último na preferência.
HlsVariant? selectHlsVariant(HlsMasterPlaylist master, {int? maxHeight, int? maxBandwidth}) {
  if (master.variants.isEmpty) return null;
  bool fits(HlsVariant v) =>
      (maxHeight == null || v.height == null || v.height! <= maxHeight) &&
      (maxBandwidth == null || v.effectiveBandwidth == null || v.effectiveBandwidth! <= maxBandwidth);

  int bw(HlsVariant v) => v.effectiveBandwidth ?? -1;

  final candidates = master.variants.where(fits).toList();
  if (candidates.isNotEmpty) {
    candidates.sort((a, b) => bw(b).compareTo(bw(a)));
    return candidates.first;
  }
  final all = [...master.variants]
    ..sort((a, b) {
      // sem banda informada vai para o fim
      final x = a.effectiveBandwidth ?? 1 << 52, y = b.effectiveBandwidth ?? 1 << 52;
      return x.compareTo(y);
    });
  return all.first;
}

/// Lê uma "attribute-list" do HLS: CHAVE=valor,CHAVE="valor, com vírgula",...
Map<String, String> parseHlsAttributes(String s) {
  final out = <String, String>{};
  var i = 0;
  final n = s.length;
  while (i < n) {
    while (i < n && (s.codeUnitAt(i) == 0x2C || s.codeUnitAt(i) == 0x20)) {
      i++; // vírgulas/espaços entre atributos
    }
    final eq = s.indexOf('=', i);
    if (eq < 0) break;
    final key = s.substring(i, eq).trim().toUpperCase();
    i = eq + 1;
    String value;
    if (i < n && s.codeUnitAt(i) == 0x22 /* " */) {
      final close = s.indexOf('"', i + 1);
      if (close < 0) {
        value = s.substring(i + 1);
        i = n;
      } else {
        value = s.substring(i + 1, close);
        i = close + 1;
      }
    } else {
      final comma = s.indexOf(',', i);
      final end = comma < 0 ? n : comma;
      value = s.substring(i, end).trim();
      i = end;
    }
    if (key.isNotEmpty) out[key] = value;
  }
  return out;
}

HlsMediaType _mediaType(String? t) => switch (t) {
      'AUDIO' => HlsMediaType.audio,
      'SUBTITLES' => HlsMediaType.subtitles,
      'VIDEO' => HlsMediaType.video,
      'CLOSED-CAPTIONS' => HlsMediaType.closedCaptions,
      _ => HlsMediaType.unknown,
    };
