/// Núcleo do player IPTV.
///
/// REGRAS deste pacote (verificadas por `tools/check_core.ps1`):
///  - Dart puro: sem `dart:io`, sem Flutter, sem plugins nativos.
///  - Nada de aritmética inteira acima de 2^53 (em JavaScript todo número é double).
///  - Os testes rodam no Windows (VM) e em JavaScript (Node.js).
library;

export 'src/catalog/live_catalog.dart';
export 'src/epg/now_next.dart';
export 'src/hls/hls_master.dart';
export 'src/library/library.dart';
export 'src/library/library_models.dart';
export 'src/library/library_store.dart';
export 'src/m3u/m3u_parser.dart';
export 'src/net/http_port.dart';
export 'src/player/playback_controller.dart';
export 'src/player/player_engine.dart';
export 'src/search/catalog_search.dart';
export 'src/search/search_index.dart';
export 'src/settings/app_settings.dart';
export 'src/sources/sources_repository.dart';
export 'src/storage/secret_store.dart';
export 'src/util/async_cache.dart';
export 'src/util/json_read.dart';
export 'src/xtream/vod_catalog.dart';
export 'src/xtream/xtream_client.dart';
export 'src/xtream/xtream_errors.dart';
export 'src/xtream/xtream_models.dart';
