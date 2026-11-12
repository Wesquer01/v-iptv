// Cópia local da lista de TV ao vivo, para o app abrir na hora.
//
// Ao abrir: mostra a lista salva (se houver) e, ao mesmo tempo, busca a atual no servidor;
// quando ela chega, substitui a da tela e é salva. Sem internet ou com o servidor fora do ar,
// continua mostrando a salva (com aviso).
//
// PRIVACIDADE: só os dados já normalizados (ids, nomes, logos, números, situação da conta).
// Nada da resposta bruta do login (que traz usuário e senha) e nenhuma URL de reprodução.
import '../xtream/xtream_client.dart';
import '../xtream/xtream_models.dart';

class LiveCatalogSnapshot {
  LiveCatalogSnapshot({
    required this.account,
    required this.categories,
    required this.streams,
    required this.fetchedAt,
  });

  final XtreamAccount account;
  final List<XtreamCategory> categories;

  /// Na ordem em que o servidor mandou.
  final List<XtreamLiveStream> streams;
  final DateTime fetchedAt;
}

abstract interface class CatalogCacheStore {
  Future<LiveCatalogSnapshot?> loadLive(String sourceId);
  Future<void> saveLive(String sourceId, LiveCatalogSnapshot snapshot);
  Future<void> removeCatalog(String sourceId);
}

class InMemoryCatalogCache implements CatalogCacheStore {
  final _live = <String, LiveCatalogSnapshot>{};

  @override
  Future<LiveCatalogSnapshot?> loadLive(String sourceId) async => _live[sourceId];

  @override
  Future<void> saveLive(String sourceId, LiveCatalogSnapshot snapshot) async => _live[sourceId] = snapshot;

  @override
  Future<void> removeCatalog(String sourceId) async => _live.remove(sourceId);
}

/// Um passo da abertura: a lista que deve aparecer agora e de onde ela veio.
class LiveCatalogUpdate {
  const LiveCatalogUpdate({
    required this.snapshot,
    required this.fromCache,
    required this.refreshing,
    this.refreshError,
  });

  final LiveCatalogSnapshot snapshot;

  /// Veio da cópia salva (pode estar desatualizada).
  final bool fromCache;

  /// Ainda buscando a lista atual no servidor.
  final bool refreshing;

  /// A busca no servidor falhou (a tela continua com a cópia salva).
  final Object? refreshError;
}

class LiveCatalogLoader {
  LiveCatalogLoader(this.cache, {DateTime Function()? now, this.onCacheError}) : _now = now ?? DateTime.now;

  final CatalogCacheStore cache;
  final DateTime Function() _now;

  /// Falha ao ler/gravar a cópia local: o app segue só com a rede.
  final void Function(Object error)? onCacheError;

  /// Busca tudo no servidor (login + categorias + canais).
  Future<LiveCatalogSnapshot> fetch(XtreamClient client) async {
    final account = await client.login();
    final categories = await client.liveCategories();
    final streams = await client.liveStreams();
    return LiveCatalogSnapshot(account: account, categories: categories, streams: streams, fetchedAt: _now());
  }

  /// 1º evento: a cópia salva (se houver), imediatamente. 2º: a lista atual do servidor,
  /// ou a salva com o erro da busca. Sem cópia salva e sem servidor: o erro sobe (como antes).
  Stream<LiveCatalogUpdate> load(String sourceId, XtreamClient client) async* {
    LiveCatalogSnapshot? cached;
    try {
      cached = await cache.loadLive(sourceId);
    } catch (e) {
      onCacheError?.call(e);
    }
    if (cached != null) yield LiveCatalogUpdate(snapshot: cached, fromCache: true, refreshing: true);

    final LiveCatalogSnapshot fresh;
    try {
      fresh = await fetch(client);
    } catch (e) {
      if (cached == null) rethrow;
      yield LiveCatalogUpdate(snapshot: cached, fromCache: true, refreshing: false, refreshError: e);
      return;
    }
    yield LiveCatalogUpdate(snapshot: fresh, fromCache: false, refreshing: false);
    try {
      await cache.saveLive(sourceId, fresh);
    } catch (e) {
      onCacheError?.call(e);
    }
  }
}
