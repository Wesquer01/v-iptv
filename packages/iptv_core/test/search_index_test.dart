import 'dart:async';
import 'dart:convert';

import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

import 'support/fake_http.dart';

final creds = XtreamCredentials(server: 'iptv.example.invalid', username: 'ana', password: 'segredo');
final t0 = DateTime.utc(2026, 12, 11, 10);

/// Servidor falso de filmes: categorias 1..n; o filme "One Piece" (id 99) está nas categorias 1 e 2.
class VodServer implements HttpPort {
  VodServer({this.categories = 3, this.failing = const {}, this.delay = Duration.zero});

  final int categories;
  final Set<String> failing;
  final Duration delay;
  final requests = <Uri>[];
  var inFlight = 0, maxInFlight = 0;

  int get categoryRequests => requests.where((u) => u.queryParameters['action'] == 'get_vod_streams').length;

  @override
  Future<HttpResponseData> get(Uri uri, {Duration timeout = const Duration(seconds: 30)}) async {
    requests.add(uri);
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    try {
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      final q = uri.queryParameters;
      switch (q['action']) {
        case 'get_vod_categories':
          return FakeHttp.ok(jsonEncode([
            for (var i = 1; i <= categories; i++) {'category_id': '$i', 'category_name': 'Categoria $i'}
          ]));
        case 'get_vod_streams':
          final c = q['category_id']!;
          if (failing.contains(c)) return const HttpResponseData(statusCode: 500, body: 'erro');
          return FakeHttp.ok(jsonEncode([
            {'stream_id': 10 + int.parse(c), 'name': 'Filme da categoria $c', 'category_id': c},
            if (c == '1' || c == '2')
              {'stream_id': 99, 'name': 'One Piece', 'category_id': c, 'container_extension': 'mkv'},
          ]));
        case 'get_series_categories':
          return FakeHttp.ok('[{"category_id":"7","category_name":"Anime"}]');
        case 'get_series':
          return FakeHttp.ok('[{"series_id":5,"name":"One Piece","cover":"c.jpg","category_id":"7"}]');
      }
      return const HttpResponseData(statusCode: 404, body: '');
    } finally {
      inFlight--;
    }
  }
}

void main() {
  late InMemorySearchIndexStore store;
  late DateTime now;
  SearchIndexer indexer({int concurrency = 3}) =>
      SearchIndexer(store, now: () => now, concurrency: concurrency);

  setUp(() {
    store = InMemorySearchIndexStore();
    now = t0;
  });

  test('1ª vez: monta categoria por categoria, mostra o que já chegou, sem repetir itens, e salva', () async {
    final server = VodServer(categories: 3);
    final events = await indexer().open('s1', XtreamClient(creds, server), SearchKind.movie).toList();

    expect(events.length, 4); // uma por categoria + a final
    expect([for (final e in events.take(3)) e.doneCategories], [1, 2, 3]);
    expect(events.first.building, isTrue);
    expect(events.first.totalCategories, 3);
    final last = events.last;
    expect(last.finished, isTrue);
    expect(last.entries, hasLength(4)); // 3 filmes de categoria + One Piece uma vez só
    final hit = searchCatalog(last.entries, 'one piece').single;
    expect(hit.toMovie().containerExtension, 'mkv');

    final saved = (await store.loadIndex('s1', SearchKind.movie))!;
    expect(saved.complete, isTrue);
    expect(saved.builtAt, t0);
    expect(saved.entries, hasLength(4));
  });

  test('2ª vez (cópia recente): resposta imediata, sem ir ao servidor', () async {
    await indexer().open('s1', XtreamClient(creds, VodServer()), SearchKind.movie).drain<void>();
    final server = VodServer();
    final events = await indexer().open('s1', XtreamClient(creds, server), SearchKind.movie).toList();
    expect(events, hasLength(1));
    expect(events.single.fromCache, isTrue);
    expect(events.single.finished, isTrue);
    expect(events.single.entries, hasLength(4));
    expect(server.requests, isEmpty);
  });

  test('cópia com mais de 24 h: usa a antiga na hora e troca pela nova ao terminar', () async {
    await indexer().open('s1', XtreamClient(creds, VodServer(categories: 1)), SearchKind.movie).drain<void>();
    now = t0.add(const Duration(hours: 25));
    final events = await indexer().open('s1', XtreamClient(creds, VodServer(categories: 3)), SearchKind.movie).toList();
    expect(events, hasLength(2)); // sem resultados parciais: a antiga vale até a nova ficar pronta
    expect(events.first.fromCache, isTrue);
    expect(events.first.finished, isFalse);
    expect(events.first.entries, hasLength(2));
    expect(events.last.entries, hasLength(4));
    expect((await store.loadIndex('s1', SearchKind.movie))!.builtAt, now);
  });

  test('categoria com erro: usa as outras e refaz na próxima abertura', () async {
    final events =
        await indexer().open('s1', XtreamClient(creds, VodServer(failing: {'3'})), SearchKind.movie).toList();
    expect(events.last.failedCategories, 1);
    expect(events.last.entries, hasLength(3));
    expect((await store.loadIndex('s1', SearchKind.movie))!.complete, isFalse);

    final server = VodServer();
    final again = await indexer().open('s1', XtreamClient(creds, server), SearchKind.movie).toList();
    expect(again.first.fromCache, isTrue);
    expect(again.last.entries, hasLength(4));
    expect(server.categoryRequests, 3);
  });

  test('sem internet: mantém a cópia antiga e avisa', () async {
    await indexer().open('s1', XtreamClient(creds, VodServer()), SearchKind.movie).drain<void>();
    now = t0.add(const Duration(days: 2));
    final events = await indexer()
        .open('s1', XtreamClient(creds, ThrowingHttp(HttpTransportFailure.noConnection)), SearchKind.movie)
        .toList();
    expect(events.last.finished, isTrue);
    expect(events.last.error, 'Sem conexão com a internet.');
    expect(events.last.entries, hasLength(4));
    expect((await store.loadIndex('s1', SearchKind.movie))!.builtAt, t0); // não foi estragada
  });

  test('todas as categorias falham: não grava índice vazio', () async {
    final events = await indexer()
        .open('s1', XtreamClient(creds, VodServer(failing: {'1', '2', '3'})), SearchKind.movie)
        .toList();
    expect(events.last.error, isNotNull);
    expect(events.last.entries, isEmpty);
    expect(await store.loadIndex('s1', SearchKind.movie), isNull);
  });

  test('no máximo N pedidos ao mesmo tempo', () async {
    final server = VodServer(categories: 10, delay: const Duration(milliseconds: 5));
    await indexer(concurrency: 3).open('s1', XtreamClient(creds, server), SearchKind.movie).drain<void>();
    expect(server.categoryRequests, 10);
    expect(server.maxInFlight, 3);
  });

  test('sair da busca no meio interrompe os pedidos', () async {
    final server = VodServer(categories: 20, delay: const Duration(milliseconds: 5));
    final first = Completer<void>();
    late StreamSubscription<SearchIndexProgress> sub;
    sub = indexer(concurrency: 1).open('s1', XtreamClient(creds, server), SearchKind.movie).listen((_) {
      if (!first.isCompleted) first.complete();
    });
    await first.future;
    await sub.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(server.categoryRequests, lessThan(4));
    expect(await store.loadIndex('s1', SearchKind.movie), isNull);
  });

  test('séries também; TV ao vivo não usa índice', () async {
    final events = await indexer().open('s1', XtreamClient(creds, VodServer()), SearchKind.series).toList();
    expect(events.last.entries.single.toSeries().cover, 'c.jpg');
    expect(() => indexer().open('s1', XtreamClient(creds, VodServer()), SearchKind.live), throwsArgumentError);
  });

  test('remover a assinatura apaga os índices dela', () async {
    await indexer().open('s1', XtreamClient(creds, VodServer()), SearchKind.movie).drain<void>();
    await indexer().open('s1', XtreamClient(creds, VodServer()), SearchKind.series).drain<void>();
    await store.removeIndexes('s1');
    expect(await store.loadIndex('s1', SearchKind.movie), isNull);
    expect(await store.loadIndex('s1', SearchKind.series), isNull);
  });

  test('privacidade: o índice salvo não tem usuário, senha nem URL de reprodução', () async {
    await indexer().open('s1', XtreamClient(creds, VodServer()), SearchKind.movie).drain<void>();
    final saved = (await store.loadIndex('s1', SearchKind.movie))!;
    final text = jsonEncode([for (final e in saved.entries) e.toMap()]);
    expect(text, isNot(contains('ana')));
    expect(text, isNot(contains('segredo')));
    expect(text, isNot(contains('iptv.example.invalid')));
  });
}
