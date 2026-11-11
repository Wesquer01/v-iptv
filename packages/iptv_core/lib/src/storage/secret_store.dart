/// "Porta" do cofre de segredos. Cada plataforma fornece a sua:
///  - Windows: DPAPI (via flutter_secure_storage) — protegido pela conta do usuário do Windows.
///  - Android: Keystore · iOS: Keychain · webOS: sem cofre nativo (ver riscos R3 no planejamento).
library;

abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Cofre só em memória (testes). Some ao fechar o app.
class InMemorySecretStore implements SecretStore {
  final Map<String, String> _data = {};

  /// Apenas para testes conferirem o que foi gravado.
  Map<String, String> get debugContents => Map.unmodifiable(_data);

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;

  @override
  Future<void> delete(String key) async => _data.remove(key);
}
