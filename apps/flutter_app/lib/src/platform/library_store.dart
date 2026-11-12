// Onde fica o banco da biblioteca pessoal (decisão 0003).
// Windows: %LOCALAPPDATA%\PlayerIPTV\data\biblioteca.sqlite (mesma pasta-base do registro de eventos).
// Testes automáticos: memória. Android/iOS: a definir na Fase 5 (pasta do app via path_provider).
import 'dart:io';

import 'package:iptv_core/iptv_core.dart';
import 'package:iptv_data/iptv_data.dart';

LibraryStore openDefaultLibraryStore() {
  if (Platform.environment['FLUTTER_TEST'] == 'true') return InMemoryLibraryStore();
  final base = Platform.environment['LOCALAPPDATA'];
  if (base == null || base.isEmpty) return InMemoryLibraryStore();
  final sep = Platform.pathSeparator;
  try {
    return LibraryDatabase.open('$base${sep}PlayerIPTV${sep}data${sep}biblioteca.sqlite');
  } on FileSystemException {
    // Sem pasta gravável: o app funciona, só não lembra entre sessões.
    return InMemoryLibraryStore();
  }
}
