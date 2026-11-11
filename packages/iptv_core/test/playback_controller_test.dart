import 'dart:async';

import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

import 'support/fake_http.dart';

/// Relógio manual: as esperas só terminam quando o teste manda.
class ManualDelays {
  final _pending = <(Duration, Completer<void>)>[];

  Future<void> call(Duration d) {
    final c = Completer<void>();
    _pending.add((d, c));
    return c.future;
  }

  /// Completa todas as esperas pendentes com esta duração.
  Future<void> fire(Duration d) async {
    final hit = _pending.where((p) => p.$1 == d).toList();
    _pending.removeWhere((p) => p.$1 == d);
    for (final p in hit) {
      p.$2.complete();
    }
    await pumpEventQueue();
  }
}

class FakeEngine implements PlayerEngine {
  final _status = StreamController<EngineStatus>.broadcast();
  final opened = <Uri>[];
  int stops = 0;

  Future<void> emit(EngineState s) async {
    _status.add(EngineStatus(s));
    await pumpEventQueue();
  }

  @override
  Stream<EngineStatus> get status => _status.stream;
  @override
  Future<void> open(Uri uri) async => opened.add(uri);
  @override
  Future<void> stop() async => stops++;
  @override
  Future<void> setVolume(double volume) async {}
  @override
  List<MediaTrackInfo> get audioTracks => const [];
  @override
  List<MediaTrackInfo> get subtitleTracks => const [];
  @override
  String? get selectedAudioId => null;
  @override
  String? get selectedSubtitleId => null;
  @override
  Stream<void> get tracksChanged => const Stream.empty();
  @override
  Future<void> selectAudio(String id) async {}
  @override
  Future<void> selectSubtitle(String? id) async {}
  final _progress = StreamController<PlaybackProgress>.broadcast();
  final seeks = <Duration>[];

  Future<void> emitPosition(Duration p) async {
    _progress.add(PlaybackProgress(position: p, duration: const Duration(hours: 2), paused: false));
    await pumpEventQueue();
  }

  @override
  Stream<PlaybackProgress> get progress => _progress.stream;
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> seek(Duration position) async => seeks.add(position);
  @override
  Future<void> dispose() async => _status.close();
}

const policy = ReconnectPolicy(
  delays: [Duration(seconds: 1), Duration(seconds: 2), Duration(seconds: 3)],
  stallTimeout: Duration(seconds: 10),
  openTimeout: Duration(seconds: 20),
  healthyAfter: Duration(seconds: 30),
);

const s1 = Duration(seconds: 1), s2 = Duration(seconds: 2), s3 = Duration(seconds: 3);
const stall = Duration(seconds: 10), openT = Duration(seconds: 20), healthy = Duration(seconds: 30);

PlayableItem live(String id, [String path = '']) => PlayableItem(
      id: id,
      title: 'Canal $id',
      uri: Uri.parse(path.isEmpty ? 'http://s.invalid/live/USUARIO/SENHA/$id.ts' : path),
      isLive: true,
    );

void main() {
  late FakeEngine engine;
  late ManualDelays delays;
  late FakeHttp http;
  late PlaybackController ctl;
  late List<PlaybackState> states;
  String body = '';

  setUp(() {
    engine = FakeEngine();
    delays = ManualDelays();
    body = '';
    http = FakeHttp((u) => HttpResponseData(statusCode: 200, body: body));
    ctl = PlaybackController(engine: engine, http: http, policy: policy, delay: delays.call);
    states = [];
    ctl.states.listen(states.add);
  });

  tearDown(() => ctl.dispose());

  List<PlaybackPhase> phases() => states.map((s) => s.phase).toList();

  group('abertura e HLS', () {
    test('TS: não baixa nada antes; abre direto e fica "tocando"', () async {
      await ctl.play(live('1'));
      expect(http.requests, isEmpty);
      expect(engine.opened.single.path, endsWith('/1.ts'));
      await engine.emit(EngineState.playing);
      expect(phases(), [PlaybackPhase.resolving, PlaybackPhase.opening, PlaybackPhase.playing]);
    });

    test('HLS master: entrega ao motor só a variante escolhida (até 1080p) e guarda em cache', () async {
      body = '#EXTM3U\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=12000000,RESOLUTION=3840x2160\nuhd.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080\nfhd.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360\nsd.m3u8\n';
      final item = live('1', 'http://s.invalid/live/u/p/1.m3u8');
      await ctl.play(item);
      expect(engine.opened.single.toString(), 'http://s.invalid/live/u/p/fhd.m3u8');
      await ctl.play(item); // de novo: usa o cache, sem novo download
      expect(http.requests, hasLength(1));
      expect(engine.opened.last.toString(), 'http://s.invalid/live/u/p/fhd.m3u8');
    });

    test('HLS que já é playlist de segmentos: entrega a URL original', () async {
      body = '#EXTM3U\n#EXTINF:6,\nseg1.ts\n';
      await ctl.play(live('1', 'http://s.invalid/live/u/p/1.m3u8'));
      expect(engine.opened.single.toString(), 'http://s.invalid/live/u/p/1.m3u8');
    });

    test('falha ao baixar a playlist não impede de tentar tocar', () async {
      final c = PlaybackController(
          engine: engine, http: ThrowingHttp(HttpTransportFailure.timeout), policy: policy, delay: delays.call);
      await c.play(live('1', 'http://s.invalid/live/u/p/1.m3u8'));
      expect(engine.opened.single.path, endsWith('/1.m3u8'));
      await c.dispose();
    });
  });

  group('reconexão (canal ao vivo)', () {
    test('erro -> "reconectando 1 de 3" -> espera 1 s -> reabre -> tocando', () async {
      await ctl.play(live('1'));
      await engine.emit(EngineState.playing);
      await engine.emit(EngineState.error);
      expect(ctl.state.phase, PlaybackPhase.reconnecting);
      expect(ctl.state.attempt, 1);
      expect(ctl.state.maxAttempts, 3);
      expect(engine.opened, hasLength(1));
      await delays.fire(s1);
      expect(engine.opened, hasLength(2));
      await engine.emit(EngineState.playing);
      expect(ctl.state.phase, PlaybackPhase.playing);
    });

    test('dois sinais de falha para a MESMA queda contam uma tentativa só', () async {
      await ctl.play(live('1'));
      await engine.emit(EngineState.playing);
      await engine.emit(EngineState.error);
      await engine.emit(EngineState.ended);
      await engine.emit(EngineState.error);
      expect(ctl.state.attempt, 1);
      await delays.fire(s1);
      expect(engine.opened, hasLength(2)); // reabriu uma vez só
    });

    test('esperas crescem (1 s, 2 s, 3 s) e depois desiste com mensagem', () async {
      await ctl.play(live('1'));
      await engine.emit(EngineState.error);
      await delays.fire(s1);
      await engine.emit(EngineState.error);
      expect(ctl.state.attempt, 2);
      await delays.fire(s2);
      await engine.emit(EngineState.error);
      expect(ctl.state.attempt, 3);
      await delays.fire(s3);
      await engine.emit(EngineState.error);
      expect(ctl.state.phase, PlaybackPhase.failed);
      expect(ctl.state.message, isNotEmpty);
      expect(engine.opened, hasLength(4)); // 1 + 3 tentativas
    });

    test('depois de tocar bem por 30 s, o contador de tentativas zera', () async {
      await ctl.play(live('1'));
      await engine.emit(EngineState.error);
      await delays.fire(s1);
      await engine.emit(EngineState.playing);
      await delays.fire(healthy);
      await engine.emit(EngineState.error);
      expect(ctl.state.attempt, 1);
    });

    test('fim inesperado de canal ao vivo = conexão caiu -> reconecta', () async {
      await ctl.play(live('1'));
      await engine.emit(EngineState.playing);
      await engine.emit(EngineState.ended);
      expect(ctl.state.phase, PlaybackPhase.reconnecting);
    });

    test('travado carregando por 10 s -> reconecta', () async {
      await ctl.play(live('1'));
      await engine.emit(EngineState.playing);
      await engine.emit(EngineState.buffering);
      expect(ctl.state.phase, PlaybackPhase.buffering);
      await delays.fire(stall);
      expect(ctl.state.phase, PlaybackPhase.reconnecting);
    });

    test('carregou um pouco e voltou a tocar antes de 10 s -> não reconecta', () async {
      await ctl.play(live('1'));
      await engine.emit(EngineState.playing);
      await engine.emit(EngineState.buffering);
      await engine.emit(EngineState.playing);
      await delays.fire(stall);
      expect(ctl.state.phase, PlaybackPhase.playing);
    });

    test('não abriu em 20 s -> conta como falha e reconecta', () async {
      await ctl.play(live('1'));
      await delays.fire(openT);
      expect(ctl.state.phase, PlaybackPhase.reconnecting);
    });
  });

  group('troca de canal', () {
    test('trocar de canal cancela a reconexão pendente do anterior', () async {
      await ctl.play(live('A'));
      await engine.emit(EngineState.error); // A caiu, vai reconectar em 1 s
      await ctl.play(live('B'));
      await delays.fire(s1);
      expect(engine.opened.map((u) => u.pathSegments.last), ['A.ts', 'B.ts']); // A não reabriu
      expect(ctl.state.item!.id, 'B');
      expect(ctl.state.attempt, 0);
    });

    test('vigia de abertura do canal anterior não derruba o novo', () async {
      await ctl.play(live('A'));
      await ctl.play(live('B'));
      await engine.emit(EngineState.playing);
      await delays.fire(openT); // vigia de A e de B vencem
      expect(ctl.state.phase, PlaybackPhase.playing);
      expect(ctl.state.item!.id, 'B');
    });
  });

  group('filmes e episódios (não ao vivo)', () {
    final movie = PlayableItem(
        id: 'm', title: 'Filme', uri: Uri.parse('http://s.invalid/movie/u/p/9.mp4'), isLive: false);

    test('fim do filme = "terminou", sem reconectar', () async {
      await ctl.play(movie);
      await engine.emit(EngineState.playing);
      await engine.emit(EngineState.ended);
      expect(ctl.state.phase, PlaybackPhase.ended);
    });

    test('erro em filme falha direto (sem reconexão automática)', () async {
      await ctl.play(movie);
      await engine.emit(EngineState.error);
      expect(ctl.state.phase, PlaybackPhase.failed);
    });

    test('"Tentar de novo" no filme continua de onde parou', () async {
      await ctl.play(movie);
      await engine.emit(EngineState.playing);
      await engine.emitPosition(const Duration(minutes: 42));
      await engine.emit(EngineState.error);
      await ctl.retry();
      expect(engine.seeks, isEmpty); // só pula quando voltar a tocar
      await engine.emit(EngineState.playing);
      expect(engine.seeks, [const Duration(minutes: 42)]);
    });

    test('começar filme numa posição (retomada)', () async {
      await ctl.play(movie, startAt: const Duration(minutes: 10));
      await engine.emit(EngineState.playing);
      await engine.emit(EngineState.buffering);
      await engine.emit(EngineState.playing);
      expect(engine.seeks, [const Duration(minutes: 10)]); // uma vez só
    });

    test('falhou, mas o vídeo começou a tocar mesmo assim: a mensagem de erro some', () async {
      await ctl.play(movie);
      await engine.emit(EngineState.error); // falha (verdadeira ou falsa)
      expect(ctl.state.phase, PlaybackPhase.failed);
      await engine.emit(EngineState.playing);
      expect(ctl.state.phase, PlaybackPhase.playing);
      expect(ctl.state.message, isNull);
    });

    test('depois de parar, nem "tocando" tardio do motor reabre o estado', () async {
      await ctl.play(movie);
      await ctl.stop();
      await engine.emit(EngineState.playing);
      expect(ctl.state.phase, PlaybackPhase.idle);
    });

    test('canal ao vivo ignora posição inicial', () async {
      await ctl.play(live('1'), startAt: const Duration(minutes: 10));
      await engine.emit(EngineState.playing);
      expect(engine.seeks, isEmpty);
    });

    test('filme carregando: espera 45 s (não 15) antes de considerar travado', () async {
      final c = PlaybackController(
          engine: engine,
          http: http,
          policy: const ReconnectPolicy(stallTimeout: stall, vodStallTimeout: Duration(seconds: 45)),
          delay: delays.call);
      await c.play(movie);
      await engine.emit(EngineState.playing);
      await engine.emit(EngineState.buffering);
      await delays.fire(stall);
      expect(c.state.phase, PlaybackPhase.buffering);
      await delays.fire(const Duration(seconds: 45));
      expect(c.state.phase, PlaybackPhase.failed);
      await c.dispose();
    });
  });

  group('controles', () {
    test('"Tentar de novo" depois de falhar recomeça do zero', () async {
      await ctl.play(live('1'));
      for (final d in [s1, s2, s3]) {
        await engine.emit(EngineState.error);
        await delays.fire(d);
      }
      await engine.emit(EngineState.error);
      expect(ctl.state.phase, PlaybackPhase.failed);
      await ctl.retry();
      expect(ctl.state.phase, PlaybackPhase.opening);
      await engine.emit(EngineState.error);
      expect(ctl.state.attempt, 1);
    });

    test('parar: estado ocioso e sinais tardios do motor são ignorados', () async {
      await ctl.play(live('1'));
      await ctl.stop();
      expect(engine.stops, 1);
      await engine.emit(EngineState.error);
      expect(ctl.state.phase, PlaybackPhase.idle);
    });
  });

  test('nenhuma mensagem de estado contém usuário ou senha da URL', () async {
    await ctl.play(live('1'));
    await engine.emit(EngineState.error);
    await delays.fire(s1);
    await delays.fire(openT);
    await delays.fire(s2);
    await engine.emit(EngineState.ended);
    for (final s in states) {
      final text = '${s.message} ${s.item}';
      expect(text, isNot(contains('SENHA')));
      expect(text, isNot(contains('USUARIO')));
    }
  });
}
