// Adaptador do cofre: implementa a SecretStore do núcleo com flutter_secure_storage.
// Windows: arquivo cifrado com DPAPI (CryptProtectData, escopo do usuário do Windows) — conferido
// no código do pacote flutter_secure_storage_windows 4.2.2 em 10/11/2026.
// Android: Keystore · iOS: Keychain (quando essas plataformas forem adicionadas).
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:iptv_core/iptv_core.dart';

class SecureStoreAdapter implements SecretStore {
  SecureStoreAdapter([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _s;

  @override
  Future<String?> read(String key) => _s.read(key: key);

  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _s.delete(key: key);
}
