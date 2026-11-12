import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

const src = 'src1';
final t0 = DateTime.utc(2026, 11, 11, 20);

WatchEntry movie(String id, {int pos = 0, int dur = 0, int minutesAgo = 0, bool finished = false}) => WatchEntry(
      sourceId: src,
      kind: WatchKind.movie,
      itemId: id,
      name: 'Filme $id',
      position: Duration(seconds: pos),
      duration: Duration(seconds: dur),
      updatedAt: t0.subtract(Duration(minutes: minutesAgo)),
      finished: finished,
    );

WatchEntry episode(String id, String series, {int pos = 0, int dur = 2700, int minutesAgo = 0, bool finished = false}) =>
    WatchEntry(
      sourceId: src,
      kind: WatchKind.episode,
      itemId: id,
      name: 'Ep $id',
      seriesId: series,
      seriesName: 'Série $series',
      season: 1,
      episodeNumber: int.parse(id),
      position: Duration(seconds: pos),
      duration: Duration(seconds: dur),
      updatedAt: t0.subtract(Duration(minutes: minutesAgo)),
      finished: finished,
    );

/// Relógio controlado.
class Clock {
  DateTime t = t0;
  DateTime now() => t;
  void advance(Duration d) => t = t.add(d);
}

void main() {
  group('WatchPolicy', () {
    const p = WatchPolicy();
    test('terminado: faltando menos de 90 s ou passou de 95%', () {
      expect(p.isFinished(const Duration(minutes: 100), const Duration(minutes: 120)), isFalse);
      expect(p.isFinished(const Duration(minutes: 115), const Duration(minutes: 120)), isTrue); // 95,8%
      expect(p.isFinished(const Duration(seconds: 2620), const Duration(seconds: 2700)), isTrue); // faltam 80 s
      expect(p.isFinished(const Duration(minutes: 5), Duration.zero), isFalse); // duração desconhecida
    });

    test('retomar: volta 5 s; menos de 30 s ou terminado começa do início; ao vivo nunca', () {
      expect(p.resumeAt(movie('1', pos: 600, dur: 7200)), const Duration(seconds: 595));
      expect(p.resumeAt(movie('1', pos: 20, dur: 7200)), isNull);
      expect(p.resumeAt(movie('1', pos: 7100, dur: 7200, finished: true)), isNull);
      expect(p.resumeAt(null), isNull);
      final live = WatchEntry(
          sourceId: src, kind: WatchKind.live, itemId: '9', name: 'Canal', position: const Duration(minutes: 5), updatedAt: t0);
      expect(p.resumeAt(live), isNull);
    });
  });

  group('Library', () {
    late InMemoryLibraryStore store;
    late Library lib;
    setUp(() {
      store = InMemoryLibraryStore();
      lib = Library(store, now: () => t0);
    });

    test('favoritar e desfavoritar', () async {
      expect(await lib.toggleFavorite(src, FavoriteKind.live, '10', name: 'Canal 10'), isTrue);
      expect(await lib.favoriteIds(src, FavoriteKind.live), {'10'});
      expect(await lib.favoriteIds(src, FavoriteKind.movie), isEmpty); // tipos separados
      expect(await lib.favoriteIds('outra', FavoriteKind.live), isEmpty); // assinaturas separadas
      expect(await lib.toggleFavorite(src, FavoriteKind.live, '10', name: 'Canal 10'), isFalse);
      expect(await lib.favoriteIds(src, FavoriteKind.live), isEmpty);
    });

    test('continuar assistindo: só começados e não terminados, mais recente primeiro', () async {
      await store.saveWatch(movie('a', pos: 600, dur: 7200, minutesAgo: 30));
      await store.saveWatch(movie('b', pos: 10, dur: 7200, minutesAgo: 5)); // menos de 30 s
      await store.saveWatch(movie('c', pos: 7150, dur: 7200, minutesAgo: 1, finished: true));
      await store.saveWatch(movie('d', pos: 1200, dur: 7200, minutesAgo: 2));
      final list = await lib.continueWatching(src);
      expect([for (final e in list) e.itemId], ['d', 'a']);
    });

    test('avisa as telas depois de favoritar e de gravar posição', () async {
      var n = 0;
      final sub = lib.changes.listen((_) => n++);
      await lib.toggleFavorite(src, FavoriteKind.movie, '1', name: 'F');
      final rec = lib.recorder();
      await rec.start(movie('1'));
      await rec.stop();
      await Future<void>.delayed(Duration.zero);
      expect(n, greaterThanOrEqualTo(2));
      await sub.cancel();
    });

    test('séries: só o episódio mais recente de cada série conta', () async {
      // Série X: assistiu o 1 inteiro e parou no meio do 2 -> aparece o 2.
      await store.saveWatch(episode('1', 'X', pos: 2690, minutesAgo: 20, finished: true));
      await store.saveWatch(episode('2', 'X', pos: 900, minutesAgo: 10));
      // Série Y: parou no meio do 5 e depois terminou o 6 -> não aparece (o 6 é o mais recente).
      await store.saveWatch(episode('5', 'Y', pos: 900, minutesAgo: 40));
      await store.saveWatch(episode('6', 'Y', pos: 2690, minutesAgo: 3, finished: true));
      final list = await lib.continueWatching(src);
      expect([for (final e in list) '${e.seriesId}${e.itemId}'], ['X2']);
    });
  });

  group('WatchRecorder', () {
    late InMemoryLibraryStore store;
    late Clock clock;
    late WatchRecorder rec;
    setUp(() {
      store = InMemoryLibraryStore();
      clock = Clock();
      rec = WatchRecorder(store, now: clock.now);
    });

    Future<WatchEntry?> saved(String id) => store.watchEntry(src, WatchKind.movie, id);

    test('grava ao começar (entra no histórico mesmo saindo logo)', () async {
      await rec.start(movie('1'));
      expect(await saved('1'), isNotNull);
    });

    test('grava a posição no máximo a cada 15 s, e ao parar', () async {
      await rec.start(movie('1'));
      clock.advance(const Duration(seconds: 5));
      rec.onProgress(const Duration(seconds: 5), const Duration(hours: 2));
      await Future<void>.delayed(Duration.zero);
      expect((await saved('1'))!.position, Duration.zero); // ainda não: menos de 15 s
      clock.advance(const Duration(seconds: 11));
      rec.onProgress(const Duration(seconds: 16), const Duration(hours: 2));
      await Future<void>.delayed(Duration.zero);
      expect((await saved('1'))!.position, const Duration(seconds: 16));
      clock.advance(const Duration(seconds: 3));
      rec.onProgress(const Duration(seconds: 19), const Duration(hours: 2));
      await rec.stop();
      expect((await saved('1'))!.position, const Duration(seconds: 19));
    });

    test('marca terminado perto do fim', () async {
      await rec.start(movie('1', dur: 7200));
      rec.onProgress(const Duration(seconds: 7150), const Duration(seconds: 7200));
      await rec.stop();
      expect((await saved('1'))!.finished, isTrue);
    });

    test('ao retomar, posições do início do vídeo (antes do pulo) não apagam a posição salva', () async {
      await rec.start(movie('1', pos: 3000, dur: 7200)); // vai retomar em 50 min
      clock.advance(const Duration(seconds: 2));
      rec.onProgress(const Duration(milliseconds: 400), const Duration(seconds: 7200)); // antes do pulo
      await rec.stop();
      expect((await saved('1'))!.position, const Duration(seconds: 3000));
    });

    test('ao retomar, depois do pulo grava normalmente', () async {
      await rec.start(movie('1', pos: 3000, dur: 7200));
      clock.advance(const Duration(seconds: 2));
      rec.onProgress(const Duration(seconds: 3001), const Duration(seconds: 7200));
      clock.advance(const Duration(seconds: 20));
      rec.onProgress(const Duration(seconds: 3020), const Duration(seconds: 7200));
      await rec.stop();
      expect((await saved('1'))!.position, const Duration(seconds: 3020));
    });

    test('se a pessoa voltar para o início de propósito, depois de 30 s isso passa a valer', () async {
      await rec.start(movie('1', pos: 3000, dur: 7200));
      clock.advance(const Duration(seconds: 31));
      rec.onProgress(const Duration(seconds: 40), const Duration(seconds: 7200));
      await rec.stop();
      expect((await saved('1'))!.position, const Duration(seconds: 40));
    });

    test('trocar de item grava o anterior', () async {
      await rec.start(movie('1'));
      clock.advance(const Duration(seconds: 5));
      rec.onProgress(const Duration(seconds: 5), const Duration(hours: 1));
      await rec.start(movie('2'));
      expect((await saved('1'))!.position, const Duration(seconds: 5));
      expect(rec.current!.itemId, '2');
    });

    test('posição que chega logo depois de trocar vai para o item NOVO', () async {
      await rec.start(movie('1'));
      clock.advance(const Duration(seconds: 5));
      rec.onProgress(const Duration(seconds: 5), const Duration(hours: 1));
      final pending = rec.start(movie('2')); // sem esperar, como a tela faz
      clock.advance(const Duration(seconds: 20));
      rec.onProgress(const Duration(seconds: 3), const Duration(hours: 1)); // já é do 2
      await pending;
      await rec.stop();
      expect((await saved('1'))!.position, const Duration(seconds: 5));
      expect((await saved('2'))!.position, const Duration(seconds: 3));
    });

    test('erro do banco não quebra nada (vai para onError)', () async {
      final errors = <Object>[];
      final r = WatchRecorder(_FailingStore(), now: clock.now, onError: errors.add);
      await r.start(movie('1'));
      await r.stop();
      expect(errors, isNotEmpty);
    });

    test('canal ao vivo: entra no histórico, sem posição', () async {
      await rec.start(WatchEntry(sourceId: src, kind: WatchKind.live, itemId: '7', name: 'Canal 7', updatedAt: t0));
      rec.onProgress(const Duration(minutes: 10), Duration.zero);
      await rec.stop();
      final e = await store.watchEntry(src, WatchKind.live, '7');
      expect(e!.position, Duration.zero);
    });

    test('histórico limitado ao começar um item', () async {
      for (var i = 0; i < Library.historyLimit + 5; i++) {
        await store.saveWatch(movie('$i', minutesAgo: 1000 - i));
      }
      await rec.start(movie('novo'));
      expect((await store.recent(src, WatchKind.movie, limit: 1000)).length, Library.historyLimit);
      expect(await saved('novo'), isNotNull);
    });
  });
}

class _FailingStore extends InMemoryLibraryStore {
  @override
  Future<void> saveWatch(WatchEntry entry) async => throw StateError('disco cheio');
}
