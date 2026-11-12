import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

import 'support/fake_http.dart';

const login = '{"user_info":{"auth":1,"status":"Active","allowed_output_formats":["m3u8","ts"]},"server_info":{}}';
const cats = '[{"category_id":"1","category_name":"Notícias"}]';
const streamsV1 = '[{"stream_id":1,"name":"Canal Velho","category_id":"1"}]';
const streamsV2 = '[{"stream_id":1,"name":"Canal Novo","category_id":"1"},{"stream_id":2,"name":"Outro","category_id":"1"}]';

final creds = XtreamCredentials(server: 'iptv.example.invalid', username: 'u', password: 'p');
final t0 = DateTime.utc(2026, 11, 12, 10);

XtreamClient clientWith(String streams) =>
    XtreamClient(creds, FakeHttp.byAction({'': login, 'get_live_categories': cats, 'get_live_streams': streams}));

XtreamClient offline() => XtreamClient(creds, ThrowingHttp(HttpTransportFailure.noConnection));

void main() {
  late InMemoryCatalogCache cache;
  late LiveCatalogLoader loader;
  setUp(() {
    cache = InMemoryCatalogCache();
    loader = LiveCatalogLoader(cache, now: () => t0);
  });

  List<String> names(LiveCatalogUpdate u) => [for (final s in u.snapshot.streams) s.name];

  test('primeira vez (sem cópia): só a lista do servidor, e ela é salva', () async {
    final ups = await loader.load('s1', clientWith(streamsV1)).toList();
    expect(ups, hasLength(1));
    expect(ups.single.fromCache, isFalse);
    expect(names(ups.single), ['Canal Velho']);
    expect((await cache.loadLive('s1'))!.fetchedAt, t0);
  });

  test('com cópia: mostra a salva na hora e depois troca pela atual', () async {
    await loader.load('s1', clientWith(streamsV1)).drain<void>();
    final ups = await loader.load('s1', clientWith(streamsV2)).toList();
    expect(ups, hasLength(2));
    expect([ups[0].fromCache, ups[0].refreshing], [true, true]);
    expect(names(ups[0]), ['Canal Velho']);
    expect([ups[1].fromCache, ups[1].refreshing], [false, false]);
    expect(names(ups[1]), ['Canal Novo', 'Outro']);
    expect((await cache.loadLive('s1'))!.streams, hasLength(2)); // a nova foi salva
  });

  test('sem internet, com cópia: continua com a salva e informa o erro', () async {
    await loader.load('s1', clientWith(streamsV1)).drain<void>();
    final ups = await loader.load('s1', offline()).toList();
    expect(ups.last.fromCache, isTrue);
    expect(ups.last.refreshing, isFalse);
    expect(ups.last.refreshError, isA<XtreamException>());
    expect(names(ups.last), ['Canal Velho']);
  });

  test('sem internet e sem cópia: erro, como antes', () async {
    await expectLater(loader.load('s1', offline()).toList(), throwsA(isA<XtreamException>()));
  });

  test('cópia de uma assinatura não aparece em outra', () async {
    await loader.load('s1', clientWith(streamsV1)).drain<void>();
    final ups = await loader.load('s2', clientWith(streamsV2)).toList();
    expect(ups, hasLength(1));
    expect(ups.single.fromCache, isFalse);
  });

  test('cópia local com defeito não impede abrir pela rede', () async {
    final errors = <Object>[];
    final l = LiveCatalogLoader(_BrokenCache(), onCacheError: errors.add);
    final ups = await l.load('s1', clientWith(streamsV1)).toList();
    expect(names(ups.single), ['Canal Velho']);
    expect(errors, hasLength(2)); // leitura e gravação falharam, sem quebrar
  });
}

class _BrokenCache implements CatalogCacheStore {
  @override
  Future<LiveCatalogSnapshot?> loadLive(String sourceId) async => throw StateError('arquivo corrompido');
  @override
  Future<void> saveLive(String sourceId, LiveCatalogSnapshot snapshot) async => throw StateError('disco cheio');
  @override
  Future<void> removeCatalog(String sourceId) async {}
}
