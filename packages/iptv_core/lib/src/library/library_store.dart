// Porta de armazenamento da biblioteca pessoal (favoritos e histórico).
// Implementações: SQLite (pacote iptv_data, Windows/Android/iOS) e memória (testes).
import 'library_models.dart';

abstract interface class LibraryStore {
  /// Favoritos de um tipo, do mais recente para o mais antigo.
  Future<List<FavoriteEntry>> favorites(String sourceId, FavoriteKind kind);

  /// Adiciona (ou atualiza nome/capa, mantendo a data original).
  Future<void> addFavorite(FavoriteEntry entry);
  Future<void> removeFavorite(String sourceId, FavoriteKind kind, String itemId);

  /// Grava (ou substitui) o registro de um item assistido.
  Future<void> saveWatch(WatchEntry entry);
  Future<WatchEntry?> watchEntry(String sourceId, WatchKind kind, String itemId);

  /// Histórico de um tipo, do mais recente para o mais antigo.
  Future<List<WatchEntry>> recent(String sourceId, WatchKind kind, {int limit = 50});

  /// Episódios já iniciados de uma série (para mostrar o progresso na lista de episódios).
  Future<List<WatchEntry>> episodesOf(String sourceId, String seriesId);

  /// Mantém só os [keep] registros mais recentes de um tipo.
  Future<void> trimHistory(String sourceId, WatchKind kind, int keep);
  Future<void> clearHistory(String sourceId);

  /// Apaga tudo de uma assinatura (quando ela é removida).
  Future<void> removeSource(String sourceId);
  Future<void> close();
}

/// Versão em memória: testes e plataformas ainda sem banco.
class InMemoryLibraryStore implements LibraryStore {
  final _favs = <String, FavoriteEntry>{};
  final _watch = <String, WatchEntry>{};

  static String _k(String source, Object kind, String id) => '$source|${kind.toString()}|$id';

  @override
  Future<List<FavoriteEntry>> favorites(String sourceId, FavoriteKind kind) async =>
      [for (final f in _favs.values) if (f.sourceId == sourceId && f.kind == kind) f]
        ..sort((a, b) => b.addedAt.compareTo(a.addedAt));

  @override
  Future<void> addFavorite(FavoriteEntry e) async {
    final k = _k(e.sourceId, e.kind, e.itemId);
    final old = _favs[k];
    _favs[k] = old == null
        ? e
        : FavoriteEntry(
            sourceId: e.sourceId, kind: e.kind, itemId: e.itemId, name: e.name, imageUrl: e.imageUrl, addedAt: old.addedAt);
  }

  @override
  Future<void> removeFavorite(String sourceId, FavoriteKind kind, String itemId) async =>
      _favs.remove(_k(sourceId, kind, itemId));

  @override
  Future<void> saveWatch(WatchEntry e) async => _watch[_k(e.sourceId, e.kind, e.itemId)] = e;

  @override
  Future<WatchEntry?> watchEntry(String sourceId, WatchKind kind, String itemId) async =>
      _watch[_k(sourceId, kind, itemId)];

  List<WatchEntry> _sorted(bool Function(WatchEntry) test) =>
      [for (final w in _watch.values) if (test(w)) w]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  @override
  Future<List<WatchEntry>> recent(String sourceId, WatchKind kind, {int limit = 50}) async =>
      _sorted((w) => w.sourceId == sourceId && w.kind == kind).take(limit).toList();

  @override
  Future<List<WatchEntry>> episodesOf(String sourceId, String seriesId) async =>
      _sorted((w) => w.sourceId == sourceId && w.kind == WatchKind.episode && w.seriesId == seriesId);

  @override
  Future<void> trimHistory(String sourceId, WatchKind kind, int keep) async {
    final all = _sorted((w) => w.sourceId == sourceId && w.kind == kind);
    for (final w in all.skip(keep)) {
      _watch.remove(_k(w.sourceId, w.kind, w.itemId));
    }
  }

  @override
  Future<void> clearHistory(String sourceId) async => _watch.removeWhere((_, w) => w.sourceId == sourceId);

  @override
  Future<void> removeSource(String sourceId) async {
    _favs.removeWhere((_, f) => f.sourceId == sourceId);
    await clearHistory(sourceId);
  }

  @override
  Future<void> close() async {}
}
