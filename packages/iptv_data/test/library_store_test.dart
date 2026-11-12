// O MESMO conjunto de testes roda na versão em memória e no SQLite: as duas precisam se comportar igual.
import 'dart:io';

import 'package:iptv_core/iptv_core.dart';
import 'package:iptv_data/iptv_data.dart';
import 'package:test/test.dart';

final t0 = DateTime.utc(2026, 11, 11, 20);

WatchEntry w(String id,
        {String src = 's1',
        WatchKind kind = WatchKind.movie,
        int minutesAgo = 0,
        int pos = 0,
        String? series,
        bool finished = false}) =>
    WatchEntry(
      sourceId: src,
      kind: kind,
      itemId: id,
      name: 'Item $id — ação & "aspas" ✓',
      imageUrl: 'https://img.example/$id.jpg',
      seriesId: series,
      seriesName: series == null ? null : 'Série $series',
      season: series == null ? null : 2,
      episodeNumber: series == null ? null : 7,
      extension: 'mkv',
      position: Duration(milliseconds: pos),
      duration: const Duration(hours: 2),
      updatedAt: t0.subtract(Duration(minutes: minutesAgo)),
      finished: finished,
    );

FavoriteEntry f(String id, {String src = 's1', FavoriteKind kind = FavoriteKind.live, int minutesAgo = 0, String? name}) =>
    FavoriteEntry(
      sourceId: src,
      kind: kind,
      itemId: id,
      name: name ?? 'Canal $id',
      addedAt: t0.subtract(Duration(minutes: minutesAgo)),
    );

void contract(String label, LibraryStore Function() create) {
  group(label, () {
    late LibraryStore s;
    setUp(() => s = create());
    tearDown(() => s.close());

    test('favoritos: adicionar, listar (mais recente primeiro), remover', () async {
      await s.addFavorite(f('1', minutesAgo: 10));
      await s.addFavorite(f('2', minutesAgo: 5));
      await s.addFavorite(f('3', kind: FavoriteKind.movie));
      await s.addFavorite(f('4', src: 's2'));
      expect([for (final x in await s.favorites('s1', FavoriteKind.live)) x.itemId], ['2', '1']);
      await s.removeFavorite('s1', FavoriteKind.live, '2');
      expect([for (final x in await s.favorites('s1', FavoriteKind.live)) x.itemId], ['1']);
    });

    test('favorito repetido atualiza o nome e mantém a data original', () async {
      await s.addFavorite(f('1', minutesAgo: 60, name: 'Antigo'));
      await s.addFavorite(f('1', minutesAgo: 0, name: 'Novo'));
      final list = await s.favorites('s1', FavoriteKind.live);
      expect(list, hasLength(1));
      expect(list.single.name, 'Novo');
      expect(list.single.addedAt, t0.subtract(const Duration(minutes: 60)));
    });

    test('assistido: todos os campos voltam iguais', () async {
      final e = w('9', kind: WatchKind.episode, series: 'S', pos: 123456, finished: true);
      await s.saveWatch(e);
      final r = (await s.watchEntry('s1', WatchKind.episode, '9'))!;
      expect([r.name, r.imageUrl, r.seriesId, r.seriesName, r.season, r.episodeNumber, r.extension],
          [e.name, e.imageUrl, 'S', 'Série S', 2, 7, 'mkv']);
      expect(r.position, const Duration(milliseconds: 123456));
      expect(r.duration, const Duration(hours: 2));
      expect(r.updatedAt, t0);
      expect(r.finished, isTrue);
      expect(await s.watchEntry('s1', WatchKind.movie, '9'), isNull); // tipo faz parte da chave
    });

    test('gravar de novo substitui', () async {
      await s.saveWatch(w('1', pos: 1000));
      await s.saveWatch(w('1', pos: 5000));
      expect((await s.watchEntry('s1', WatchKind.movie, '1'))!.position, const Duration(seconds: 5));
      expect(await s.recent('s1', WatchKind.movie), hasLength(1));
    });

    test('recentes: ordem e limite', () async {
      for (var i = 0; i < 10; i++) {
        await s.saveWatch(w('$i', minutesAgo: i));
      }
      expect([for (final x in await s.recent('s1', WatchKind.movie, limit: 3)) x.itemId], ['0', '1', '2']);
    });

    test('episódios de uma série', () async {
      await s.saveWatch(w('1', kind: WatchKind.episode, series: 'A', minutesAgo: 5));
      await s.saveWatch(w('2', kind: WatchKind.episode, series: 'A', minutesAgo: 1));
      await s.saveWatch(w('3', kind: WatchKind.episode, series: 'B'));
      expect([for (final x in await s.episodesOf('s1', 'A')) x.itemId], ['2', '1']);
    });

    test('limpar histórico antigo mantém os mais recentes', () async {
      for (var i = 0; i < 10; i++) {
        await s.saveWatch(w('$i', minutesAgo: i));
      }
      await s.saveWatch(w('x', kind: WatchKind.live, minutesAgo: 100));
      await s.trimHistory('s1', WatchKind.movie, 4);
      expect([for (final x in await s.recent('s1', WatchKind.movie)) x.itemId], ['0', '1', '2', '3']);
      expect(await s.recent('s1', WatchKind.live), hasLength(1)); // outro tipo não é afetado
    });

    test('remover assinatura apaga só os dados dela', () async {
      await s.addFavorite(f('1'));
      await s.addFavorite(f('1', src: 's2'));
      await s.saveWatch(w('1'));
      await s.saveWatch(w('1', src: 's2'));
      await s.removeSource('s1');
      expect(await s.favorites('s1', FavoriteKind.live), isEmpty);
      expect(await s.recent('s1', WatchKind.movie), isEmpty);
      expect(await s.favorites('s2', FavoriteKind.live), hasLength(1));
      expect(await s.recent('s2', WatchKind.movie), hasLength(1));
    });

    test('limpar histórico mantém favoritos', () async {
      await s.addFavorite(f('1'));
      await s.saveWatch(w('1'));
      await s.clearHistory('s1');
      expect(await s.recent('s1', WatchKind.movie), isEmpty);
      expect(await s.favorites('s1', FavoriteKind.live), hasLength(1));
    });

    test('regras do núcleo funcionam sobre este armazenamento', () async {
      final lib = Library(s, now: () => t0);
      await s.saveWatch(w('m', pos: 600000, minutesAgo: 3));
      await s.saveWatch(w('e', kind: WatchKind.episode, series: 'X', pos: 600000, minutesAgo: 1));
      expect([for (final x in await lib.continueWatching('s1')) x.itemId], ['e', 'm']);
      expect(await lib.resumePosition('s1', WatchKind.movie, 'm'), const Duration(seconds: 595));
    });
  });
}

void main() {
  contract('memória', InMemoryLibraryStore.new);
  contract('SQLite', LibraryDatabase.memory);

  group('SQLite em arquivo', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('iptv_lib_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('os dados continuam lá depois de fechar e abrir (= reiniciar o app)', () async {
      final path = '${dir.path}${Platform.pathSeparator}sub${Platform.pathSeparator}biblioteca.sqlite';
      var db = LibraryDatabase.open(path);
      await db.addFavorite(f('1'));
      await db.saveWatch(w('1', pos: 42000));
      await db.close();

      db = LibraryDatabase.open(path);
      expect(await db.favorites('s1', FavoriteKind.live), hasLength(1));
      expect((await db.watchEntry('s1', WatchKind.movie, '1'))!.position, const Duration(seconds: 42));
      await db.close();
    });

    test('1000 gravações seguidas (posição de 1000 itens) em tempo razoável', () async {
      final db = LibraryDatabase.open('${dir.path}${Platform.pathSeparator}b.sqlite');
      final sw = Stopwatch()..start();
      for (var i = 0; i < 1000; i++) {
        await db.saveWatch(w('$i', minutesAgo: i));
      }
      final writes = sw.elapsedMilliseconds;
      sw.reset();
      final r = await db.recent('s1', WatchKind.movie, limit: 300);
      final read = sw.elapsedMilliseconds;
      await db.close();
      expect(r, hasLength(300));
      // ignore: avoid_print
      print('1000 gravações: $writes ms · leitura de 300: $read ms');
      expect(writes, lessThan(10000)); // sem WAL: mais de 30 s (11/11/2026)
    });
  });
}
