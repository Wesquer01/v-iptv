// Registro local de eventos de reprodução (para testes de estabilidade e diagnóstico).
// Grava SÓ: horário, tipo (ao vivo/filme), estado, tentativa e o id do canal/filme.
// NUNCA grava URLs, usuário ou senha. Fica em %LOCALAPPDATA%\PlayerIPTV\logs\playback.log
// e é limitado a ~1 MB (ao passar disso, recomeça).
import 'dart:io';

import 'package:iptv_core/iptv_core.dart';

class PlaybackEventLog {
  PlaybackEventLog._(this._file);

  final File _file;
  static const _maxBytes = 1 << 20;

  /// Nulo em testes automáticos ou se não houver pasta de dados do usuário.
  static PlaybackEventLog? openDefault() {
    if (Platform.environment['FLUTTER_TEST'] == 'true') return null;
    final base = Platform.environment['LOCALAPPDATA'];
    if (base == null || base.isEmpty) return null;
    try {
      final dir = Directory('$base${Platform.pathSeparator}PlayerIPTV${Platform.pathSeparator}logs')
        ..createSync(recursive: true);
      return PlaybackEventLog._(File('${dir.path}${Platform.pathSeparator}playback.log'));
    } on FileSystemException {
      return null;
    }
  }

  String get path => _file.path;

  void record(PlaybackState s) {
    final item = s.item;
    final line = '${DateTime.now().toIso8601String()};'
        '${item == null ? '-' : (item.isLive ? 'live' : 'vod')};'
        '${s.phase.name};${s.attempt};${item?.id ?? '-'}\n';
    try {
      if (_file.existsSync() && _file.lengthSync() > _maxBytes) {
        _file.writeAsStringSync('');
      }
      _file.writeAsStringSync(line, mode: FileMode.append, flush: false);
    } on FileSystemException {
      // Registro é opcional: nunca derruba o player.
    }
  }
}
