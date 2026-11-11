/// Controle de reprodução — regras iguais em todas as plataformas:
///  1. HLS master: escolhe UMA variante antes de chamar o motor (decisão 0001).
///  2. Reconexão automática em canais ao vivo (queda, fim inesperado, travado no buffer),
///     com espera crescente e limite de tentativas.
///  3. Troca rápida de canal: um pedido novo cancela tudo que estava pendente do anterior.
library;

import 'dart:async';

import '../hls/hls_master.dart';
import '../net/http_port.dart';
import 'player_engine.dart';

class PlayableItem {
  const PlayableItem({required this.id, required this.title, required this.uri, required this.isLive});

  final String id;
  final String title;

  /// ATENÇÃO: pode conter usuário e senha (URLs Xtream). Nunca exibir nem gravar.
  final Uri uri;
  final bool isLive;

  @override
  String toString() => 'PlayableItem($id, $title)';
}

enum PlaybackPhase { idle, resolving, opening, playing, buffering, reconnecting, failed, ended }

class PlaybackState {
  const PlaybackState({
    required this.phase,
    this.item,
    this.attempt = 0,
    this.maxAttempts = 0,
    this.message,
  });

  final PlaybackPhase phase;
  final PlayableItem? item;

  /// Tentativa de reconexão atual (1..maxAttempts) quando [phase] é reconnecting.
  final int attempt;
  final int maxAttempts;

  /// Texto para o usuário (já sem dados sigilosos).
  final String? message;

  bool get isBusy => phase == PlaybackPhase.resolving ||
      phase == PlaybackPhase.opening ||
      phase == PlaybackPhase.buffering ||
      phase == PlaybackPhase.reconnecting;

  static const idle = PlaybackState(phase: PlaybackPhase.idle);
}

class ReconnectPolicy {
  const ReconnectPolicy({
    this.delays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 15),
    ],
    this.stallTimeout = const Duration(seconds: 15),
    this.vodStallTimeout = const Duration(seconds: 45),
    this.openTimeout = const Duration(seconds: 25),
    this.healthyAfter = const Duration(seconds: 30),
  });

  /// Espera antes de cada tentativa; o tamanho da lista é o número máximo de tentativas.
  final List<Duration> delays;

  /// Tempo máximo "carregando" no meio da reprodução antes de reconectar (ao vivo).
  final Duration stallTimeout;

  /// Idem para filmes/episódios: mais paciência (avançar o filme em servidor lento demora).
  final Duration vodStallTimeout;

  /// Tempo máximo para abrir (sem imagem) antes de considerar falha.
  final Duration openTimeout;

  /// Depois de tocar bem por este tempo, o contador de tentativas zera.
  final Duration healthyAfter;
}

typedef Delay = Future<void> Function(Duration);

class PlaybackController {
  PlaybackController({
    required this.engine,
    required this.http,
    this.policy = const ReconnectPolicy(),
    Delay? delay,
    this.maxVariantHeight = 1080,
  }) : _delay = delay ?? Future<void>.delayed {
    _sub = engine.status.listen(_onEngine);
    _progressSub = engine.progress.listen((p) {
      if (p.position > Duration.zero) _lastPosition = p.position;
    });
  }

  late final StreamSubscription<PlaybackProgress> _progressSub;

  /// Última posição conhecida do item atual (para "tentar de novo" continuar de onde parou).
  Duration _lastPosition = Duration.zero;

  /// Posição para pular assim que o item começar a tocar (retomada).
  Duration? _seekOnPlay;

  final PlayerEngine engine;
  final HttpPort http;
  final ReconnectPolicy policy;
  final Delay _delay;
  final int maxVariantHeight;

  late final StreamSubscription<EngineStatus> _sub;
  final _states = StreamController<PlaybackState>.broadcast();
  PlaybackState _state = PlaybackState.idle;

  /// Cada pedido (play/troca/retry/stop) incrementa a geração; esperas de pedidos
  /// antigos conferem a geração e desistem se ela mudou.
  int _gen = 0;
  int _attempt = 0;
  bool _sawPlaying = false;

  /// Verdadeiro durante a espera antes de uma reconexão: sinais do motor nessa hora
  /// são da falha que já está sendo tratada (evita contar a mesma queda duas vezes).
  bool _waitingReconnect = false;

  /// Cache: URL pedida -> URL realmente entregue ao motor (variante escolhida).
  final Map<Uri, Uri> _resolved = {};

  Stream<PlaybackState> get states => _states.stream;
  PlaybackState get state => _state;

  /// Toca um item (troca de canal = chamar de novo com outro item).
  /// [startAt]: para filmes/episódios, posição onde começar.
  Future<void> play(PlayableItem item, {Duration? startAt}) async {
    final gen = ++_gen;
    _attempt = 0;
    _waitingReconnect = false;
    _lastPosition = Duration.zero;
    _seekOnPlay = (startAt != null && startAt > Duration.zero && !item.isLive) ? startAt : null;
    await _start(item, gen, reconnect: false);
  }

  /// Botão "Tentar de novo" depois de falhar. Em filmes/episódios, continua de onde parou.
  Future<void> retry() async {
    final item = _state.item;
    if (item == null) return;
    final resumeAt = item.isLive ? null : _lastPosition;
    await play(item, startAt: resumeAt);
  }

  Future<void> stop() async {
    ++_gen;
    _waitingReconnect = false;
    _emit(PlaybackState.idle);
    await engine.stop();
  }

  Future<void> dispose() async {
    ++_gen;
    await _progressSub.cancel();
    await _sub.cancel();
    await _states.close();
  }

  // ---------------------------------------------------------------------------

  Future<void> _start(PlayableItem item, int gen, {required bool reconnect}) async {
    _sawPlaying = false;
    _waitingReconnect = false;
    if (!reconnect) _emit(PlaybackState(phase: PlaybackPhase.resolving, item: item));
    final target = await _resolve(item.uri);
    if (gen != _gen) return; // trocaram de canal enquanto resolvia
    if (!reconnect) _emit(PlaybackState(phase: PlaybackPhase.opening, item: item));
    await engine.open(target);
    _watchOpening(gen);
  }

  /// Se for HLS master, escolhe uma variante. Qualquer falha aqui não impede de tocar:
  /// entrega a URL original ao motor.
  Future<Uri> _resolve(Uri uri) async {
    final cached = _resolved[uri];
    if (cached != null) return cached;
    if (!uri.path.toLowerCase().endsWith('.m3u8')) return uri;
    try {
      final r = await http.get(uri, timeout: const Duration(seconds: 8));
      if (r.statusCode == 200) {
        final master = parseHlsMaster(r.body, uri);
        if (master != null) {
          final v = selectHlsVariant(master, maxHeight: maxVariantHeight);
          if (v != null) return _resolved[uri] = v.uri;
        }
        return _resolved[uri] = uri; // playlist de segmentos: vai direto
      }
    } on HttpTransportException {
      // sem cache: tenta de novo na próxima vez
    }
    return uri;
  }

  void _onEngine(EngineStatus s) {
    final item = _state.item;
    if (item == null || _state.phase == PlaybackPhase.idle) return;
    if (_state.phase == PlaybackPhase.failed) {
      // Proteção extra: se o vídeo começou a tocar mesmo depois de declarado "falhou"
      // (ex.: servidor lento demais, ou sinal de falha falso do motor — caso real de 11/11/2026),
      // a mensagem de erro não pode ficar na tela com o vídeo rodando atrás.
      if (s.state == EngineState.playing) {
        _sawPlaying = true;
        _emit(PlaybackState(phase: PlaybackPhase.playing, item: item));
      }
      return;
    }
    if (_waitingReconnect) return;
    final gen = _gen;
    switch (s.state) {
      case EngineState.playing:
        _sawPlaying = true;
        _emit(PlaybackState(phase: PlaybackPhase.playing, item: item));
        _watchHealthy(gen);
        final seekTo = _seekOnPlay;
        if (seekTo != null) {
          _seekOnPlay = null;
          unawaited(engine.seek(seekTo));
        }
      case EngineState.buffering:
        if (_sawPlaying) {
          _emit(PlaybackState(phase: PlaybackPhase.buffering, item: item));
          _watchStall(gen);
        }
      case EngineState.error:
        _fail(item, gen, s.errorMessage ?? 'Falha na reprodução.');
      case EngineState.ended:
        if (item.isLive) {
          // Canal ao vivo não "acaba": fim = conexão caiu.
          _fail(item, gen, 'A transmissão foi interrompida.');
        } else {
          _emit(PlaybackState(phase: PlaybackPhase.ended, item: item));
        }
      case EngineState.idle:
      case EngineState.opening:
        break;
    }
  }

  void _watchOpening(int gen) {
    _delay(policy.openTimeout).then((_) {
      if (gen != _gen || _sawPlaying) return;
      final p = _state.phase;
      if (p == PlaybackPhase.opening || p == PlaybackPhase.reconnecting) {
        _fail(_state.item!, gen, 'O canal demorou demais para abrir.');
      }
    });
  }

  void _watchStall(int gen) {
    final live = _state.item?.isLive ?? true;
    _delay(live ? policy.stallTimeout : policy.vodStallTimeout).then((_) {
      if (gen == _gen && _state.phase == PlaybackPhase.buffering) {
        _fail(_state.item!, gen, 'A transmissão travou.');
      }
    });
  }

  void _watchHealthy(int gen) {
    _delay(policy.healthyAfter).then((_) {
      if (gen == _gen && _state.phase == PlaybackPhase.playing) _attempt = 0;
    });
  }

  void _fail(PlayableItem item, int gen, String message) {
    if (gen != _gen) return;
    final canRetry = item.isLive && _attempt < policy.delays.length;
    if (!canRetry) {
      _emit(PlaybackState(phase: PlaybackPhase.failed, item: item, message: message));
      return;
    }
    final wait = policy.delays[_attempt];
    _attempt++;
    final myGen = ++_gen; // cancela vigias antigos (abertura/travamento) deste mesmo canal
    _waitingReconnect = true;
    _emit(PlaybackState(
      phase: PlaybackPhase.reconnecting,
      item: item,
      attempt: _attempt,
      maxAttempts: policy.delays.length,
      message: message,
    ));
    _delay(wait).then((_) {
      if (myGen != _gen) return;
      _start(item, myGen, reconnect: true);
    });
  }

  void _emit(PlaybackState s) {
    _state = s;
    if (!_states.isClosed) _states.add(s);
  }
}
