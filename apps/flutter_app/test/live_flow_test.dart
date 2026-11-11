// Fluxo de TV ao vivo: categoria -> canais -> pesquisa -> player -> troca de canal -> reconexão -> voltar.
// Motor FALSO (sem vídeo real) e servidor simulado.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iptv_app/src/app.dart';
import 'package:iptv_app/src/platform/mpv_engine.dart';
import 'package:iptv_app/src/providers.dart';
import 'package:iptv_core/iptv_core.dart';

import 'add_source_flow_test.dart' show FakeServer;

class FakeEngine implements AppPlayerEngine {
  final _status = StreamController<EngineStatus>.broadcast();
  final opened = <Uri>[];
  bool disposed = false;
  double? volume;

  void emit(EngineState s) => _status.add(EngineStatus(s));

  @override
  Widget buildVideoView() => const SizedBox(key: Key('fake-video'));
  @override
  Stream<EngineStatus> get status => _status.stream;
  @override
  Future<void> open(Uri uri) async => opened.add(uri);
  @override
  Future<void> stop() async {}
  @override
  Future<void> setVolume(double v) async => volume = v;
  @override
  List<MediaTrackInfo> get audioTracks => const [MediaTrackInfo(id: '1', language: 'por')];
  @override
  List<MediaTrackInfo> get subtitleTracks => const [];
  @override
  String? get selectedAudioId => '1';
  @override
  String? get selectedSubtitleId => null;
  @override
  Stream<void> get tracksChanged => const Stream.empty();
  @override
  Future<void> selectAudio(String id) async {}
  @override
  Future<void> selectSubtitle(String? id) async {}
  @override
  Future<void> dispose() async {
    disposed = true;
    await _status.close();
  }
}

void main() {
  late FakeEngine engine;

  Future<void> start(WidgetTester tester) async {
    engine = FakeEngine();
    final store = InMemorySecretStore();
    await SourcesRepository(store).saveXtream(
        XtreamCredentials(server: 'iptv.example.invalid', username: 'ana', password: 'segredo'));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        httpPortProvider.overrideWithValue(FakeServer()),
        secretStoreProvider.overrideWithValue(store),
        playerEngineFactoryProvider.overrideWithValue(() => engine),
        // Esperas de reconexão nunca terminam sozinhas no teste (controladas).
        playbackDelayProvider.overrideWithValue((_) => Completer<void>().future),
      ],
      child: const IptvApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openInfantil(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('cat-1')));
    await tester.pumpAndSettle();
  }

  testWidgets('categoria abre a lista de canais; pesquisa filtra sem acento/maiúscula', (tester) async {
    await start(tester);
    await openInfantil(tester);
    expect(find.byKey(const ValueKey('ch-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('ch-2')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('channel-search')), 'b');
    await tester.pump();
    expect(find.byKey(const ValueKey('ch-1')), findsNothing);
    expect(find.byKey(const ValueKey('ch-2')), findsOneWidget);
  });

  testWidgets('player: abre em HLS, mostra estado, troca de canal pelo teclado, reconecta e volta', (tester) async {
    await start(tester);
    await openInfantil(tester);
    await tester.tap(find.byKey(const ValueKey('ch-1')));
    await tester.pump(); // rota
    await tester.pump(const Duration(milliseconds: 400)); // animação da rota

    // Abriu o canal A em HLS (conta permite m3u8), com a URL do Xtream
    expect(find.byKey(const Key('fake-video')), findsOneWidget);
    expect(engine.opened.single.pathSegments, ['live', 'ana', 'segredo', '1.m3u8']);
    expect(find.text('A'), findsWidgets);
    expect(find.text('Abrindo canal…'), findsOneWidget);

    // Começou a tocar: o aviso some
    engine.emit(EngineState.playing);
    await tester.pump();
    expect(find.byKey(const Key('player-status')), findsNothing);

    // ↓ troca para o próximo canal: o nome muda na hora, a abertura vem 350 ms depois
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(find.byKey(const Key('player-channel-name')).evaluate().single.widget, isA<Text>()
        .having((t) => t.data, 'nome', 'B'));
    expect(engine.opened, hasLength(1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.opened.last.pathSegments.last, '2.m3u8');

    // Queda: mostra "Reconectando… (tentativa 1 de 6)"
    engine.emit(EngineState.playing);
    await tester.pump();
    engine.emit(EngineState.error);
    await tester.pump();
    expect(find.text('Reconectando… (tentativa 1 de 6)'), findsOneWidget);

    // Volume pelo teclado
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(engine.volume, 90);

    // Esc volta para a lista e libera o motor
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('channel-search')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(engine.disposed, isTrue);
  });

  testWidgets('senha da assinatura não aparece em nenhum texto da tela do player', (tester) async {
    await start(tester);
    await openInfantil(tester);
    await tester.tap(find.byKey(const ValueKey('ch-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    engine.emit(EngineState.error);
    await tester.pump();
    expect(find.textContaining('segredo'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 5));
  });
}
