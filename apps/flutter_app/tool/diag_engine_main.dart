// DIAGNÓSTICO (não faz parte do app): reproduz a abertura de um filme com o motor real.
// Usa um vídeo PÚBLICO de teste (sem credenciais). Grava a ordem dos eventos em diag_engine.log.
//   flutter build windows --release -t tool/diag_engine_main.dart
//   build\windows\x64\runner\Release\iptv_app.exe
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:iptv_app/src/platform/mpv_engine.dart';
import 'package:media_kit/media_kit.dart';

const publicTs = 'https://test-streams.mux.dev/x36xhzz/url_0/url_462/193039199_mp4_h264_aac_hd_7.ts';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final log = File('${Directory.current.path}${Platform.pathSeparator}diag_engine.log').openWrite();
  final t0 = DateTime.now();
  void w(String s) => log.writeln('${DateTime.now().difference(t0).inMilliseconds} ms  $s');

  late final MpvEngine engine;
  engine = MpvEngine(debugLog: w);
  engine.status.listen((s) => w('>> PlaybackController receberia: ${s.state.name}'));
  runApp(MaterialApp(home: Scaffold(backgroundColor: Colors.black, body: Center(child: engine.buildVideoView()))));

  // Igual a um filme: abre IMEDIATAMENTE depois de criar o motor (sem baixar playlist antes).
  w('--- cenário A: abrir imediatamente');
  await engine.open(Uri.parse(publicTs));
  await Future<void>.delayed(const Duration(seconds: 12));

  // Igual a uma troca/retentativa: abre de novo com o motor já em uso.
  w('--- cenário B: abrir de novo (motor já em uso)');
  await engine.open(Uri.parse(publicTs));
  await Future<void>.delayed(const Duration(seconds: 10));

  // Falha REAL: endereço que recusa conexão (porta 9 local). O motor NÃO pode dizer "tocando";
  // quem detecta a falha é o vigia de abertura do controle (25 s), que depende disso.
  w('--- cenário C: vídeo que não existe (não pode virar "tocando")');
  await engine.open(Uri.parse('http://127.0.0.1:9/nao-existe.ts'));
  await Future<void>.delayed(const Duration(seconds: 8));

  // Servidor que responde 404 (vídeo inexistente num servidor que existe).
  w('--- cenário C2: 404 (não pode virar "tocando")');
  await engine.open(Uri.parse('https://test-streams.mux.dev/nao-existe-404.ts'));
  await Future<void>.delayed(const Duration(seconds: 8));

  // Depois de uma falha, um vídeo bom precisa abrir sem erro.
  w('--- cenário D: vídeo bom depois da falha');
  await engine.open(Uri.parse(publicTs));
  await Future<void>.delayed(const Duration(seconds: 10));

  w('--- fim');
  await log.flush();
  await log.close();
  exit(0);
}
