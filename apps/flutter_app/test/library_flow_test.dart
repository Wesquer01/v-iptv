// Biblioteca pessoal: favoritos, canais vistos recentemente, "continuar assistindo" e retomar filme/episódio.
// Servidor simulado, motor falso e biblioteca em memória (o SQLite é testado no pacote iptv_data).
import 'dart:async';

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
  late InMemoryLibraryStore library;
  late String sourceId;

  Future<void> start(WidgetTester tester) async {
    engine = FakeEngine();
    library = InMemoryLibraryStore();
    final store = InMemorySecretStore();
    sourceId = (await SourcesRepository(store).saveXtream(
            XtreamCredentials(server: 'iptv.example.invalid', username: 'ana', password: 'segredo')))
        .id;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        httpPortProvider.overrideWithValue(FakeServer()),
        secretStoreProvider.overrideWithValue(store),
        // Um motor novo por tela de player (o anterior é fechado ao sair).
        playerEngineFactoryProvider.overrideWithValue(() => engine = FakeEngine()),
        fullscreenProvider.overrideWithValue(FakeFullscreen()),
        playbackDelayProvider.overrideWithValue((_) => Completer<void>().future),
        libraryProvider.overrideWithValue(Library(library)),
      ],
      child: const IptvApp(),
    ));
    await tester.pumpAndSettle();
  }

  /// Sai do player (Esc) e espera a tela anterior.
  Future<void> leavePlayer(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  testWidgets('canal: estrela na lista -> "Canais favoritos"; assistir -> "Vistos recentemente"', (tester) async {
    await start(tester);
    expect(find.byKey(const Key('live-favorites')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cat-1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('fav-2')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.star), findsOneWidget); // só o canal B ficou com estrela cheia

    await tester.tap(find.byKey(const ValueKey('ch-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await leavePlayer(tester);
    expect((await library.recent(sourceId, WatchKind.live)).single.itemId, '1');

    await tester.pageBack();
    await tester.pumpAndSettle();
    // Página inicial: favoritos = B; recentes = A
    await tester.tap(find.byKey(const Key('live-favorites')));
    await tester.pumpAndSettle();
    expect(find.text('Canais favoritos'), findsOneWidget);
    expect(find.byKey(const ValueKey('ch-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('ch-1')), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('live-recent')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ch-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('ch-2')), findsNothing);
  });

  testWidgets('filme: parar no meio -> "Continuar de", faixa "Continuar assistindo" e retomada', (tester) async {
    await start(tester);
    await tester.tap(find.text('Filmes'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('continue-movie')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('vodcat-10')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('movie-55')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('btn-resume')), findsNothing);

    await tester.tap(find.byKey(const Key('fav-55')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn-watch')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    engine.emit(EngineState.playing);
    engine.emitProgress(pos: const Duration(minutes: 20), dur: const Duration(hours: 1, minutes: 42));
    await tester.pump();
    await leavePlayer(tester);

    // Voltou ao detalhe: agora oferece continuar (20:00 menos 5 s)
    expect(find.text('Continuar de 19:55'), findsOneWidget);

    // Faixa "Continuar assistindo" e favoritos na seção Filmes
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('continue-movie')), findsOneWidget);
    expect(find.byKey(const ValueKey('cw-movie-55')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('favorites-movie')), matching: find.text('1')), findsOneWidget);

    // Tocar na faixa retoma: o controle pula para 19:55 quando o vídeo começa
    await tester.tap(find.byKey(const ValueKey('cw-movie-55')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.opened.last.pathSegments.last, '55.mkv');
    engine.emit(EngineState.playing);
    engine.emitProgress(pos: const Duration(seconds: 1), dur: const Duration(hours: 1, minutes: 42));
    await tester.pump();
    expect(engine.seeks, contains(const Duration(minutes: 19, seconds: 55)));

    // Assistiu até o fim: sai de "continuar assistindo"
    engine.emitProgress(pos: const Duration(hours: 1, minutes: 41), dur: const Duration(hours: 1, minutes: 42));
    engine.emit(EngineState.ended);
    await tester.pump();
    await leavePlayer(tester);
    expect(find.byKey(const Key('continue-movie')), findsNothing);
  });

  testWidgets('série: episódio pela metade -> "Continuar T1 E1"; terminado -> "Próximo: T1 E2"', (tester) async {
    await start(tester);
    await tester.tap(find.text('Séries'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vodcat-20')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('series-300')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('btn-continue-series')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ep-801')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    engine.emit(EngineState.playing);
    engine.emitProgress(pos: const Duration(minutes: 10), dur: const Duration(minutes: 45));
    await tester.pump();
    // Antes da correção de 11/11/2026 o Esc não saía daqui: o botão "Continuar" da tela da série,
    // criado por baixo do player, roubava o foco do teclado.
    await leavePlayer(tester);
    expect(find.text('Continuar T1 E1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn-continue-series')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    engine.emit(EngineState.playing);
    engine.emitProgress(pos: const Duration(minutes: 44, seconds: 30), dur: const Duration(minutes: 45));
    engine.emit(EngineState.ended);
    await tester.pump();
    await leavePlayer(tester);
    expect(find.text('Próximo: T1 E2'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget); // episódio 1 marcado como assistido
  });
}

