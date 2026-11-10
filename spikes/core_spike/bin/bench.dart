// Medição de desempenho do leitor M3U (Windows / Dart VM).
//   dart run bin/bench.dart gerar 100000 lista_100k.m3u
//   dart run bin/bench.dart fluxo lista_100k.m3u      -> lê em fluxo, sem guardar os itens
//   dart run bin/bench.dart memoria lista_100k.m3u    -> guarda todos os itens em uma lista
// Cada modo deve rodar em um processo separado para a memória máxima (maxRss) ser justa.
import 'dart:io';

import 'package:core_spike/m3u.dart';
import 'package:core_spike/synthetic.dart';

double mb(int bytes) => bytes / (1024 * 1024);

Future<void> main(List<String> args) async {
  final mode = args[0];
  if (mode == 'gerar') {
    final n = int.parse(args[1]);
    final sink = File(args[2]).openWrite();
    for (final l in syntheticM3uLines(n)) {
      sink.writeln(l);
    }
    await sink.close();
    print('gerado: ${args[2]}  ${mb(File(args[2]).lengthSync()).toStringAsFixed(1)} MB');
    return;
  }

  final file = File(args[1]);
  final rssBefore = ProcessInfo.currentRss;
  final sw = Stopwatch()..start();
  var count = 0;
  var checksum = 0;
  final groups = <String>{};
  final kinds = <ContentKind, int>{};
  final kept = <M3uEntry>[];
  int? firstItemMs;
  M3uParser? parser;

  // Simula a gravação no banco em lotes de 1000 itens.
  var batch = <M3uEntry>[];
  var batches = 0;

  await for (final e in parseM3uBytes(file.openRead(), onDone: (p) => parser = p)) {
    firstItemMs ??= sw.elapsedMilliseconds;
    count++;
    checksum = (checksum + checksumEntry(e)) % 1000000007;
    if (e.group != null) groups.add(e.group!);
    kinds[e.kind] = (kinds[e.kind] ?? 0) + 1;
    if (mode == 'memoria') {
      kept.add(e);
    } else {
      batch.add(e);
      if (batch.length == 1000) {
        batches++;
        batch = <M3uEntry>[];
      }
    }
  }
  sw.stop();
  print('modo=$mode arquivo=${file.path} (${mb(file.lengthSync()).toStringAsFixed(1)} MB)');
  print('  itens=$count grupos=${groups.length} checksum=$checksum '
      'tipos=${kinds.map((k, v) => MapEntry(k.name, v))}');
  print('  primeiro item em ${firstItemMs}ms; total ${sw.elapsedMilliseconds} ms '
      '(${(count / sw.elapsedMilliseconds * 1000).round()} itens/s)');
  print('  memoria: inicio ${mb(rssBefore).toStringAsFixed(0)} MB, '
      'pico ${mb(ProcessInfo.maxRss).toStringAsFixed(0)} MB, '
      'fim ${mb(ProcessInfo.currentRss).toStringAsFixed(0)} MB');
  print('  problemas: sem URL=${parser!.issues.entriesWithoutUrl} '
      'URL solta=${parser!.issues.urlsWithoutExtinf} malformados=${parser!.issues.malformedExtinf}');
  if (mode == 'memoria') print('  (mantidos ${kept.length}; lotes $batches)');
}
