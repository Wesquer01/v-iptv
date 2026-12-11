// Pasta onde o app guarda os próprios dados (banco local, registro de eventos).
//  - Windows: %LOCALAPPDATA%\PlayerIPTV (nome mantido de propósito: mudar faria o app "esquecer" favoritos,
//    histórico e configurações de quem já usa).
//  - Android (e demais): a pasta privada do app, que o sistema apaga ao desinstalar.
//  - Testes automáticos: nenhuma (tudo em memória).
import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<String?> resolveDataRoot() async {
  if (Platform.environment['FLUTTER_TEST'] == 'true') return null;
  if (Platform.isWindows) {
    final base = Platform.environment['LOCALAPPDATA'];
    if (base == null || base.isEmpty) return null;
    return '$base${Platform.pathSeparator}PlayerIPTV';
  }
  try {
    return (await getApplicationSupportDirectory()).path;
  } catch (_) {
    return null; // sem pasta: o app funciona, só não lembra entre sessões
  }
}
