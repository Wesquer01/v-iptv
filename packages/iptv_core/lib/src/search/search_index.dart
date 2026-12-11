/// Índice de busca de Filmes ou Séries de uma assinatura (decisão 0004).
///
/// Por que categoria por categoria: baixar o catálogo inteiro de uma vez custou 35 MB / 118 s no teste real
/// (decisão 0002) — pesado demais, ainda mais para a TV. Aqui o app pede as categorias aos poucos
/// ([concurrency] de cada vez), guarda só o essencial de cada item (nome, id, capa, categoria) e vai mostrando
/// os resultados enquanto monta. A cópia compacta fica salva no aparelho: as próximas buscas são instantâneas e,
/// passado [maxAge], o índice é refeito em segundo plano (mostrando o antigo enquanto isso).
///
/// PRIVACIDADE: só os campos de [SearchEntry]. Nada de usuário, senha ou URL de reprodução.
library;

import 'dart:async';

import '../xtream/xtream_client.dart';
import '../xtream/xtream_errors.dart';
import '../xtream/xtream_models.dart';
import 'catalog_search.dart';

class SearchIndexSnapshot {
  SearchIndexSnapshot({required this.kind, required this.entries, required this.builtAt, this.complete = true});

  final SearchKind kind;
  final List<SearchEntry> entries;
  final DateTime builtAt;

  /// Falso se alguma categoria falhou ao montar (o índice é refeito na próxima abertura).
  final bool complete;
}

abstract interface class SearchIndexStore {
  Future<SearchIndexSnapshot?> loadIndex(String sourceId, SearchKind kind);
  Future<void> saveIndex(String sourceId, SearchIndexSnapshot snapshot);
  Future<void> removeIndexes(String sourceId);
}

class InMemorySearchIndexStore implements SearchIndexStore {
  final _data = <String, SearchIndexSnapshot>{};

  @override
  Future<SearchIndexSnapshot?> loadIndex(String sourceId, SearchKind kind) async => _data['$sourceId|${kind.name}'];

  @override
  Future<void> saveIndex(String sourceId, SearchIndexSnapshot snapshot) async =>
      _data['$sourceId|${snapshot.kind.name}'] = snapshot;

  @override
  Future<void> removeIndexes(String sourceId) async => _data.removeWhere((k, _) => k.startsWith('$sourceId|'));
}

/// Situação do índice a cada passo (a tela mostra os resultados e "procurando em 12 de 80 categorias…").
class SearchIndexProgress {
  const SearchIndexProgress({
    required this.entries,
    required this.doneCategories,
    required this.totalCategories,
    required this.finished,
    this.fromCache = false,
    this.failedCategories = 0,
    this.error,
  });

  /// Tudo o que já dá para buscar agora.
  final List<SearchEntry> entries;
  final int doneCategories;
  final int totalCategories;

  /// Não vem mais nada (o índice está completo, ou parou por erro).
  final bool finished;

  /// Os itens vieram da cópia salva.
  final bool fromCache;
  final int failedCategories;

  /// Mensagem em português quando nada pôde ser atualizado (ex.: sem internet). Os [entries] continuam valendo.
  final String? error;

  /// Montando pela primeira vez (ainda não há índice completo para buscar).
  bool get building => !finished && !fromCache;
}

class SearchIndexer {
  SearchIndexer(
    this.store, {
    DateTime Function()? now,
    this.maxAge = const Duration(hours: 24),
    this.concurrency = 3,
    this.onStoreError,
  }) : _now = now ?? DateTime.now;

  final SearchIndexStore store;
  final Duration maxAge;

  /// Quantas categorias pedir ao mesmo tempo (muitos servidores IPTV não gostam de muitos pedidos simultâneos).
  final int concurrency;

  /// Falha ao ler/gravar a cópia local: a busca continua funcionando, só não fica salva.
  final void Function(Object error)? onStoreError;
  final DateTime Function() _now;

  /// Abre o índice de [kind] (filmes ou séries). Cancelar a escuta interrompe a montagem.
  Stream<SearchIndexProgress> open(String sourceId, XtreamClient client, SearchKind kind) {
    if (kind == SearchKind.live) {
      throw ArgumentError('TV ao vivo já tem a lista completa (LiveCatalogSnapshot); use SearchEntry.fromLive.');
    }
    late final StreamController<SearchIndexProgress> out;
    var cancelled = false;
    out = StreamController<SearchIndexProgress>(
      onListen: () async {
        try {
          await _run(sourceId, client, kind, out, () => cancelled);
        } catch (e, st) {
          if (!out.isClosed) out.addError(e, st);
        } finally {
          if (!out.isClosed) await out.close();
        }
      },
      onCancel: () => cancelled = true,
    );
    return out.stream;
  }

  Future<void> _run(
    String sourceId,
    XtreamClient client,
    SearchKind kind,
    StreamController<SearchIndexProgress> out,
    bool Function() cancelled,
  ) async {
    SearchIndexSnapshot? cached;
    try {
      cached = await store.loadIndex(sourceId, kind);
    } catch (e) {
      onStoreError?.call(e);
    }
    if (cached != null) {
      final fresh = cached.complete && _now().difference(cached.builtAt) < maxAge;
      out.add(SearchIndexProgress(
        entries: cached.entries,
        doneCategories: 0,
        totalCategories: 0,
        finished: fresh,
        fromCache: true,
      ));
      if (fresh) return;
    }

    // ---- montar (ou refazer) ----
    final List<XtreamCategory> cats;
    try {
      cats = kind == SearchKind.movie ? await client.movieCategories() : await client.seriesCategories();
    } on XtreamException catch (e) {
      out.add(SearchIndexProgress(
        entries: cached?.entries ?? const [],
        doneCategories: 0,
        totalCategories: 0,
        finished: true,
        fromCache: cached != null,
        error: e.message,
      ));
      return;
    }
    if (cancelled()) return;

    final byId = <String, SearchEntry>{};
    var done = 0, failed = 0;
    String? lastError;
    // Durante a 1ª montagem, mostra o que já chegou; ao refazer, mantém a cópia antiga até terminar.
    final showPartial = cached == null;

    Future<void> fetch(XtreamCategory c) async {
      try {
        final items = kind == SearchKind.movie
            ? [for (final m in await client.moviesInCategory(c.id)) SearchEntry.fromMovie(m)]
            : [for (final s in await client.seriesInCategory(c.id)) SearchEntry.fromSeries(s)];
        for (final e in items) {
          byId.putIfAbsent(e.id, () => e); // o mesmo filme pode estar em várias categorias
        }
      } on XtreamException catch (e) {
        failed++;
        lastError = e.message;
      }
      done++;
      if (showPartial && !cancelled() && !out.isClosed) {
        out.add(SearchIndexProgress(
          entries: List.unmodifiable(byId.values),
          doneCategories: done,
          totalCategories: cats.length,
          finished: false,
          failedCategories: failed,
        ));
      }
    }

    var next = 0;
    Future<void> worker() async {
      while (next < cats.length && !cancelled()) {
        await fetch(cats[next++]);
      }
    }

    await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
    if (cancelled()) return;

    if (cats.isNotEmpty && failed == cats.length) {
      // Nada veio (ex.: caiu a internet no meio): não estraga a cópia antiga.
      out.add(SearchIndexProgress(
        entries: cached?.entries ?? const [],
        doneCategories: done,
        totalCategories: cats.length,
        finished: true,
        fromCache: cached != null,
        failedCategories: failed,
        error: lastError,
      ));
      return;
    }

    final snapshot = SearchIndexSnapshot(
      kind: kind,
      entries: List.unmodifiable(byId.values),
      builtAt: _now(),
      complete: failed == 0,
    );
    try {
      await store.saveIndex(sourceId, snapshot);
    } catch (e) {
      onStoreError?.call(e);
    }
    out.add(SearchIndexProgress(
      entries: snapshot.entries,
      doneCategories: done,
      totalCategories: cats.length,
      finished: true,
      failedCategories: failed,
    ));
  }
}
