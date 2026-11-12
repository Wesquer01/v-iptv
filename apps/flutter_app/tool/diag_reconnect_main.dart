// DIAGNÓSTICO (não faz parte do app): a memória cresce a cada reconexão?
// Reproduz o que o PlaybackController faz numa reconexão: open() de novo no MESMO motor.
// Usa um vídeo PÚBLICO de teste (sem credenciais). Mede a memória privada do processo
// (a mesma do monitor_app.ps1) e grava em diag_reconnect.csv.
//   flutter build windows --release -t tool/diag_reconnect_main.dart
//   build\windows\x64\runner\Release\iptv_app.exe --ciclos=40 --intervalo=20
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:iptv_app/src/platform/mpv_engine.dart';
import 'package:media_kit/media_kit.dart';

// Variante 720p de um HLS público (decisão 0001: o motor recebe a variante, não a master).
const publicHls = 'https://test-streams.mux.dev/x36xhzz/url_0/193039199_mp4_h264_aac_hd_7.m3u8';

int _arg(List<String> args, String name, int def) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return int.tryParse(a.substring(name.length + 3)) ?? def;
  }
  return def;
}

Future<double> _privadaMb() async {
  final r = await Process.run('powershell', ['-NoProfile', '-Command', '(Get-Process -Id $pid).PrivateMemorySize64']);
  return (int.tryParse((r.stdout as String).trim()) ?? 0) / (1024 * 1024);
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final ciclos = _arg(args, 'ciclos', 40);
  final intervalo = _arg(args, 'intervalo', 20);
  final aquecimento = _arg(args, 'aquecimento', 120);
  final cauda = _arg(args, 'cauda', 120);

  final csv = File('${Directory.current.path}${Platform.pathSeparator}diag_reconnect.csv').openWrite();
  csv.writeln('segundos,fase,ciclo,privada_mb,ws_mb,estado');
  final t0 = DateTime.now();
  var ultimoEstado = 'idle';
  Future<void> medir(String fase, int ciclo) async {
    final p = await _privadaMb();
    final ws = ProcessInfo.currentRss / (1024 * 1024);
    csv.writeln('${DateTime.now().difference(t0).inSeconds},$fase,$ciclo,${p.toStringAsFixed(1)},'
        '${ws.toStringAsFixed(1)},$ultimoEstado');
    await csv.flush();
  }

  final engine = MpvEngine();
  engine.status.listen((s) => ultimoEstado = s.state.name);
  runApp(MaterialApp(home: Scaffold(backgroundColor: Colors.black, body: Center(child: engine.buildVideoView()))));

  await medir('antes', 0);
  await engine.open(Uri.parse(publicHls));
  // Aquecimento: deixa o buffer e os caches encherem (no teste longo levou ~15 min com canal real;
  // aqui o vídeo é menor e o buffer enche bem mais rápido).
  for (var s = 0; s < aquecimento; s += 10) {
    await Future<void>.delayed(const Duration(seconds: 10));
    await medir('aquecimento', 0);
  }
  for (var c = 1; c <= ciclos; c++) {
    await engine.open(Uri.parse(publicHls)); // = reconexão
    await Future<void>.delayed(Duration(seconds: intervalo));
    await medir('reconexao', c);
  }
  // Sem reconexões: a memória volta/estabiliza?
  for (var s = 0; s < cauda; s += 10) {
    await Future<void>.delayed(const Duration(seconds: 10));
    await medir('cauda', ciclos);
  }
  await engine.stop();
  await Future<void>.delayed(const Duration(seconds: 5));
  await medir('parado', ciclos);
  await csv.close();
  await engine.dispose();
  exit(0);
}

