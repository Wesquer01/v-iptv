// Cópia local da lista de TV ao vivo no SQLite (banco v2).
import 'dart:convert';
import 'dart:io';

import 'package:iptv_core/iptv_core.dart';
import 'package:iptv_data/iptv_data.dart';
import 'package:sqlite3/sqlite3.dart' as raw;
import 'package:test/test.dart';

final t0 = DateTime.utc(2026, 11, 12, 10);

LiveCatalogSnapshot snapshot(int channels, {String suffix = ''}) => LiveCatalogSnapshot(
      account: XtreamAccount(
        authenticated: true,
        status: 'Active',
        expiresAt: DateTime.utc(2026, 11, 13),
        activeConnections: 0,
        maxConnections: 1,
        allowedFormats: const ['m3u8', 'ts'],
        serverTimezone: 'America/Sao_Paulo',
      ),
      categories: const [
        XtreamCategory(id: '9', name: 'Esportes ⚽'),
        XtreamCategory(id: '1', name: 'Notícias', parentId: '0x'),
      ],
      streams: [
        for (var i = 0; i < channels; i++)
          XtreamLiveStream(
            streamId: '${1000 + i}',
            name: 'Canal $i$suffix — "HD"',
            number: i.isEven ? i : null,
            icon: i.isEven ? 'https://logo.example/$i.png' : null,
            epgChannelId: 'ch$i.br',
            categoryId: i.isEven ? '9' : '1',
            categoryIds: i % 3 == 0 ? const ['9', '1'] : const [],
            hasArchive: i % 5 == 0,
            archiveDays: i % 5 == 0 ? 7 : null,
            addedAt: i.isEven ? DateTime.utc(2025, 1, 1 + i % 28) : null,
          ),
      ],
      fetchedAt: t0,
    );

void main() {
  test('salvar e ler: tudo volta igual, na mesma ordem', () async {
    final db = LibraryDatabase.memory();
    final s = snapshot(30);
    await db.saveLive('s1', s);
    final r = (await db.loadLive('s1'))!;
    expect(r.fetchedAt, t0);
    expect([r.account.status, r.account.expiresAt, r.account.maxConnections, r.account.allowedFormats, r.account.serverTimezone],
        ['Active', DateTime.utc(2026, 11, 13), 1, ['m3u8', 'ts'], 'America/Sao_Paulo']);
    expect([for (final c in r.categories) '${c.id}:${c.name}:${c.parentId}'], ['9:Esportes ⚽:null', '1:Notícias:0x']);
    expect(r.streams, hasLength(30));
    for (var i = 0; i < 30; i++) {
      final a = s.streams[i], b = r.streams[i];
      expect([b.streamId, b.name, b.number, b.icon, b.epgChannelId, b.categoryId, b.categoryIds, b.hasArchive, b.archiveDays, b.addedAt],
          [a.streamId, a.name, a.number, a.icon, a.epgChannelId, a.categoryId, a.categoryIds, a.hasArchive, a.archiveDays, a.addedAt],
          reason: 'canal $i');
    }
    await db.close();
  });

  test('salvar de novo substitui tudo (canal que saiu do servidor some)', () async {
    final db = LibraryDatabase.memory();
    await db.saveLive('s1', snapshot(10));
    await db.saveLive('s1', snapshot(3, suffix: ' v2'));
    final r = (await db.loadLive('s1'))!;
    expect(r.streams.map((s) => s.name), ['Canal 0 v2 — "HD"', 'Canal 1 v2 — "HD"', 'Canal 2 v2 — "HD"']);
    await db.close();
  });

  test('id repetido na lista do servidor não quebra a gravação', () async {
    final db = LibraryDatabase.memory();
    final s = snapshot(2);
    final dup = LiveCatalogSnapshot(
        account: s.account, categories: s.categories, streams: [...s.streams, s.streams.first], fetchedAt: t0);
    await db.saveLive('s1', dup);
    expect((await db.loadLive('s1'))!.streams, hasLength(2));
    await db.close();
  });

  test('assinaturas separadas; remover assinatura apaga a cópia dela', () async {
    final db = LibraryDatabase.memory();
    expect(await db.loadLive('s1'), isNull);
    await db.saveLive('s1', snapshot(5));
    await db.saveLive('s2', snapshot(2));
    await db.removeSource('s1');
    expect(await db.loadLive('s1'), isNull);
    expect((await db.loadLive('s2'))!.streams, hasLength(2));
    await db.close();
  });

  group('em arquivo', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('iptv_cat_');
      path = '${dir.path}${Platform.pathSeparator}biblioteca.sqlite';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('banco da versão 1 (de 11/11) é atualizado até a atual sem perder favoritos', () async {
      // Cria um banco exatamente como a versão 1 deixava.
      final v1 = raw.sqlite3.open(path);
      v1.execute('''CREATE TABLE favorites (source_id TEXT NOT NULL, kind TEXT NOT NULL, item_id TEXT NOT NULL,
        name TEXT NOT NULL, image_url TEXT, added_at INTEGER NOT NULL, PRIMARY KEY (source_id, kind, item_id))''');
      v1.execute('CREATE INDEX favorites_recent ON favorites (source_id, kind, added_at DESC)');
      v1.execute('''CREATE TABLE watch (source_id TEXT NOT NULL, kind TEXT NOT NULL, item_id TEXT NOT NULL,
        name TEXT NOT NULL, image_url TEXT, series_id TEXT, series_name TEXT, season INTEGER, episode INTEGER,
        extension TEXT, position_ms INTEGER NOT NULL, duration_ms INTEGER NOT NULL, updated_at INTEGER NOT NULL,
        finished INTEGER NOT NULL, PRIMARY KEY (source_id, kind, item_id))''');
      v1.execute('CREATE INDEX watch_recent ON watch (source_id, kind, updated_at DESC)');
      v1.execute('CREATE INDEX watch_series ON watch (source_id, series_id) WHERE series_id IS NOT NULL');
      v1.execute("INSERT INTO favorites VALUES ('s1', 'live', '7', 'Canal 7', NULL, 0)");
      v1.execute('PRAGMA user_version = 1');
      v1.close();

      final db = LibraryDatabase.open(path);
      expect([for (final f in await db.favorites('s1', FavoriteKind.live)) f.name], ['Canal 7']);
      await db.saveLive('s1', snapshot(3));
      expect((await db.loadLive('s1'))!.streams, hasLength(3));
      await db.close();
      final check = raw.sqlite3.open(path);
      expect(check.select('PRAGMA user_version').single.values.single, 3);
      check.close();
    });

    test('o arquivo não contém usuário nem senha', () async {
      // A conta vem do login, cuja resposta bruta traz usuário e senha: só os campos normalizados entram.
      final account = XtreamAccount.fromJson(jsonDecode(
          '{"user_info":{"username":"usuario.secreto","password":"senha.secreta","auth":1,"status":"Active"},'
          '"server_info":{"url":"servidor.secreto"}}') as Map<String, Object?>);
      final s = snapshot(3);
      final db = LibraryDatabase.open(path);
      await db.saveLive('s1', LiveCatalogSnapshot(account: account, categories: s.categories, streams: s.streams, fetchedAt: t0));
      await db.close();
      final bytes = latin1.decode(File(path).readAsBytesSync(), allowInvalid: true);
      for (final secret in ['usuario.secreto', 'senha.secreta', 'servidor.secreto']) {
        expect(bytes.contains(secret), isFalse, reason: secret);
      }
    });

    test('desempenho: 100.000 canais (lista muito grande)', () async {
      final big = snapshot(100000);
      var db = LibraryDatabase.open(path);
      final sw = Stopwatch()..start();
      await db.saveLive('s1', big);
      final save = sw.elapsedMilliseconds;
      await db.close();
      db = LibraryDatabase.open(path); // = abrir o app de novo
      sw.reset();
      final r = await db.loadLive('s1');
      final load = sw.elapsedMilliseconds;
      await db.close();
      expect(r!.streams, hasLength(100000));
      final mb = File(path).lengthSync() / (1024 * 1024);
      // ignore: avoid_print
      print('100.000 canais: gravar $save ms · ler $load ms · arquivo ${mb.toStringAsFixed(1)} MB');
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
