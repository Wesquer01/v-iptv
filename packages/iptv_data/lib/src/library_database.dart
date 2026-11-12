// Banco local da biblioteca pessoal (favoritos, histórico, "continuar assistindo").
// SQLite via drift, com SQL escrito à mão (sem geração de código): são poucas tabelas,
// e assim o projeto não depende do build_runner. O drift roda o SQLite numa thread
// separada (createInBackground): consultas nunca travam a tela.
//
// PRIVACIDADE: nada de URL de reprodução aqui (contém usuário/senha). Só ids, nomes e capas.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:iptv_core/iptv_core.dart';

/// Um arquivo só para a assinatura inteira: biblioteca pessoal + cópia local das listas.
class LibraryDatabase extends GeneratedDatabase implements LibraryStore, CatalogCacheStore, SettingsStore {
  LibraryDatabase._(super.executor);

  /// Banco em arquivo (cria a pasta se preciso).
  factory LibraryDatabase.open(String filePath) {
    final f = File(filePath);
    f.parent.createSync(recursive: true);
    return LibraryDatabase._(NativeDatabase.createInBackground(f));
  }

  /// Banco em memória (testes).
  factory LibraryDatabase.memory() => LibraryDatabase._(NativeDatabase.memory());

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => const [];

  /// Versão do esquema. Ao mudar tabelas: aumentar e acrescentar um passo em [_steps].
  @override
  int get schemaVersion => _steps.length;

  /// Passo i leva o banco da versão i para i+1. NUNCA alterar um passo já publicado.
  static const _steps = <List<String>>[
    // v1 — 11/11/2026
    [
      '''CREATE TABLE favorites (
        source_id TEXT NOT NULL,
        kind TEXT NOT NULL,
        item_id TEXT NOT NULL,
        name TEXT NOT NULL,
        image_url TEXT,
        added_at INTEGER NOT NULL,
        PRIMARY KEY (source_id, kind, item_id)
      )''',
      'CREATE INDEX favorites_recent ON favorites (source_id, kind, added_at DESC)',
      '''CREATE TABLE watch (
        source_id TEXT NOT NULL,
        kind TEXT NOT NULL,
        item_id TEXT NOT NULL,
        name TEXT NOT NULL,
        image_url TEXT,
        series_id TEXT,
        series_name TEXT,
        season INTEGER,
        episode INTEGER,
        extension TEXT,
        position_ms INTEGER NOT NULL,
        duration_ms INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        finished INTEGER NOT NULL,
        PRIMARY KEY (source_id, kind, item_id)
      )''',
      'CREATE INDEX watch_recent ON watch (source_id, kind, updated_at DESC)',
      'CREATE INDEX watch_series ON watch (source_id, series_id) WHERE series_id IS NOT NULL',
    ],
    // v2 — 12/11/2026: cópia local da lista de TV ao vivo (abrir o app na hora).
    [
      '''CREATE TABLE catalog_meta (
        source_id TEXT NOT NULL,
        kind TEXT NOT NULL,
        fetched_at INTEGER NOT NULL,
        account_json TEXT,
        PRIMARY KEY (source_id, kind)
      )''',
      '''CREATE TABLE live_categories (
        source_id TEXT NOT NULL,
        position INTEGER NOT NULL,
        category_id TEXT NOT NULL,
        name TEXT NOT NULL,
        parent_id TEXT,
        PRIMARY KEY (source_id, category_id)
      )''',
      '''CREATE TABLE live_streams (
        source_id TEXT NOT NULL,
        position INTEGER NOT NULL,
        stream_id TEXT NOT NULL,
        name TEXT NOT NULL,
        num INTEGER,
        icon TEXT,
        epg_id TEXT,
        category_id TEXT,
        category_ids TEXT,
        has_archive INTEGER NOT NULL,
        archive_days INTEGER,
        added_at INTEGER,
        PRIMARY KEY (source_id, stream_id)
      )''',
      'CREATE INDEX live_streams_order ON live_streams (source_id, position)',
    ],
    // v3 — 12/11/2026: configurações do app.
    [
      'CREATE TABLE settings (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL)',
    ],
  ];

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async => _migrate(0, schemaVersion),
        onUpgrade: (m, from, to) async => _migrate(from, to),
        beforeOpen: (details) async {
          // WAL + synchronous=NORMAL: cada gravação deixa de esperar o disco duas vezes.
          // Medido em 11/11/2026: sem isso, 1000 gravações levaram mais de 30 s neste PC.
          // Seguro contra queda do app; numa queda de energia pode perder só as últimas gravações.
          await customStatement('PRAGMA journal_mode = WAL');
          await customStatement('PRAGMA synchronous = NORMAL');
          // Banco de uma versão MAIS NOVA do app (ex.: voltou para uma versão antiga): não mexe.
          if (details.versionBefore != null && details.versionBefore! > schemaVersion) {
            throw StateError('Banco de uma versão mais nova do app (${details.versionBefore}).');
          }
        },
      );

  Future<void> _migrate(int from, int to) async {
    await transaction(() async {
      for (var v = from; v < to; v++) {
        for (final sql in _steps[v]) {
          await customStatement(sql);
        }
      }
    });
  }

  // ---------- Conversões ----------

  static int _ms(DateTime d) => d.toUtc().millisecondsSinceEpoch;
  static DateTime _date(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  static FavoriteEntry _fav(QueryRow r) => FavoriteEntry(
        sourceId: r.read<String>('source_id'),
        kind: FavoriteKind.values.byName(r.read<String>('kind')),
        itemId: r.read<String>('item_id'),
        name: r.read<String>('name'),
        imageUrl: r.readNullable<String>('image_url'),
        addedAt: _date(r.read<int>('added_at')),
      );

  static WatchEntry _watch(QueryRow r) => WatchEntry(
        sourceId: r.read<String>('source_id'),
        kind: WatchKind.values.byName(r.read<String>('kind')),
        itemId: r.read<String>('item_id'),
        name: r.read<String>('name'),
        imageUrl: r.readNullable<String>('image_url'),
        seriesId: r.readNullable<String>('series_id'),
        seriesName: r.readNullable<String>('series_name'),
        season: r.readNullable<int>('season'),
        episodeNumber: r.readNullable<int>('episode'),
        extension: r.readNullable<String>('extension'),
        position: Duration(milliseconds: r.read<int>('position_ms')),
        duration: Duration(milliseconds: r.read<int>('duration_ms')),
        updatedAt: _date(r.read<int>('updated_at')),
        finished: r.read<int>('finished') != 0,
      );

  // ---------- LibraryStore ----------

  @override
  Future<List<FavoriteEntry>> favorites(String sourceId, FavoriteKind kind) async {
    final rows = await customSelect(
      'SELECT * FROM favorites WHERE source_id = ? AND kind = ? ORDER BY added_at DESC, item_id',
      variables: [Variable.withString(sourceId), Variable.withString(kind.name)],
    ).get();
    return rows.map(_fav).toList();
  }

  @override
  Future<void> addFavorite(FavoriteEntry e) => customStatement(
        'INSERT INTO favorites (source_id, kind, item_id, name, image_url, added_at) VALUES (?, ?, ?, ?, ?, ?) '
        'ON CONFLICT (source_id, kind, item_id) DO UPDATE SET name = excluded.name, image_url = excluded.image_url',
        [e.sourceId, e.kind.name, e.itemId, e.name, e.imageUrl, _ms(e.addedAt)],
      );

  @override
  Future<void> removeFavorite(String sourceId, FavoriteKind kind, String itemId) => customStatement(
        'DELETE FROM favorites WHERE source_id = ? AND kind = ? AND item_id = ?',
        [sourceId, kind.name, itemId],
      );

  @override
  Future<void> saveWatch(WatchEntry e) => customStatement(
        'INSERT OR REPLACE INTO watch (source_id, kind, item_id, name, image_url, series_id, series_name, season, '
        'episode, extension, position_ms, duration_ms, updated_at, finished) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          e.sourceId, e.kind.name, e.itemId, e.name, e.imageUrl, e.seriesId, e.seriesName, e.season, //
          e.episodeNumber, e.extension, e.position.inMilliseconds, e.duration.inMilliseconds,
          _ms(e.updatedAt), e.finished ? 1 : 0,
        ],
      );

  @override
  Future<WatchEntry?> watchEntry(String sourceId, WatchKind kind, String itemId) async {
    final r = await customSelect(
      'SELECT * FROM watch WHERE source_id = ? AND kind = ? AND item_id = ?',
      variables: [Variable.withString(sourceId), Variable.withString(kind.name), Variable.withString(itemId)],
    ).getSingleOrNull();
    return r == null ? null : _watch(r);
  }

  @override
  Future<List<WatchEntry>> recent(String sourceId, WatchKind kind, {int limit = 50}) async {
    final rows = await customSelect(
      'SELECT * FROM watch WHERE source_id = ? AND kind = ? ORDER BY updated_at DESC, item_id LIMIT ?',
      variables: [Variable.withString(sourceId), Variable.withString(kind.name), Variable.withInt(limit)],
    ).get();
    return rows.map(_watch).toList();
  }

  @override
  Future<List<WatchEntry>> episodesOf(String sourceId, String seriesId) async {
    final rows = await customSelect(
      "SELECT * FROM watch WHERE source_id = ? AND series_id = ? AND kind = 'episode' ORDER BY updated_at DESC",
      variables: [Variable.withString(sourceId), Variable.withString(seriesId)],
    ).get();
    return rows.map(_watch).toList();
  }

  @override
  Future<void> trimHistory(String sourceId, WatchKind kind, int keep) => customStatement(
        'DELETE FROM watch WHERE source_id = ?1 AND kind = ?2 AND item_id NOT IN ('
        'SELECT item_id FROM watch WHERE source_id = ?1 AND kind = ?2 ORDER BY updated_at DESC, item_id LIMIT ?3)',
        [sourceId, kind.name, keep],
      );

  @override
  Future<void> clearHistory(String sourceId) =>
      customStatement('DELETE FROM watch WHERE source_id = ?', [sourceId]);

  @override
  Future<void> removeSource(String sourceId) => transaction(() async {
        await customStatement('DELETE FROM favorites WHERE source_id = ?', [sourceId]);
        await customStatement('DELETE FROM watch WHERE source_id = ?', [sourceId]);
        await _deleteCatalog(sourceId);
      });

  // ---------- SettingsStore ----------

  @override
  Future<Map<String, String>> readSettings() async {
    final rows = await customSelect('SELECT key, value FROM settings').get();
    return {for (final r in rows) r.read<String>('key'): r.read<String>('value')};
  }

  @override
  Future<void> writeSettings(Map<String, String> values) => transaction(() async {
        for (final e in values.entries) {
          await customStatement('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)', [e.key, e.value]);
        }
      });

  // ---------- CatalogCacheStore (cópia local das listas) ----------

  Future<void> _deleteCatalog(String sourceId) async {
    for (final t in ['catalog_meta', 'live_categories', 'live_streams']) {
      await customStatement('DELETE FROM $t WHERE source_id = ?', [sourceId]);
    }
  }

  @override
  Future<void> removeCatalog(String sourceId) => transaction(() => _deleteCatalog(sourceId));

  /// Situação da conta SEM usuário/senha (só o que a tela mostra e o que decide o formato).
  static String _accountToJson(XtreamAccount a) => jsonEncode({
        'auth': a.authenticated,
        'status': a.status,
        'exp': a.expiresAt?.toUtc().millisecondsSinceEpoch,
        'trial': a.isTrial,
        'active': a.activeConnections,
        'max': a.maxConnections,
        'formats': a.allowedFormats,
        'tz': a.serverTimezone,
      });

  static XtreamAccount _accountFromJson(String? raw) {
    final j = raw == null ? const <String, Object?>{} : (jsonDecode(raw) as Map<String, Object?>);
    final exp = j['exp'] as int?;
    return XtreamAccount(
      authenticated: j['auth'] as bool? ?? true,
      status: j['status'] as String?,
      expiresAt: exp == null ? null : DateTime.fromMillisecondsSinceEpoch(exp, isUtc: true),
      isTrial: j['trial'] as bool? ?? false,
      activeConnections: j['active'] as int?,
      maxConnections: j['max'] as int?,
      allowedFormats: [for (final f in (j['formats'] as List<Object?>? ?? const [])) '$f'],
      serverTimezone: j['tz'] as String?,
    );
  }

  @override
  Future<void> saveLive(String sourceId, LiveCatalogSnapshot snap) => transaction(() async {
        await _deleteCatalog(sourceId);
        await customStatement(
          "INSERT INTO catalog_meta (source_id, kind, fetched_at, account_json) VALUES (?, 'live', ?, ?)",
          [sourceId, _ms(snap.fetchedAt), _accountToJson(snap.account)],
        );
        // Um lote só: com milhares de canais, um comando por vez seria lento demais.
        await batch((b) {
          for (var i = 0; i < snap.categories.length; i++) {
            final c = snap.categories[i];
            b.customStatement(
              'INSERT OR REPLACE INTO live_categories (source_id, position, category_id, name, parent_id) '
              'VALUES (?, ?, ?, ?, ?)',
              [sourceId, i, c.id, c.name, c.parentId],
            );
          }
          for (var i = 0; i < snap.streams.length; i++) {
            final s = snap.streams[i];
            b.customStatement(
              'INSERT OR REPLACE INTO live_streams (source_id, position, stream_id, name, num, icon, epg_id, '
              'category_id, category_ids, has_archive, archive_days, added_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
              [
                sourceId, i, s.streamId, s.name, s.number, s.icon, s.epgChannelId, s.categoryId, //
                s.categoryIds.isEmpty ? null : jsonEncode(s.categoryIds), s.hasArchive ? 1 : 0, s.archiveDays,
                s.addedAt == null ? null : _ms(s.addedAt!),
              ],
            );
          }
        });
      });

  @override
  Future<LiveCatalogSnapshot?> loadLive(String sourceId) async {
    final meta = await customSelect(
      "SELECT fetched_at, account_json FROM catalog_meta WHERE source_id = ? AND kind = 'live'",
      variables: [Variable.withString(sourceId)],
    ).getSingleOrNull();
    if (meta == null) return null;
    final cats = await customSelect(
      'SELECT category_id, name, parent_id FROM live_categories WHERE source_id = ? ORDER BY position',
      variables: [Variable.withString(sourceId)],
    ).get();
    final rows = await customSelect(
      'SELECT stream_id, name, num, icon, epg_id, category_id, category_ids, has_archive, archive_days, added_at '
      'FROM live_streams WHERE source_id = ? ORDER BY position',
      variables: [Variable.withString(sourceId)],
    ).get();
    return LiveCatalogSnapshot(
      account: _accountFromJson(meta.readNullable<String>('account_json')),
      fetchedAt: _date(meta.read<int>('fetched_at')),
      categories: [
        for (final r in cats)
          XtreamCategory(
              id: r.read<String>('category_id'), name: r.read<String>('name'), parentId: r.readNullable<String>('parent_id')),
      ],
      streams: [
        for (final r in rows)
          XtreamLiveStream(
            streamId: r.read<String>('stream_id'),
            name: r.read<String>('name'),
            number: r.readNullable<int>('num'),
            icon: r.readNullable<String>('icon'),
            epgChannelId: r.readNullable<String>('epg_id'),
            categoryId: r.readNullable<String>('category_id'),
            categoryIds: switch (r.readNullable<String>('category_ids')) {
              null => const [],
              final j => [for (final x in jsonDecode(j) as List<Object?>) '$x'],
            },
            hasArchive: r.read<int>('has_archive') != 0,
            archiveDays: r.readNullable<int>('archive_days'),
            addedAt: switch (r.readNullable<int>('added_at')) { null => null, final ms => _date(ms) },
          ),
      ],
    );
  }
}
