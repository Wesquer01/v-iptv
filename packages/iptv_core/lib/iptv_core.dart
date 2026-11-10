/// Núcleo do player IPTV.
///
/// REGRAS deste pacote (verificadas por `tools/check_core.ps1`):
///  - Dart puro: sem `dart:io`, sem Flutter, sem plugins nativos.
///  - Nada de aritmética inteira acima de 2^53 (em JavaScript todo número é double).
///  - Os testes rodam no Windows (VM) e em JavaScript (Node.js).
library;

export 'src/hls/hls_master.dart';
export 'src/m3u/m3u_parser.dart';
