import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

// Estrutura copiada dos streams PÚBLICOS de teste usados em 10/11/2026 (Mux e Apple),
// com endereços trocados por example.invalid.
const muxLike = '''
#EXTM3U
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=2149280,CODECS="mp4a.40.2,avc1.64001f",RESOLUTION=1280x720,NAME="720"
url_0/193039199_mp4_h264_aac_hd_7.m3u8
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=246440,CODECS="mp4a.40.5,avc1.42000d",RESOLUTION=320x184,NAME="240"
url_2/193039199_mp4_h264_aac_ld_7.m3u8
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=460560,CODECS="mp4a.40.5,avc1.420016",RESOLUTION=512x288,NAME="380"
url_4/193039199_mp4_h264_aac_7.m3u8
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=836280,CODECS="mp4a.40.2,avc1.64001f",RESOLUTION=848x480,NAME="480"
url_6/193039199_mp4_h264_aac_hq_7.m3u8
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=6221600,CODECS="mp4a.40.2,avc1.640028",RESOLUTION=1920x1080,NAME="1080"
url_8/193039199_mp4_h264_aac_fhd_7.m3u8
''';

const appleLike = '''
#EXTM3U

#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="bipbop_audio",LANGUAGE="eng",NAME="BipBop Audio 1",AUTOSELECT=YES,DEFAULT=YES
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="bipbop_audio",LANGUAGE="eng",NAME="BipBop Audio 2",AUTOSELECT=NO,DEFAULT=NO,URI="alternate_audio_aac/prog_index.m3u8"
#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="Français",DEFAULT=NO,AUTOSELECT=YES,FORCED=NO,LANGUAGE="fr",CHARACTERISTICS="public.accessibility.transcribes-spoken-dialog, public.accessibility.describes-music-and-sound",URI="subtitles/fra/prog_index.m3u8"

#EXT-X-STREAM-INF:BANDWIDTH=263851,CODECS="mp4a.40.2, avc1.4d400d",RESOLUTION=416x234,AUDIO="bipbop_audio",SUBTITLES="subs"
gear1/prog_index.m3u8
#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=28451,CODECS="avc1.4d400d",URI="gear1/iframe_index.m3u8"

#EXT-X-STREAM-INF:BANDWIDTH=915905,CODECS="mp4a.40.2, avc1.4d401f",RESOLUTION=960x540,AUDIO="bipbop_audio",SUBTITLES="subs"
gear3/prog_index.m3u8
''';

final base = Uri.parse('https://cdn.example.invalid/videos/x36xhzz/master.m3u8');

void main() {
  test('reconhece master e playlist de segmentos', () {
    expect(isHlsMaster(muxLike), isTrue);
    expect(parseHlsMaster('#EXTM3U\n#EXTINF:10,\nseg1.ts\n', base), isNull);
  });

  test('lê variantes com resolução, banda, codecs e resolve caminho relativo', () {
    final m = parseHlsMaster(muxLike, base)!;
    expect(m.variants, hasLength(5));
    final v = m.variants.first;
    expect(v.width, 1280);
    expect(v.height, 720);
    expect(v.bandwidth, 2149280);
    expect(v.codecs, 'mp4a.40.2,avc1.64001f');
    expect(v.uri.toString(),
        'https://cdn.example.invalid/videos/x36xhzz/url_0/193039199_mp4_h264_aac_hd_7.m3u8');
  });

  test('vírgula dentro de aspas (CODECS, CHARACTERISTICS) não quebra atributos', () {
    final m = parseHlsMaster(appleLike, base)!;
    expect(m.variants.first.codecs, 'mp4a.40.2, avc1.4d400d');
    expect(m.variants.first.audioGroup, 'bipbop_audio');
    expect(m.variants.first.subtitlesGroup, 'subs');
  });

  test('ignora I-FRAME e lê faixas alternativas de áudio e legenda', () {
    final m = parseHlsMaster(appleLike, base)!;
    expect(m.variants, hasLength(2)); // a linha I-FRAME não vira variante
    final audios = m.mediaFor(HlsMediaType.audio, 'bipbop_audio');
    expect(audios, hasLength(2));
    expect(audios.first.isDefault, isTrue);
    expect(audios.first.uri, isNull); // embutido no vídeo
    expect(audios.last.uri.toString(),
        'https://cdn.example.invalid/videos/x36xhzz/alternate_audio_aac/prog_index.m3u8');
    final subs = m.mediaFor(HlsMediaType.subtitles, 'subs').single;
    expect(subs.name, 'Français');
    expect(subs.language, 'fr');
  });

  test('URI absoluta e com parâmetros (token) é mantida', () {
    final m = parseHlsMaster(
        '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\nhttp://outro.invalid/v.m3u8?token=abc\n', base)!;
    expect(m.variants.single.uri.toString(), 'http://outro.invalid/v.m3u8?token=abc');
  });

  test('aceita CRLF e BOM', () {
    final m = parseHlsMaster('﻿#EXTM3U\r\n#EXT-X-STREAM-INF:BANDWIDTH=5\r\na.m3u8\r\n', base)!;
    expect(m.variants.single.uri.path, endsWith('/a.m3u8'));
  });

  group('escolha da variante', () {
    final m = parseHlsMaster(muxLike, base)!;

    test('sem limites: a de maior banda (1080p)', () {
      expect(selectHlsVariant(m)!.height, 1080);
    });

    test('tela de 720p: escolhe 720p, não 1080p', () {
      expect(selectHlsVariant(m, maxHeight: 720)!.height, 720);
    });

    test('rede de ~1 Mbps: escolhe 480p', () {
      expect(selectHlsVariant(m, maxBandwidth: 1000000)!.height, 480);
    });

    test('nada cabe: escolhe a menor (melhor do que não tocar)', () {
      expect(selectHlsVariant(m, maxBandwidth: 1000)!.height, 184);
    });

    test('master vazia: null', () {
      expect(selectHlsVariant(const HlsMasterPlaylist(variants: [], media: [])), isNull);
    });
  });

  test('atributos: valores sem aspas, com aspas e chaves em minúsculas', () {
    expect(parseHlsAttributes('BANDWIDTH=1,resolution=2x3,NAME="a, b",X=Y'),
        {'BANDWIDTH': '1', 'RESOLUTION': '2x3', 'NAME': 'a, b', 'X': 'Y'});
  });
}
