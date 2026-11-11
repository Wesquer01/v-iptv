/// Interface do MOTOR de reprodução (o "PlayerEngine" do planejamento).
///
/// Cada plataforma tem o seu motor: libmpv (Windows/Android/iOS), Media3 (Android TV,
/// futuro), AVPlayer (iOS), <video> (webOS). Telas e regras não sabem qual é.
/// Regras como reconexão e escolha de qualidade HLS ficam no [PlaybackController],
/// para serem iguais em todas as plataformas.
library;

enum EngineState { idle, opening, playing, buffering, ended, error }

class EngineStatus {
  const EngineStatus(this.state, {this.errorMessage});

  final EngineState state;

  /// Mensagem já segura para o usuário (o motor NÃO deve repassar URLs).
  final String? errorMessage;

  static const idle = EngineStatus(EngineState.idle);
}

class MediaTrackInfo {
  const MediaTrackInfo({required this.id, this.language, this.title});

  final String id;
  final String? language;
  final String? title;

  String get label {
    final parts = [?title, ?language];
    return parts.isEmpty ? 'Faixa $id' : parts.join(' · ');
  }
}

abstract interface class PlayerEngine {
  /// Mudanças de estado do motor.
  Stream<EngineStatus> get status;

  Future<void> open(Uri uri);
  Future<void> stop();

  /// 0 a 100.
  Future<void> setVolume(double volume);

  List<MediaTrackInfo> get audioTracks;
  List<MediaTrackInfo> get subtitleTracks;
  String? get selectedAudioId;
  String? get selectedSubtitleId;

  /// Avisa quando a lista de faixas ou a seleção mudam.
  Stream<void> get tracksChanged;
  Future<void> selectAudio(String id);

  /// `null` desliga a legenda.
  Future<void> selectSubtitle(String? id);

  // ---- Controles de filmes/episódios (em canal ao vivo são ignorados pela interface) ----

  /// Posição, duração e pausa — emitido algumas vezes por segundo durante a reprodução.
  Stream<PlaybackProgress> get progress;
  Future<void> pause();
  Future<void> resume();
  Future<void> seek(Duration position);

  Future<void> dispose();
}

class PlaybackProgress {
  const PlaybackProgress({required this.position, required this.duration, required this.paused});

  final Duration position;

  /// Zero quando ainda desconhecida (ou em canal ao vivo).
  final Duration duration;
  final bool paused;

  static const zero = PlaybackProgress(position: Duration.zero, duration: Duration.zero, paused: false);
}
