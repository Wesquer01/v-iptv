// PROTÓTIPO DESCARTÁVEL (Fase 1.5) — não é o app final.
// Objetivo: medir se o libmpv (via media_kit) toca bem os formatos de IPTV no
// Windows, quanto tempo leva para abrir/trocar canal e quanta memória usa.
//
// Modos:
//   (sem argumentos)            -> tela interativa
//   --autotest                  -> toca cada stream por alguns segundos e grava resultados
//   --soak=MIN --stream=N       -> toca o stream N por MIN minutos registrando memória
//   --out=ARQUIVO               -> onde gravar os resultados (padrão: results.jsonl)
//
// Streams privados (sua assinatura) ficam em local_streams.txt, formato "Nome|URL",
// arquivo ignorado pelo Git. URLs privadas NUNCA são gravadas nos resultados/logs.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class StreamEntry {
  const StreamEntry(this.name, this.url, {this.isPrivate = false});
  final String name;
  final String url;
  final bool isPrivate;

  /// Texto seguro para mostrar/gravar: nunca contém usuário/senha.
  String get safeLabel =>
      isPrivate ? '$name [privado: ${Uri.tryParse(url)?.host ?? '?'}]' : name;
}

const publicStreams = <StreamEntry>[
  StreamEntry('HLS com segmentos TS (Mux)',
      'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8'),
  StreamEntry('HLS fMP4 multi-áudio/legenda (Apple)',
      'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8'),
  StreamEntry('HLS TS variantes (Apple bipbop)',
      'https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8'),
  StreamEntry('MPEG-TS direto (arquivo .ts)',
      'https://test-streams.mux.dev/x36xhzz/url_0/url_462/193039199_mp4_h264_aac_hd_7.ts'),
  // Variante única (o app escolhe a qualidade, o FFmpeg não sonda as outras):
  StreamEntry('HLS variante única 720p (Mux)',
      'https://test-streams.mux.dev/x36xhzz/url_0/193039199_mp4_h264_aac_hd_7.m3u8'),
  StreamEntry('HLS variante única 540p (Apple gear3)',
      'https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/gear3/prog_index.m3u8'),
];

List<StreamEntry> loadPrivateStreams() {
  final f = File('local_streams.txt');
  if (!f.existsSync()) return const [];
  final out = <StreamEntry>[];
  for (final raw in f.readAsLinesSync()) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final i = line.indexOf('|');
    if (i <= 0) continue;
    out.add(StreamEntry(line.substring(0, i).trim(), line.substring(i + 1).trim(),
        isPrivate: true));
  }
  return out;
}

double rssMb() => ProcessInfo.currentRss / (1024 * 1024);

Map<String, String> parseArgs(List<String> args) {
  final m = <String, String>{};
  for (final a in args) {
    if (!a.startsWith('--')) continue;
    final i = a.indexOf('=');
    if (i < 0) {
      m[a.substring(2)] = 'true';
    } else {
      m[a.substring(2, i)] = a.substring(i + 1);
    }
  }
  return m;
}

void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(SpikeApp(args: parseArgs(args)));
}

class SpikeApp extends StatelessWidget {
  const SpikeApp({super.key, required this.args});
  final Map<String, String> args;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      home: PlayerSpikePage(args: args),
    );
  }
}

class PlayerSpikePage extends StatefulWidget {
  const PlayerSpikePage({super.key, required this.args});
  final Map<String, String> args;

  @override
  State<PlayerSpikePage> createState() => _PlayerSpikePageState();
}

class _PlayerSpikePageState extends State<PlayerSpikePage> {
  late final Player player;
  late final VideoController controller;
  late final List<StreamEntry> streams;
  late final IOSink resultSink;
  final subs = <StreamSubscription>[];

  int current = -1;
  bool playing = false;
  bool buffering = false;
  int width = 0, height = 0;
  String? lastError;
  Tracks tracks = const Tracks();
  Track track = const Track();
  double memMb = 0;
  int? openMs; // tempo até o primeiro quadro
  int bufferingEvents = 0;
  int errorCount = 0;
  final openWatch = Stopwatch();
  Completer<void>? firstFrame;
  Timer? memTimer;

  NativePlayer get native => player.platform as NativePlayer;
  final DateTime _t0 = DateTime.now();

  @override
  void initState() {
    super.initState();
    streams = [...publicStreams, ...loadPrivateStreams()];
    resultSink = File(widget.args['out'] ?? 'results.jsonl')
        .openWrite(mode: FileMode.append);

    player = Player(
      configuration: const PlayerConfiguration(
        // Buffer moderado; o ajuste fino fica para a Fase 4.
        bufferSize: 32 * 1024 * 1024,
        logLevel: MPVLogLevel.v,
      ),
    );
    controller = VideoController(player);

    // Perfis experimentais de abertura (comparados no teste de troca de canal).
    //  A = padrão do mpv
    //  B = análise curta do FFmpeg
    //  C = B + só analisa se o stream não declarar as faixas
    final tune = widget.args['tune'] ?? 'A';
    final props = <String, String>{
      if (tune == 'B' || tune == 'C') ...{
        'demuxer-lavf-analyzeduration': '0.5',
        'demuxer-lavf-probesize': '500000',
      },
      if (tune == 'C') 'demuxer-lavf-probe-info': 'nostreams',
    };
    for (final e in props.entries) {
      unawaited(native.setProperty(e.key, e.value));
    }

    // Log interno do mpv (diagnóstico), com URLs privadas mascaradas.
    if (widget.args.containsKey('mpvlog')) {
      final logSink = File(widget.args['mpvlog']!).openWrite();
      subs.add(player.stream.log.listen((l) {
        final ms = DateTime.now().difference(_t0).inMilliseconds;
        logSink.writeln(_redact('$ms [${l.level}] ${l.prefix}: ${l.text.trim()}'));
      }));
    }

    subs.addAll([
      player.stream.playing.listen((v) => setState(() => playing = v)),
      player.stream.buffering.listen((v) {
        if (v && openMs != null) bufferingEvents++;
        setState(() => buffering = v);
      }),
      player.stream.width.listen((v) => setState(() => width = v ?? 0)),
      player.stream.height.listen((v) => setState(() => height = v ?? 0)),
      player.stream.error.listen((e) {
        errorCount++;
        // Mensagens do mpv podem conter a URL: não exibir/gravar a URL privada.
        setState(() => lastError = _redact(e));
      }),
      player.stream.tracks.listen((v) => setState(() => tracks = v)),
      player.stream.track.listen((v) => setState(() => track = v)),
    ]);

    memTimer = Timer.periodic(const Duration(seconds: 1),
        (_) => setState(() => memMb = rssMb()));

    WidgetsBinding.instance.addPostFrameCallback((_) => _startMode());
  }

  String _redact(String s) {
    var out = s;
    for (final e in streams.where((e) => e.isPrivate)) {
      out = out.replaceAll(e.url, '<url-privada>');
      final u = Uri.tryParse(e.url);
      if (u != null) {
        for (final seg in u.pathSegments) {
          if (seg.length > 2) out = out.replaceAll(seg, '***');
        }
      }
    }
    return out;
  }

  Future<void> openStream(int index) async {
    current = index;
    openMs = null;
    lastError = null;
    bufferingEvents = 0;
    errorCount = 0;
    width = 0;
    firstFrame = Completer<void>();
    openWatch
      ..reset()
      ..start();
    setState(() {});
    final myCompleter = firstFrame!;
    await player.open(Media(streams[index].url));
    // Pergunta ao próprio mpv, a cada 100 ms, se já há imagem configurada na saída
    // de vídeo E se a reprodução está de fato andando (core-idle = no).
    // (O waitUntilFirstFrameRendered do media_kit só dispara uma vez na vida do
    //  controlador, então não serve para medir troca de canal.)
    unawaited(() async {
      while (identical(myCompleter, firstFrame) && !myCompleter.isCompleted) {
        final w = int.tryParse(await _prop('video-out-params/w')) ?? 0;
        final idle = await _prop('core-idle');
        if (w > 0 && idle == 'no') {
          openWatch.stop();
          openMs = openWatch.elapsedMilliseconds;
          myCompleter.complete();
          if (mounted) setState(() {});
          break;
        }
        await Future.delayed(const Duration(milliseconds: 100));
      }
    }());
  }

  Future<String> _prop(String name) async {
    try {
      return await native.getProperty(name);
    } catch (_) {
      return '?';
    }
  }

  Future<Map<String, Object?>> _snapshot(String kind) async => {
        'ts': DateTime.now().toIso8601String(),
        'kind': kind,
        'stream': current >= 0 ? streams[current].safeLabel : null,
        'open_ms': openMs,
        'width': width,
        'height': height,
        'vo_w': await _prop('video-out-params/w'),
        'vo_h': await _prop('video-out-params/h'),
        'hls_bitrate_opt': await _prop('hls-bitrate'),
        'demuxer': await _prop('current-demuxer'),
        'cache_s': await _prop('demuxer-cache-duration'),
        'dropped': await _prop('frame-drop-count'),
        'video_codec': await _prop('video-codec'),
        'audio_codec': await _prop('audio-codec-name'),
        'hwdec': await _prop('hwdec-current'),
        'audio_tracks': tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').length,
        'sub_tracks': tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').length,
        'buffering_events': bufferingEvents,
        'errors': errorCount,
        'last_error': lastError,
        'rss_mb': double.parse(rssMb().toStringAsFixed(1)),
      };

  void _write(Map<String, Object?> m) {
    final line = jsonEncode(m);
    resultSink.writeln(line);
    debugPrint('RESULT $line');
  }

  Future<void> _startMode() async {
    final a = widget.args;
    _write({'ts': DateTime.now().toIso8601String(), 'kind': 'start', 'rss_mb': rssMb()});
    if (a.containsKey('autotest')) {
      await _autotest();
    } else if (a.containsKey('soak')) {
      await _soak(int.parse(a['soak']!), int.tryParse(a['stream'] ?? '0') ?? 0);
    }
  }

  Future<void> _autotest() async {
    final playSeconds = int.tryParse(widget.args['seconds'] ?? '20') ?? 20;
    List<int> idx(String key, List<int> def) => widget.args[key] == null
        ? def
        : widget.args[key]!.split(',').map(int.parse).toList();
    final only = idx('only', List.generate(streams.length, (i) => i));
    final pair = idx('switch', [4, 5]);
    for (final i in only) {
      await openStream(i);
      try {
        await firstFrame!.future.timeout(const Duration(seconds: 30));
      } on TimeoutException {
        // sem imagem em 30s: registrado como falha
      }
      await Future.delayed(Duration(seconds: playSeconds));
      _write(await _snapshot('play'));
    }
    // Teste de troca rápida: alterna entre dois streams (padrão: as variantes únicas) 6 vezes.
    final switchTimes = <int?>[];
    for (var k = 0; k < 6; k++) {
      await openStream(pair[k % 2]);
      try {
        await firstFrame!.future.timeout(const Duration(seconds: 30));
      } on TimeoutException {/* falha */}
      switchTimes.add(openMs);
      await Future.delayed(const Duration(seconds: 3));
    }
    _write({
      'ts': DateTime.now().toIso8601String(),
      'kind': 'switch',
      'tune': widget.args['tune'] ?? 'A',
      'pair': pair.map((i) => streams[i].safeLabel).toList(),
      'switch_ms': switchTimes,
      'rss_mb': rssMb(),
    });
    await player.stop();
    await Future.delayed(const Duration(seconds: 3));
    _write({'ts': DateTime.now().toIso8601String(), 'kind': 'idle_after_stop', 'rss_mb': rssMb()});
    await _finish();
  }

  Future<void> _soak(int minutes, int index) async {
    await openStream(index);
    for (var m = 0; m <= minutes; m++) {
      _write(await _snapshot('soak'));
      if (m < minutes) await Future.delayed(const Duration(minutes: 1));
      // Reconexão simples: se parou por erro/fim, reabre (comportamento a refinar).
      if (!playing && !buffering) await openStream(index);
    }
    await _finish();
  }

  Future<void> _finish() async {
    await resultSink.flush();
    await resultSink.close();
    exit(0);
  }

  @override
  void dispose() {
    memTimer?.cancel();
    for (final s in subs) {
      s.cancel();
    }
    player.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || streams.isEmpty) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.pageDown) {
      openStream((current + 1) % streams.length);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.pageUp) {
      openStream((current - 1 + streams.length) % streams.length);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _trackTile(String id, String? lang, String? title, bool selected,
          VoidCallback onTap) =>
      ListTile(
        dense: true,
        selected: selected,
        leading: Icon(selected ? Icons.check : Icons.circle_outlined, size: 16),
        title: Text([id, lang, title].whereType<String>().join(' · ')),
        onTap: onTap,
      );

  @override
  Widget build(BuildContext context) {
    final audio = tracks.audio;
    final subsT = tracks.subtitle;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        body: Row(
          children: [
            SizedBox(
              width: 340,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  const Text('Streams (PgUp/PgDn troca)',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  for (var i = 0; i < streams.length; i++)
                    ListTile(
                      dense: true,
                      selected: i == current,
                      title: Text(streams[i].safeLabel),
                      onTap: () => openStream(i),
                    ),
                  const Divider(),
                  Text('Estado: ${playing ? 'tocando' : 'parado'}'
                      '${buffering ? ' (carregando…)' : ''}'),
                  Text('Resolução: ${width}x$height'),
                  Text('Abertura até 1º quadro: ${openMs == null ? '—' : '$openMs ms'}'),
                  Text('Memória do app: ${memMb.toStringAsFixed(0)} MB'),
                  Text('Eventos de buffer: $bufferingEvents'),
                  if (lastError != null)
                    Text('Erro: $lastError',
                        style: const TextStyle(color: Colors.redAccent)),
                  const Divider(),
                  const Text('Áudio'),
                  for (final t in audio)
                    _trackTile(t.id, t.language, t.title, t.id == track.audio.id,
                        () => player.setAudioTrack(t)),
                  const Text('Legendas'),
                  for (final t in subsT)
                    _trackTile(t.id, t.language, t.title,
                        t.id == track.subtitle.id, () => player.setSubtitleTrack(t)),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Video(controller: controller),
                  if (buffering) const CircularProgressIndicator(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
