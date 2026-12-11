// "Fiação" do app: quem fornece rede, cofre, repositório de fontes.
// Nos testes, estes provedores são trocados por versões falsas (sem internet, cofre em memória).
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iptv_core/iptv_core.dart';

import 'platform/event_log.dart';
import 'platform/fullscreen.dart';
import 'platform/http_adapter.dart';
import 'platform/library_store.dart';
import 'platform/mpv_engine.dart';
import 'platform/secure_store_adapter.dart';

/// Cria um motor de reprodução novo (um por tela de player), com a decodificação escolhida
/// nas configurações (vale a partir do próximo vídeo aberto).
final playerEngineFactoryProvider = Provider<AppPlayerEngine Function()>(
    (ref) => () => MpvEngine(videoDecoding: ref.read(settingsProvider).videoDecoding));

/// Registro local de eventos de reprodução (nulo nos testes automáticos).
final playbackEventLogProvider =
    Provider<PlaybackEventLog?>((ref) => PlaybackEventLog.openDefault(ref.watch(dataRootProvider)));

/// Pasta de dados do app, definida no main() antes de abrir a tela (nula = testes/memória).
final dataRootProvider = Provider<String?>((ref) => null);

/// Tela cheia da janela (nos testes: versão falsa que só registra os pedidos).
final fullscreenProvider = Provider<FullscreenPort>((ref) => const NativeFullscreen());

/// Função de espera usada pelo controle de reprodução (reconexão/vigias).
/// Nos testes é trocada por uma espera controlada.
final playbackDelayProvider = Provider<Delay>((ref) => Future<void>.delayed);

final httpPortProvider = Provider<HttpPort>((ref) {
  final adapter = HttpPackageAdapter();
  ref.onDispose(adapter.close);
  return adapter;
});

final secretStoreProvider = Provider<SecretStore>((ref) => SecureStoreAdapter());

final sourcesRepositoryProvider =
    Provider<SourcesRepository>((ref) => SourcesRepository(ref.watch(secretStoreProvider)));

/// Assinaturas salvas (lidas do cofre).
final sourcesProvider = FutureProvider<List<SavedSource>>((ref) => ref.watch(sourcesRepositoryProvider).list());

/// Cria um cliente Xtream para as credenciais informadas.
final xtreamClientFactoryProvider = Provider<XtreamClient Function(XtreamCredentials)>((ref) {
  final http = ref.watch(httpPortProvider);
  return (c) => XtreamClient(c, http);
});

/// Qual assinatura está aberta (id). Nulo = a primeira da lista.
class SelectedSource extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? id) => state = id;
}

final selectedSourceProvider = NotifierProvider<SelectedSource, String?>(SelectedSource.new);

// ---------- Biblioteca pessoal (favoritos, histórico, continuar assistindo) ----------

/// Banco local (um arquivo): biblioteca pessoal + cópia local das listas.
final localStoresProvider = Provider<LocalStores>((ref) => openDefaultLocalStores(ref.watch(dataRootProvider)));

final libraryProvider = Provider<Library>((ref) {
  final lib = Library(ref.watch(localStoresProvider).library);
  ref.onDispose(lib.close);
  return lib;
});

/// Configurações do app. Começa com o padrão e, em seguida, carrega as salvas
/// (muito antes de alguém conseguir abrir um vídeo).
class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    unawaited(_load());
    return const AppSettings();
  }

  Future<void> _load() async {
    try {
      state = AppSettings.fromMap(await ref.read(localStoresProvider).settings.readSettings());
    } catch (_) {
      // Sem banco: fica no padrão.
    }
  }

  Future<void> update(AppSettings s) async {
    state = s;
    await ref.read(localStoresProvider).settings.writeSettings(s.toMap());
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// Cópia local das listas (abrir o app na hora).
final catalogCacheProvider = Provider<CatalogCacheStore>((ref) => ref.watch(localStoresProvider).catalog);

final liveCatalogLoaderProvider = Provider<LiveCatalogLoader>((ref) => LiveCatalogLoader(ref.watch(catalogCacheProvider)));

/// Muda a cada gravação na biblioteca: quem mostra favoritos/histórico observa isto e se atualiza.
final libraryRevisionProvider = StreamProvider<int>((ref) async* {
  var n = 0;
  yield n;
  await for (final _ in ref.watch(libraryProvider).changes) {
    yield ++n;
  }
});

/// Chave: (id da assinatura, tipo).
final favoritesProvider = FutureProvider.family<List<FavoriteEntry>, (String, FavoriteKind)>((ref, k) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(libraryProvider).store.favorites(k.$1, k.$2);
});

final favoriteIdsProvider = FutureProvider.family<Set<String>, (String, FavoriteKind)>((ref, k) async {
  final list = await ref.watch(favoritesProvider(k).future);
  return {for (final f in list) f.itemId};
});

/// Chave: id da assinatura.
final continueWatchingProvider = FutureProvider.family<List<WatchEntry>, String>((ref, sourceId) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(libraryProvider).continueWatching(sourceId);
});

final recentChannelsProvider = FutureProvider.family<List<WatchEntry>, String>((ref, sourceId) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(libraryProvider).recentChannels(sourceId);
});

/// Chave: (id da assinatura, id da série). Episódios já começados, mais recente primeiro.
final seriesProgressProvider = FutureProvider.family<List<WatchEntry>, (String, String)>((ref, k) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(libraryProvider).store.episodesOf(k.$1, k.$2);
});

/// Chave: (id da assinatura, id do filme).
final movieProgressProvider = FutureProvider.family<WatchEntry?, (String, String)>((ref, k) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(libraryProvider).store.watchEntry(k.$1, WatchKind.movie, k.$2);
});
