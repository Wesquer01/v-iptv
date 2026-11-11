import 'dart:async';

import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

import 'support/fake_http.dart';

void main() {
  late DateTime now;
  late AsyncCache<String, int> cache;
  late int loads;

  setUp(() {
    now = DateTime.utc(2026, 11, 11, 12);
    loads = 0;
    cache = AsyncCache(ttl: const Duration(minutes: 30), maxEntries: 2, clock: () => now);
  });

  Future<int> loader() async => ++loads;

  test('guarda o resultado dentro do prazo', () async {
    expect(await cache.get('a', loader), 1);
    expect(await cache.get('a', loader), 1);
    expect(loads, 1);
  });

  test('vence o prazo: carrega de novo', () async {
    await cache.get('a', loader);
    now = now.add(const Duration(minutes: 31));
    expect(await cache.get('a', loader), 2);
  });

  test('pedidos simultâneos viram um só, e o seguinte não trava', () async {
    final c = Completer<int>();
    var n = 0;
    Future<int> slow() {
      n++;
      return c.future;
    }

    final a = cache.get('x', slow), b = cache.get('x', slow);
    c.complete(7);
    expect(await Future.wait([a, b]), [7, 7]);
    expect(n, 1);
    expect(await cache.get('x', slow).timeout(const Duration(seconds: 2)), 7);
  });

  test('erro não fica guardado: a próxima tentativa vai à rede', () async {
    var fail = true;
    Future<int> flaky() async {
      loads++;
      if (fail) throw const XtreamException(XtreamErrorKind.network, 'x');
      return 42;
    }

    await expectLater(cache.get('a', flaky), throwsA(isA<XtreamException>()));
    fail = false;
    expect(await cache.get('a', flaky), 42);
    expect(loads, 2);
  });

  test('limite de itens: sai o usado há mais tempo', () async {
    await cache.get('a', loader);
    await cache.get('b', loader);
    await cache.get('a', loader); // "a" usado agora
    await cache.get('c', loader); // sai "b"
    expect(cache.length, 2);
    await cache.get('b', loader);
    expect(loads, 4); // "b" precisou carregar de novo
  });

  test('invalidate força recarregar', () async {
    await cache.get('a', loader);
    cache.invalidate('a');
    await cache.get('a', loader);
    expect(loads, 2);
  });

  test('VodCatalog: filmes por categoria em cache; categorias diferentes, pedidos diferentes', () async {
    final http = FakeHttp.byAction({
      'get_vod_streams': '[{"stream_id":"1","name":"F","container_extension":"mkv"}]',
      'get_vod_categories': '[{"category_id":"10","category_name":"Ação"}]',
    });
    final cat = VodCatalog(XtreamClient(
        XtreamCredentials(server: 'x.invalid', username: 'u', password: 'p'), http));
    await cat.movieCategories();
    await cat.movieCategories();
    await cat.movies('10');
    await cat.movies('10');
    await cat.movies('11');
    final actions = http.requests.map((u) => '${u.queryParameters['action']}:${u.queryParameters['category_id']}');
    expect(actions, ['get_vod_categories:null', 'get_vod_streams:10', 'get_vod_streams:11']);
    cat.refreshMovies('10');
    await cat.movies('10');
    expect(http.requests, hasLength(4));
  });
}
