// Regras da biblioteca pessoal: quando um item conta como "terminado", de onde retomar,
// o que aparece em "continuar assistindo", e a gravação periódica da posição.
import 'dart:async';

import 'library_models.dart';
import 'library_store.dart';

class WatchPolicy {
  const WatchPolicy({
    this.minResume = const Duration(seconds: 30),
    this.rewindOnResume = const Duration(seconds: 5),
    this.finishedFraction = 0.95,
    this.finishedRemaining = const Duration(seconds: 90),
  });

  /// Abaixo disso, não vale a pena retomar (começa do início).
  final Duration minResume;

  /// Ao retomar, volta um pouquinho para a pessoa se situar.
  final Duration rewindOnResume;

  /// "Terminado" quando passou desta fração OU faltam menos que [finishedRemaining]
  /// (créditos finais costumam ocupar os últimos minutos).
  final double finishedFraction;
  final Duration finishedRemaining;

  bool isFinished(Duration position, Duration duration) {
    if (duration <= Duration.zero) return false;
    final remaining = duration - position;
    return remaining <= finishedRemaining || position.inMilliseconds >= duration.inMilliseconds * finishedFraction;
  }

  /// Posição para retomar, ou nulo para começar do início.
  Duration? resumeAt(WatchEntry? e) {
    if (e == null || e.finished || e.kind == WatchKind.live || e.position < minResume) return null;
    final p = e.position - rewindOnResume;
    return p > Duration.zero ? p : null;
  }

  /// Entra em "continuar assistindo"?
  bool inProgress(WatchEntry e) => e.kind != WatchKind.live && !e.finished && e.position >= minResume;
}

/// Fachada usada pelas telas.
class Library {
  Library(this.store, {this.policy = const WatchPolicy(), DateTime Function()? now}) : _now = now ?? DateTime.now;

  final LibraryStore store;
  final WatchPolicy policy;
  final DateTime Function() _now;
  final _changes = StreamController<void>.broadcast(sync: false);

  /// Avisa depois de cada gravação (favorito ou posição): as telas recarregam o que mostram.
  Stream<void> get changes => _changes.stream;
  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
  }

  /// Limite do histórico por tipo e por assinatura.
  static const historyLimit = 300;

  Future<Set<String>> favoriteIds(String sourceId, FavoriteKind kind) async =>
      {for (final f in await store.favorites(sourceId, kind)) f.itemId};

  /// Liga/desliga; devolve se ficou favorito.
  Future<bool> toggleFavorite(
    String sourceId,
    FavoriteKind kind,
    String itemId, {
    required String name,
    String? imageUrl,
  }) async {
    final ids = await favoriteIds(sourceId, kind);
    if (ids.contains(itemId)) {
      await store.removeFavorite(sourceId, kind, itemId);
      _changed();
      return false;
    }
    await store.addFavorite(FavoriteEntry(
        sourceId: sourceId, kind: kind, itemId: itemId, name: name, imageUrl: imageUrl, addedAt: _now()));
    _changed();
    return true;
  }

  /// Filmes começados e não terminados + o último episódio de cada série (se não terminado),
  /// do mais recente para o mais antigo.
  Future<List<WatchEntry>> continueWatching(String sourceId, {int limit = 20}) async {
    final movies = await store.recent(sourceId, WatchKind.movie, limit: historyLimit);
    final episodes = await store.recent(sourceId, WatchKind.episode, limit: historyLimit);
    final out = <WatchEntry>[for (final m in movies) if (policy.inProgress(m)) m];
    final seenSeries = <String>{};
    for (final e in episodes) {
      // Só o episódio mais recente de cada série decide: se ele terminou, a série sai da lista.
      if (!seenSeries.add(e.seriesId ?? 'ep-${e.itemId}')) continue;
      if (policy.inProgress(e)) out.add(e);
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out.take(limit).toList();
  }

  Future<List<WatchEntry>> recentChannels(String sourceId, {int limit = 30}) =>
      store.recent(sourceId, WatchKind.live, limit: limit);

  Future<Duration?> resumePosition(String sourceId, WatchKind kind, String itemId) async =>
      policy.resumeAt(await store.watchEntry(sourceId, kind, itemId));

  WatchRecorder recorder({void Function(Object error)? onError}) =>
      WatchRecorder(store, policy: policy, now: _now, onError: onError, onSaved: _changed);

  /// Apaga favoritos e histórico de uma assinatura (ao removê-la).
  Future<void> removeSource(String sourceId) async {
    await store.removeSource(sourceId);
    _changed();
  }

  Future<void> close() async {
    await _changes.close();
    await store.close();
  }
}

/// Grava a posição enquanto algo toca: na abertura, a cada [saveEvery] e ao sair/trocar.
/// Erros de gravação NUNCA interrompem a reprodução (vão para [onError]).
class WatchRecorder {
  WatchRecorder(
    this.store, {
    this.policy = const WatchPolicy(),
    DateTime Function()? now,
    this.saveEvery = const Duration(seconds: 15),
    this.onError,
    this.onSaved,
  }) : _now = now ?? DateTime.now;

  final LibraryStore store;
  final WatchPolicy policy;
  final Duration saveEvery;
  final void Function(Object error)? onError;

  /// Chamado depois de cada gravação bem-sucedida.
  final void Function()? onSaved;
  final DateTime Function() _now;

  WatchEntry? _current;
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _startedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _dirty = false;

  /// Retomando de [_resumeFrom]: até o player chegar lá, as posições ainda são do início
  /// do vídeo e não podem sobrescrever a posição salva.
  Duration? _resumeFrom;
  Future<void> _chain = Future.value();

  WatchEntry? get current => _current;

  /// Começa a acompanhar [entry]. A posição de [entry] deve ser a de onde o vídeo vai começar.
  /// Grava já (entra no histórico mesmo que a pessoa saia logo).
  Future<void> start(WatchEntry entry) {
    // Troca SEM esperar: posições que chegarem a partir de agora já são do item novo.
    // (flush captura o item anterior na hora e entra na fila de gravações.)
    unawaited(flush());
    final now = _now();
    _startedAt = now;
    _resumeFrom = entry.position > Duration.zero ? entry.position : null;
    _current = entry.copyWith(updatedAt: now);
    _dirty = true;
    unawaited(flush());
    // Limpeza do histórico só ao começar um item (não a cada gravação periódica).
    return _chain = _chain.then((_) async {
      try {
        await store.trimHistory(entry.sourceId, entry.kind, Library.historyLimit);
      } catch (e) {
        onError?.call(e);
      }
    });
  }

  void onProgress(Duration position, Duration duration) {
    final c = _current;
    if (c == null || c.kind == WatchKind.live) return;
    final from = _resumeFrom;
    if (from != null) {
      final reached = position >= from - const Duration(seconds: 30);
      if (!reached && _now().difference(_startedAt) < const Duration(seconds: 30)) return;
      _resumeFrom = null;
    }
    if (position == c.position && duration == c.duration) return;
    _current = c.copyWith(
      position: position,
      duration: duration,
      updatedAt: _now(),
      finished: policy.isFinished(position, duration),
    );
    _dirty = true;
    if (_now().difference(_lastSave) >= saveEvery) unawaited(flush());
  }

  /// Grava agora, se houver mudança (ao pausar, sair ou trocar de item).
  Future<void> flush() {
    final c = _current;
    if (c == null || !_dirty) return _chain;
    _dirty = false;
    _lastSave = _now();
    // Uma gravação por vez, na ordem: a mais nova nunca é sobrescrita pela mais velha.
    return _chain = _chain.then((_) async {
      try {
        await store.saveWatch(c);
        onSaved?.call();
      } catch (e) {
        onError?.call(e);
      }
    });
  }

  Future<void> stop() async {
    await flush();
    _current = null;
  }
}
