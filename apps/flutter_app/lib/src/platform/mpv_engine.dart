// Motor de reprodução libmpv (via media_kit) — implementa a PlayerEngine do núcleo.
//
// Decisões baseadas na leitura do código do media_kit 1.2.6 (11/11/2026):
//  - "Terminou" vem da propriedade eof-reached (keep-open=yes). Trocar de canal NÃO gera
//    "terminou" falso; já a queda de um canal ao vivo gera -> o controle reconecta.
//  - O fluxo `error` do media_kit são LINHAS DE LOG de nível "error" (inclui erros não fatais,
//    como um quadro corrompido, comuns em IPTV, e podem conter a URL com senha).
//    Por isso NÃO usamos esse fluxo para decidir falha nem para mostrar mensagem.
//  - Falha real ao abrir: o mpv COMEÇA a trabalhar no vídeo pedido (idle-active = no) e DEPOIS
//    volta a ficar ocioso (idle-active = yes) -> erro com mensagem genérica, sem URL.
//    O "yes" que chega logo depois de open() NÃO é falha: diagnóstico de 11/11/2026
//    (tool/diag_engine_main.dart) mostrou que (a) o primeiro aviso ao começar a observar a
//    propriedade é o valor atual "yes", e chega ~600 ms depois, quando um filme já foi aberto;
//    (b) ao trocar de vídeo, o mpv fica ocioso por um instante (yes -> no em ~5 ms).
//    Tratar esses "yes" como falha mostrava "Não foi possível abrir" com o filme tocando.
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:iptv_core/iptv_core.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Motor com uma superfície de vídeo para a tela (parte que depende do Flutter).
abstract interface class AppPlayerEngine implements PlayerEngine {
  Widget buildVideoView();
}

class MpvEngine implements AppPlayerEngine {
  static const bufferAheadBytes = 16 * 1024 * 1024;
  static const bufferBehindBytes = 4 * 1024 * 1024;

  /// Valor da opção `hwdec` do mpv para a escolha das configurações. Nulo = deixa o media_kit decidir
  /// (no Android ele usa 'auto-safe' e força software em emulador, que não tem decodificador de verdade).
  static String? hwdecFor(VideoDecoding d, {bool? windows}) {
    if (d == VideoDecoding.software) return 'no';
    return (windows ?? Platform.isWindows) ? 'auto' : null;
  }

  /// [debugLog]: diagnóstico interno (eventos do motor). Nunca recebe URLs.
  MpvEngine({this.debugLog, this.videoDecoding = VideoDecoding.hardware})
      : _player = Player(
          configuration: const PlayerConfiguration(
            // 16 MB à frente: ~20 s de vídeo 1080p a 6 Mbps. Medido em 12/11/2026
            // (tool/diag_tuning_main.dart): 32+32 MB -> 373 MB de memória; 16+4 MB -> 327 MB com o
            // mesmo uso de CPU; 8+2 MB guardava só 0-5 s (arriscado em internet instável).
            bufferSize: bufferAheadBytes,
            logLevel: MPVLogLevel.warn,
          ),
        ) {
    _video = VideoController(
      _player,
      // 'auto' = placa de vídeo (no PC de teste: d3d11va-copy); 'no' = processador. Medição: docs/testes/2026-11-12-*.
      configuration: VideoControllerConfiguration(hwdec: hwdecFor(videoDecoding)),
    );
    final native = _player.platform;
    if (native is NativePlayer) {
      // Tempo máximo sem resposta da rede antes do mpv desistir (segundos).
      unawaited(native.setProperty('network-timeout', '15'));
      // Buffer "para trás" (voltar sem baixar de novo): o media_kit usa o mesmo tamanho do da frente
      // (32 MB), que na TV ao vivo quase nunca é usado. 4 MB cobrem voltar alguns segundos num filme.
      unawaited(native.setProperty('demuxer-max-back-bytes', '$bufferBehindBytes'));
      unawaited(native.observeProperty('idle-active', (v) async {
        debugLog?.call('idle-active=$v expectingMedia=$_expectingMedia startedSinceOpen=$_activeSinceOpen');
        if (v == 'no') {
          _activeSinceOpen = true; // o mpv começou a trabalhar no vídeo pedido
          return;
        }
        if (v == 'yes' && _expectingMedia && _activeSinceOpen) {
          _expectingMedia = false;
          _emit(const EngineStatus(EngineState.error, errorMessage: 'Não foi possível abrir o canal.'));
        }
      }));
    }
    _subs.addAll([
      _player.stream.playing.listen((_) => _update()),
      _player.stream.buffering.listen((_) => _update()),
      _player.stream.completed.listen((done) {
        if (done && _expectingMedia) _emit(const EngineStatus(EngineState.ended));
      }),
      _player.stream.tracks.listen((_) => _tracks.add(null)),
      _player.stream.track.listen((_) => _tracks.add(null)),
      _player.stream.position.listen((p) {
        // Só depois de o mpv começar o vídeo NOVO (idle-active=no após o open): antes disso,
        // as posições ainda são do vídeo anterior, que continua tocando por ~100 ms (cenários B e C).
        if (_expectingMedia && _activeSinceOpen && !_progressedSinceOpen && p > Duration.zero && p != _positionAtOpen) {
          _progressedSinceOpen = true;
        }
        _update();
        _emitProgress();
      }),
      // Só diagnóstico por enquanto (o texto pode conter a URL: endereços são mascarados).
      _player.stream.error.listen((e) => debugLog?.call('mpv-error: ${e.replaceAll(RegExp(r'\w+://\S+'), '<url>')}')),
      _player.stream.duration.listen((_) => _emitProgress(force: true)),
      _player.stream.playing.listen((_) => _emitProgress(force: true)),
    ]);
  }

  final _progress = StreamController<PlaybackProgress>.broadcast();
  DateTime _lastProgress = DateTime.fromMillisecondsSinceEpoch(0);

  /// No máximo ~4 atualizações de posição por segundo: o mpv informa a posição com
  /// frequência bem maior, e redesenhar a tela a cada uma gastaria CPU à toa.
  void _emitProgress({bool force = false}) {
    if (!_expectingMedia || _progress.isClosed) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastProgress) < const Duration(milliseconds: 250)) return;
    _lastProgress = now;
    final s = _player.state;
    _progress.add(PlaybackProgress(
      position: s.position,
      duration: s.duration,
      paused: !s.playing && !s.buffering,
    ));
  }

  @override
  Stream<PlaybackProgress> get progress => _progress.stream;

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> resume() => _player.play();

  @override
  Future<void> seek(Duration position) => _player.seek(position < Duration.zero ? Duration.zero : position);

  final Player _player;
  final void Function(String)? debugLog;
  final VideoDecoding videoDecoding;
  late final VideoController _video;
  final _status = StreamController<EngineStatus>.broadcast();
  final _tracks = StreamController<void>.broadcast();
  final _subs = <StreamSubscription<Object?>>[];
  bool _expectingMedia = false;

  /// Verdadeiro depois que o mpv sai do ócio para o vídeo pedido no último open().
  bool _activeSinceOpen = false;

  /// Verdadeiro quando chegou uma posição NOVA (do vídeo pedido) depois do último open().
  bool _progressedSinceOpen = false;
  Duration _positionAtOpen = Duration.zero;
  EngineState _last = EngineState.idle;

  void _update() {
    if (!_expectingMedia) return;
    final s = _player.state;
    // "Tocando" só quando o vídeo realmente anda: no início o media_kit já marca playing=true
    // antes de carregar qualquer coisa (visto no diagnóstico de 11/11/2026). Exige posição > 0
    // ou imagem com tamanho conhecido (a posição cobre também canais só de áudio).
    // Ao trocar de vídeo, o estado ainda carrega a posição/tamanho do vídeo ANTERIOR por alguns ms
    // (visto no diagnóstico, cenários B e C). Por isso só vale uma posição nova, recebida depois
    // do open() e diferente da que existia no momento da troca.
    final reallyPlaying = s.playing && _progressedSinceOpen;
    if (s.buffering) {
      if (_last == EngineState.playing) _emit(const EngineStatus(EngineState.buffering));
    } else if (reallyPlaying) {
      _emit(const EngineStatus(EngineState.playing));
    }
    // Pausado pelo usuário (playing=false, buffering=false): não é falha nem carregamento;
    // o estado do controle continua "tocando" e a tela mostra o ícone de pausa.
  }

  void _emit(EngineStatus s) {
    if (s.state == _last && s.state != EngineState.error) return; // evita repetir o mesmo estado
    _last = s.state;
    debugLog?.call('status=${s.state.name}');
    if (!_status.isClosed) _status.add(s);
  }

  @override
  Stream<EngineStatus> get status => _status.stream;

  @override
  Future<void> open(Uri uri) async {
    debugLog?.call('open()');
    _expectingMedia = true;
    _activeSinceOpen = false;
    _progressedSinceOpen = false;
    _positionAtOpen = _player.state.position;
    _last = EngineState.idle;
    _emit(const EngineStatus(EngineState.opening));
    await _player.open(Media(uri.toString()), play: true);
  }

  @override
  Future<void> stop() async {
    _expectingMedia = false;
    _emit(const EngineStatus(EngineState.idle));
    await _player.stop();
  }

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume.clamp(0, 100).toDouble());

  List<MediaTrackInfo> _map(List<dynamic> list) => [
        for (final t in list)
          if (t.id != 'auto' && t.id != 'no')
            MediaTrackInfo(id: t.id as String, language: t.language as String?, title: t.title as String?),
      ];

  @override
  List<MediaTrackInfo> get audioTracks => _map(_player.state.tracks.audio);

  @override
  List<MediaTrackInfo> get subtitleTracks => _map(_player.state.tracks.subtitle);

  @override
  String? get selectedAudioId => _player.state.track.audio.id;

  @override
  String? get selectedSubtitleId {
    final id = _player.state.track.subtitle.id;
    return (id == 'no' || id == 'auto') ? null : id;
  }

  @override
  Stream<void> get tracksChanged => _tracks.stream;

  @override
  Future<void> selectAudio(String id) async {
    final t = _player.state.tracks.audio.where((a) => a.id == id);
    if (t.isNotEmpty) await _player.setAudioTrack(t.first);
  }

  @override
  Future<void> selectSubtitle(String? id) async {
    if (id == null) {
      await _player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    final t = _player.state.tracks.subtitle.where((s) => s.id == id);
    if (t.isNotEmpty) await _player.setSubtitleTrack(t.first);
  }

  @override
  Widget buildVideoView() => Video(controller: _video, controls: NoVideoControls);

  @override
  Future<void> dispose() async {
    _expectingMedia = false;
    for (final s in _subs) {
      await s.cancel();
    }
    await _status.close();
    await _tracks.close();
    await _progress.close();
    await _player.dispose();
  }
}
