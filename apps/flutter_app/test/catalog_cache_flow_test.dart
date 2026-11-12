// Abrir na hora: com a lista salva, o app mostra os canais sem esperar o servidor,
// e troca pela lista atual quando ela chega. Sem internet, continua com a salva (com aviso).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iptv_app/src/app.dart';
import 'package:iptv_app/src/providers.dart';
import 'package:iptv_core/iptv_core.dart';

import 'add_source_flow_test.dart' show FakeServer;

/// Servidor que só responde quando [open] é chamado (simula servidor lento).
class GatedServer implements HttpPort {
  GatedServer(this.inner);
  final HttpPort inner;
  final _gate = Completer<void>();
  void open() => _gate.complete();

  @override
  Future<HttpResponseData> get(Uri uri, {Duration timeout = const Duration(seconds: 30)}) async {
    await _gate.future;
    return inner.get(uri, timeout: timeout);
  }
}

class OfflineServer implements HttpPort {
  @override
  Future<HttpResponseData> get(Uri uri, {Duration timeout = const Duration(seconds: 30)}) =>
      Future.error(const HttpTransportException(HttpTransportFailure.noConnection));
}

void main() {
  late InMemorySecretStore secrets;
  late InMemoryCatalogCache cache;
  late String sourceId;

  setUp(() async {
    secrets = InMemorySecretStore();
    cache = InMemoryCatalogCache();
    sourceId = (await SourcesRepository(secrets).saveXtream(
            XtreamCredentials(server: 'iptv.example.invalid', username: 'ana', password: 'segredo')))
        .id;
  });

  Future<void> openApp(WidgetTester tester, HttpPort http) async {
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(), // cada chamada = abrir o app do zero
      overrides: [
        httpPortProvider.overrideWithValue(http),
        secretStoreProvider.overrideWithValue(secrets),
        catalogCacheProvider.overrideWithValue(cache),
      ],
      child: const IptvApp(),
    ));
  }

  /// Uma lista salva "de ontem", diferente da do servidor.
  Future<void> saveOldList() => cache.saveLive(
        sourceId,
        LiveCatalogSnapshot(
          account: XtreamAccount(authenticated: true, status: 'Active', allowedFormats: const ['ts']),
          categories: const [XtreamCategory(id: '1', name: 'Infantil (salva)')],
          streams: const [XtreamLiveStream(streamId: '1', name: 'A', categoryId: '1')],
          fetchedAt: DateTime(2026, 11, 11, 21, 30),
        ),
      );

  testWidgets('1ª vez: carrega do servidor e salva a lista', (tester) async {
    await openApp(tester, FakeServer());
    await tester.pumpAndSettle();
    expect(find.text('Infantil'), findsOneWidget);
    expect(find.byKey(const Key('banner-refreshing')), findsNothing);
    expect(find.byKey(const Key('banner-offline')), findsNothing);
    final saved = await cache.loadLive(sourceId);
    expect(saved!.streams.map((s) => s.name), ['A', 'B', 'C']);
  });

  testWidgets('com lista salva: aparece NA HORA, sem esperar o servidor; depois vira a atual', (tester) async {
    await saveOldList();
    final server = GatedServer(FakeServer());
    await openApp(tester, server);
    await tester.pump();
    await tester.pump();
    // O servidor ainda não respondeu nada, e a lista já está na tela.
    expect(find.text('Infantil (salva)'), findsOneWidget);
    expect(find.byKey(const Key('banner-refreshing')), findsOneWidget);
    expect(find.textContaining('11/11 às 21:30'), findsOneWidget);

    server.open();
    await tester.pumpAndSettle();
    expect(find.text('Infantil'), findsOneWidget); // lista atual
    expect(find.text('Esportes'), findsOneWidget);
    expect(find.text('Infantil (salva)'), findsNothing);
    expect(find.byKey(const Key('banner-refreshing')), findsNothing);
    expect((await cache.loadLive(sourceId))!.categories, hasLength(2)); // a atual foi salva
  });

  testWidgets('sem internet: mostra a lista salva com aviso, e dá para abrir a categoria', (tester) async {
    await saveOldList();
    await openApp(tester, OfflineServer());
    await tester.pumpAndSettle();
    expect(find.text('Infantil (salva)'), findsOneWidget);
    expect(find.byKey(const Key('banner-offline')), findsOneWidget);
    expect(find.textContaining('Mostrando a lista salva de 11/11 às 21:30'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cat-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ch-1')), findsOneWidget);
  });

  testWidgets('sem internet e sem lista salva: erro como antes', (tester) async {
    await openApp(tester, OfflineServer());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-error')), findsOneWidget);
  });
}
