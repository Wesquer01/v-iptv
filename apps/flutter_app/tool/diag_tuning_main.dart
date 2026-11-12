// DIAGNÓSTICO (não faz parte do app): quanto cada ajuste do mpv muda memória, CPU e quadros perdidos.
// Usa um vídeo PÚBLICO de teste (sem credenciais). Uma configuração por execução (processo limpo):
//   flutter build windows --release -t tool/diag_tuning_main.dart
//   iptv_app.exe --nome=A --hwdec=auto --frente=32 --atras=32 --segundos=180 [--largura=1280 --altura=720] [--q=1080]
// Grava uma linha de resumo em diag_tuning.csv (acrescenta) e as amostras em diag_tuning_<nome>.csv.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

const variants = {
  '720': 'https://test-streams.mux.dev/x36xhzz/url_0/193039199_mp4_h264_aac_hd_7.m3u8',
  '1080': 'https://test-streams.mux.dev/x36xhzz/url_8/193039199_mp4_h264_aac_fhd_7.m3u8',
  // Apple (público): 1080p a 30 quadros/s — mais parecido com a maioria dos canais de TV.
  '1080_30': 'https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/gear5/prog_index.m3u8',
};

String _arg(List<String> args, String name, String def) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return def;
}

Future<(double, double)> _privadaECpu() async {
  final r = await Process.run('powershell', [
    '-NoProfile',
    '-Command',
    r'$p = Get-Process -Id ' '$pid' r'; "$($p.PrivateMemorySize64);$($p.TotalProcessorTime.TotalMilliseconds)"',
  ]);
  final parts = (r.stdout as String).trim().split(';');
  double num(String s) => double.tryParse(s.replaceAll(',', '.')) ?? 0;
  return (num(parts[0]) / (1024 * 1024), num(parts.length > 1 ? parts[1] : '0'));
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final nome = _arg(args, 'nome', 'teste');
  final hwdec = _arg(args, 'hwdec', 'auto');
  final frente = int.parse(_arg(args, 'frente', '32'));
  final atras = int.parse(_arg(args, 'atras', '32'));
  final segundos = int.parse(_arg(args, 'segundos', '180'));
  final largura = int.tryParse(_arg(args, 'largura', ''));
  final altura = int.tryParse(_arg(args, 'altura', ''));
  final q = _arg(args, 'q', '1080');
  final cores = Platform.numberOfProcessors;

  final player = Player(configuration: PlayerConfiguration(bufferSize: frente * 1024 * 1024, logLevel: MPVLogLevel.warn));
  final native = player.platform as NativePlayer;
  await native.setProperty('demuxer-max-back-bytes', '${atras * 1024 * 1024}');
  final video = VideoController(player,
      configuration: VideoControllerConfiguration(hwdec: hwdec, width: largura, height: altura));
  runApp(MaterialApp(
    home: Scaffold(backgroundColor: Colors.black, body: Center(child: Video(controller: video, controls: NoVideoControls))),
  ));

  final dir = Directory.current.path;
  final amostras = File('$dir${Platform.pathSeparator}diag_tuning_$nome.csv').openWrite()
    ..writeln('segundos,privada_mb,cpu_pct,quadros_perdidos,cache_s');
  await player.open(Media(variants[q]!), play: true);

  final t0 = DateTime.now();
  var (_, cpuAnt) = await _privadaECpu();
  var tAnt = DateTime.now();
  final privs = <double>[], cpus = <double>[];
  String hw = '?', fps = '?';
  var drops = 0;
  while (DateTime.now().difference(t0).inSeconds < segundos) {
    await Future<void>.delayed(const Duration(seconds: 10));
    final (priv, cpuMs) = await _privadaECpu();
    final agora = DateTime.now();
    final cpu = (cpuMs - cpuAnt) / (agora.difference(tAnt).inMilliseconds * cores) * 100;
    cpuAnt = cpuMs;
    tAnt = agora;
    hw = await native.getProperty('hwdec-current');
    fps = await native.getProperty('container-fps'); // quadros/s do vídeo
    final vo = int.tryParse(await native.getProperty('frame-drop-count')) ?? 0;
    final dec = int.tryParse(await native.getProperty('decoder-frame-drop-count')) ?? 0;
    drops = vo + dec;
    final cache = await native.getProperty('demuxer-cache-duration');
    final s = agora.difference(t0).inSeconds;
    amostras.writeln('$s,${priv.toStringAsFixed(0)},${cpu.toStringAsFixed(1)},$drops,$cache');
    // Ignora o primeiro minuto (abertura e buffer enchendo) nas médias.
    if (s >= 60) {
      privs.add(priv);
      cpus.add(cpu);
    }
  }
  await amostras.close();
  double avg(List<double> l) => l.isEmpty ? 0 : l.reduce((a, b) => a + b) / l.length;
  double maxOf(List<double> l) => l.isEmpty ? 0 : l.reduce((a, b) => a > b ? a : b);
  final resumo = File('$dir${Platform.pathSeparator}diag_tuning.csv');
  if (!resumo.existsSync()) {
    resumo.writeAsStringSync('nome,qualidade,hwdec_pedido,hwdec_em_uso,frente_mb,atras_mb,textura,'
        'privada_media_mb,privada_max_mb,cpu_media_pct,quadros_perdidos,fps_video,segundos\n');
  }
  resumo.writeAsStringSync(
      '$nome,$q,$hwdec,$hw,$frente,$atras,${largura == null ? 'video' : '${largura}x$altura'},'
      '${avg(privs).toStringAsFixed(0)},${maxOf(privs).toStringAsFixed(0)},${avg(cpus).toStringAsFixed(1)},$drops,$fps,$segundos\n',
      mode: FileMode.append);
  await player.dispose();
  exit(0);
}
