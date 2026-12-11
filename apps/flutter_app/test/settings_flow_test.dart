// Configurações: escolher a decodificação, ela fica salva e o próximo player usa a escolha.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iptv_app/src/app.dart';
import 'package:iptv_app/src/platform/library_store.dart';
import 'package:iptv_app/src/platform/mpv_engine.dart';
import 'package:iptv_app/src/providers.dart';
import 'package:iptv_core/iptv_core.dart';

import 'add_source_flow_test.dart' show FakeServer;

void main() {
  testWidgets('trocar para "Processador": salva e vale para o próximo motor criado', (tester) async {
    final secrets = InMemorySecretStore();
    await SourcesRepository(secrets).saveXtream(
        XtreamCredentials(server: 'iptv.example.invalid', username: 'ana', password: 'segredo'));
    final settings = InMemorySettingsStore();
    late ProviderContainer container;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        httpPortProvider.overrideWithValue(FakeServer()),
        secretStoreProvider.overrideWithValue(secrets),
        localStoresProvider.overrideWithValue(LocalStores(InMemoryLibraryStore(), InMemoryCatalogCache(), settings)),
      ],
      child: Consumer(builder: (context, ref, _) {
        container = ProviderScope.containerOf(context);
        return const IptvApp();
      }),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn-settings')));
    await tester.pumpAndSettle();
    expect(tester.widget<RadioGroup<VideoDecoding>>(find.byType(RadioGroup<VideoDecoding>)).groupValue,
        VideoDecoding.hardware);
    await tester.tap(find.byKey(const Key('decoding-software')));
    await tester.pumpAndSettle();

    expect(AppSettings.fromMap(await settings.readSettings()).videoDecoding, VideoDecoding.software);
    expect(container.read(settingsProvider).videoDecoding, VideoDecoding.software);
    // O motor real não é criado no teste (precisa do libmpv); confere a escolha que ele receberia.
    expect(MpvEngine.hwdecFor(container.read(settingsProvider).videoDecoding), 'no');
    expect(MpvEngine.hwdecFor(VideoDecoding.hardware, windows: true), 'auto');
    expect(MpvEngine.hwdecFor(VideoDecoding.hardware, windows: false), isNull); // Android: o media_kit decide
    expect(MpvEngine.hwdecFor(VideoDecoding.software, windows: false), 'no');
  });

  testWidgets('configuração salva é carregada ao abrir o app', (tester) async {
    final secrets = InMemorySecretStore();
    await SourcesRepository(secrets).saveXtream(
        XtreamCredentials(server: 'iptv.example.invalid', username: 'ana', password: 'segredo'));
    final settings = InMemorySettingsStore();
    await settings.writeSettings(const AppSettings(videoDecoding: VideoDecoding.software).toMap());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        httpPortProvider.overrideWithValue(FakeServer()),
        secretStoreProvider.overrideWithValue(secrets),
        localStoresProvider.overrideWithValue(LocalStores(InMemoryLibraryStore(), InMemoryCatalogCache(), settings)),
      ],
      child: const IptvApp(),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-settings')));
    await tester.pumpAndSettle();
    expect(tester.widget<RadioGroup<VideoDecoding>>(find.byType(RadioGroup<VideoDecoding>)).groupValue,
        VideoDecoding.software);
  });
}
