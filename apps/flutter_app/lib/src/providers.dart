// "Fiação" do app: quem fornece rede, cofre, repositório de fontes.
// Nos testes, estes provedores são trocados por versões falsas (sem internet, cofre em memória).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iptv_core/iptv_core.dart';

import 'platform/fullscreen.dart';
import 'platform/http_adapter.dart';
import 'platform/mpv_engine.dart';
import 'platform/secure_store_adapter.dart';

/// Cria um motor de reprodução novo (um por tela de player).
final playerEngineFactoryProvider = Provider<AppPlayerEngine Function()>((ref) => MpvEngine.new);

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
