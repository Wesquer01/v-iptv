// Motor de reprodução libmpv (via media_kit) — implementa a PlayerEngine do núcleo.
//
// Decisões baseadas na leitura do código do media_kit 1.2.6 (11/11/2026):
//  - "Terminou" vem da propriedade eof-reached (keep-open=yes). Trocar de canal NÃO gera
//    "terminou" falso; já a queda de um canal ao vivo gera -> o controle reconecta.
//  - O fluxo `error` do media_kit são LINHAS DE LOG de nível "error" (inclui erros não fatais,
//    como um quadro corrompido, comuns em IPTV, e podem conter a URL com senha).
//    Por isso NÃO usamos esse fluxo para decidir falha nem para mostrar mensagem.
//  - Falha real ao abrir: o mpv volta a ficar ocioso (idle-active = yes) enquanto
//    esperávamos um vídeo -> erro com mensagem genérica, sem URL.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:iptv_core/iptv_core.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Motor com uma superfície de vídeo para a tela (parte que depende do Flutter).
abstract interface class AppPlayerEngine implements PlayerEngine {
  Widget buildVideoView();
}

class MpvEngine implements AppPlayerEngine {
  MpvEngine()
      : _player = Player(
          configuration: const PlayerConfiguration(
            // Buffer moderado; ajuste fino na Fase 4 (testes de longa duração).
            bufferSize: 32 * 1024 * 1024,
            logLevel: MPVLogLevel.warn,
          ),
        ) {
    _video = VideoController(_player);
    final native = _player.platform;
    if (native is NativePlayer) {
      // Tempo máximo sem resposta da rede antes do mpv desistir (segundos).
      unawaited(native.setProperty('network-timeout', '15'));
      unawaited(native.observeProperty('idle-active', (v) async {
        if (v == 'yes' && _expectingMedia) {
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
    ]);
  }

  final Player _player;
  late final VideoController _video;
  final _status = StreamController<EngineStatus>.broadcast();
  final _tracks = StreamController<void>.broadcast();
  final _subs = <StreamSubscription<Object?>>[];
  bool _expectingMedia = false;
  EngineState _last = EngineState.idle;

  void _update() {
    if (!_expectingMedia) return;
    final s = _player.state;
    if (s.buffering) {
      _emit(const EngineStatus(EngineState.buffering));
    } else if (s.playing) {
      _emit(const EngineStatus(EngineState.playing));
    }
  }

  void _emit(EngineStatus s) {
    if (s.state == _last && s.state != EngineState.error) return; // evita repetir o mesmo estado
    _last = s.state;
    if (!_status.isClosed) _status.add(s);
  }

  @override
  Stream<EngineStatus> get status => _status.stream;

  @override
  Future<void> open(Uri uri) async {
    _expectingMedia = true;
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
    await _player.dispose();
  }
}
