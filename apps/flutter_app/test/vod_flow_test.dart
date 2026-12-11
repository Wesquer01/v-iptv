// Filmes e Séries: menu lateral -> categorias -> capas -> detalhe -> player (pausar, avançar, próximo episódio).
// Servidor simulado e motor falso.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iptv_app/src/app.dart';
import 'package:iptv_app/src/providers.dart';
import 'package:iptv_core/iptv_core.dart';

import 'add_source_flow_test.dart' show FakeServer;
import 'live_flow_test.dart' show FakeEngine, FakeFullscreen;

void main() {
  late FakeEngine engine;
  late FakeServer server;

  Future<void> start(WidgetTester tester) async {
    engine = FakeEngine();
    server = FakeServer();
    final store = InMemorySecretStore();
    await SourcesRepository(store).saveXtream(
        XtreamCredentials(server: 'iptv.example.invalid', username: 'ana', password: 'segredo'));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        httpPortProvider.overrideWithValue(server),
        secretStoreProvider.overrideWithValue(store),
        playerEngineFactoryProvider.overrideWithValue(() => engine),
        fullscreenProvider.overrideWithValue(FakeFullscreen()),
        playbackDelayProvider.overrideWithValue((_) => Completer<void>().future),
      ],
      child: const IptvApp(),
    ));
    await tester.pumpAndSettle();
  }

  Iterable<String?> actions() => server.requests.map((u) => u.queryParameters['action']);

  testWidgets('Filmes: categorias só carregam ao abrir a seção; capa -> detalhe -> assistir (mkv)', (tester) async {
    await start(tester);
    expect(actions(), isNot(contains('get_vod_categories'))); // decisão 0002: nada antes de pedir

    await tester.tap(find.text('Filmes'));
    await tester.pumpAndSettle();
    expect(find.text('Ação'), findsOneWidget);
    expect(find.text('Comédia'), findsOneWidget);
    expect(actions(), isNot(contains('get_vod_streams'))); // ainda sem filmes

    await tester.tap(find.byKey(const ValueKey('vodcat-10')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('movie-55')), findsOneWidget);
    expect(find.text('★ 7.5'), findsOneWidget);
    final vodReqs = server.requests.where((u) => u.queryParameters['action'] == 'get_vod_streams');
    expect(vodReqs.single.queryParameters['category_id'], '10'); // só a categoria aberta

    // pesquisa sem acento
    await tester.enterText(find.byKey(const Key('movie-search')), 'dois');
    await tester.pump();
    expect(find.byKey(const ValueKey('movie-55')), findsNothing);
    expect(find.byKey(const ValueKey('movie-56')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('movie-search')), '');
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('movie-55')));
    await tester.pumpAndSettle();
    expect(find.text('Sinopse do filme.'), findsOneWidget);
    expect(find.textContaining('1h 42min'), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn-watch')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.opened.single.pathSegments, ['movie', 'ana', 'segredo', '55.mkv']);
    expect(find.byKey(const Key('vod-title')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Player de filme: espaço pausa/continua, → avança 10 s, tempo na tela', (tester) async {
    await start(tester);
    await tester.tap(find.text('Filmes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vodcat-10')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('movie-55')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-watch')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    engine.emit(EngineState.playing);
    engine.emitProgress(pos: const Duration(minutes: 1, seconds: 5), dur: const Duration(hours: 1, minutes: 42, seconds: 10));
    await tester.pump();
    expect(find.text('01:05'), findsOneWidget);
    expect(find.text('1:42:10'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(engine.pauses, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(engine.resumes, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(engine.seeks.last, const Duration(minutes: 1, seconds: 15));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(engine.seeks.last, const Duration(minutes: 1, seconds: 5));

    // Filme terminou: mostra "Terminou." e não há "Próximo episódio"
    engine.emit(EngineState.ended);
    await tester.pump();
    expect(find.byKey(const Key('player-ended')), findsOneWidget);
    expect(find.byKey(const Key('btn-next-episode')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Player de filme no celular: toque mostra/esconde os controles; mouse pausa', (tester) async {
    // Bug relatado no Poco M5s: os controles sumiam e nenhum toque os trazia de volta (só voltavam com o mouse).
    await start(tester);
    await tester.tap(find.text('Filmes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vodcat-10')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('movie-55')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-watch')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    engine.emit(EngineState.playing);
    engine.emitProgress(pos: const Duration(minutes: 1), dur: const Duration(hours: 1));
    await tester.pump();

    double opacity() => tester
        .widget<AnimatedOpacity>(
            find.ancestor(of: find.byKey(const Key('btn-play-pause')), matching: find.byType(AnimatedOpacity)))
        .opacity;

    await tester.pump(const Duration(seconds: 5));
    expect(opacity(), 0, reason: 'controles somem sozinhos');

    // toque (dedo) no vídeo: controles voltam, sem pausar
    await tester.tap(find.byKey(const Key('video-area')));
    await tester.pump(const Duration(milliseconds: 350)); // espera descartar o toque duplo
    expect(opacity(), 1);
    expect(engine.pauses, 0);

    // com os controles na tela, o toque nos botões funciona (ex.: pausar pelo botão)
    await tester.tap(find.byKey(const Key('btn-play-pause')));
    await tester.pump();
    expect(engine.pauses, 1);
    engine.emitProgress(isPaused: false);
    await tester.pump();

    // segurar o dedo na linha do tempo não deixa os controles sumirem no meio
    final hold = await tester.startGesture(tester.getCenter(find.byKey(const Key('vod-seek'))));
    await tester.pump(const Duration(seconds: 6));
    expect(opacity(), 1);
    await hold.up();
    await tester.pump(const Duration(seconds: 5));
    expect(opacity(), 0, reason: 'depois de soltar, somem de novo');

    // toque de novo mostra; outro toque esconde na hora
    await tester.tap(find.byKey(const Key('video-area')));
    await tester.pump(const Duration(milliseconds: 350));
    expect(opacity(), 1);
    await tester.tap(find.byKey(const Key('video-area')), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 250)); // animação
    expect(opacity(), 0);

    // no PC (mouse), clicar no vídeo continua pausando
    final pausesBefore = engine.pauses;
    await tester.tap(find.byKey(const Key('video-area')), kind: PointerDeviceKind.mouse, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 350));
    expect(engine.pauses, pausesBefore + 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Séries: temporadas, episódios e "Próximo episódio" ao terminar', (tester) async {
    await start(tester);
    await tester.tap(find.text('Séries'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vodcat-20')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('series-300')));
    await tester.pumpAndSettle();

    expect(find.text('2 temporadas'), findsOneWidget);
    expect(find.byKey(const ValueKey('ep-801')), findsOneWidget);
    expect(find.byKey(const ValueKey('ep-901')), findsNothing); // é da temporada 2
    await tester.tap(find.byKey(const ValueKey('season-2')));
    await tester.pump();
    expect(find.byKey(const ValueKey('ep-901')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('season-1')));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('ep-801')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.opened.single.pathSegments, ['series', 'ana', 'segredo', '801.mp4']);
    expect(find.text('Série X — T1 E1'), findsOneWidget);

    engine.emit(EngineState.playing);
    await tester.pump();
    engine.emit(EngineState.ended);
    await tester.pump();
    expect(find.byKey(const Key('btn-next-episode')), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn-next-episode')));
    await tester.pump();
    expect(engine.opened.last.pathSegments.last, '802.mp4');
    expect(find.text('Série X — T1 E2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 5));
  });
}
