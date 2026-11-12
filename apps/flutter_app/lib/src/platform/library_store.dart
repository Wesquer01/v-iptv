// Onde fica o banco local (decisão 0003): biblioteca pessoal + cópia local das listas, num arquivo só.
// Windows: %LOCALAPPDATA%\PlayerIPTV\data\biblioteca.sqlite (mesma pasta-base do registro de eventos).
// Testes automáticos: memória. Android/iOS: a definir na Fase 5 (pasta do app via path_provider).
import 'dart:io';

import 'package:iptv_core/iptv_core.dart';
import 'package:iptv_data/iptv_data.dart';

class LocalStores {
  LocalStores(this.library, this.catalog, this.settings);
  final LibraryStore library;
  final CatalogCacheStore catalog;
  final SettingsStore settings;
}

LocalStores openDefaultLocalStores() {
  LocalStores memory() => LocalStores(InMemoryLibraryStore(), InMemoryCatalogCache(), InMemorySettingsStore());
  if (Platform.environment['FLUTTER_TEST'] == 'true') return memory();
  final base = Platform.environment['LOCALAPPDATA'];
  if (base == null || base.isEmpty) return memory();
  final sep = Platform.pathSeparator;
  try {
    final db = LibraryDatabase.open('$base${sep}PlayerIPTV${sep}data${sep}biblioteca.sqlite');
    return LocalStores(db, db, db);
  } on FileSystemException {
    // Sem pasta gravável: o app funciona, só não lembra entre sessões.
    return memory();
  }
}
