// "Fiação" do app: quem fornece rede, cofre, repositório de fontes.
// Nos testes, estes provedores são trocados por versões falsas (sem internet, cofre em memória).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iptv_core/iptv_core.dart';

import 'platform/http_adapter.dart';
import 'platform/secure_store_adapter.dart';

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
