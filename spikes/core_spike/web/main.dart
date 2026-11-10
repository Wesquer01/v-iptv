// Ponto de entrada JavaScript: expõe o leitor M3U (Dart) como funções JS comuns,
// do jeito que o futuro app webOS (HTML/TypeScript) chamaria o núcleo.
//
//   globalThis.iptvParseM3u(texto)      -> JSON com os itens
//   globalThis.iptvBench(n) : Promise   -> JSON com tempo/contagens (lista sintética)
import 'dart:convert';
import 'dart:js_interop';

import 'package:core_spike/m3u.dart';
import 'package:core_spike/synthetic.dart';

@JS('iptvParseM3u')
external set _parseExport(JSFunction f);

@JS('iptvBench')
external set _benchExport(JSFunction f);

@JS('performance.now')
external double _now();

String parseToJson(String text) {
  final items = parseM3uString(text);
  return jsonEncode([
    for (final e in items)
      {
        'title': e.title,
        'url': e.url,
        'group': e.group,
        'logo': e.logo,
        'tvgId': e.tvgId,
        'kind': e.kind.name,
      }
  ]);
}

Future<String> bench(int n) async {
  final t0 = _now();
  final bytes = utf8.encode(syntheticM3uLines(n).join('\n'));
  final tGen = _now();
  // Simula chegada pela rede: pedaços de 64 KB.
  final chunks = <List<int>>[
    for (var i = 0; i < bytes.length; i += 65536)
      bytes.sublist(i, i + 65536 > bytes.length ? bytes.length : i + 65536)
  ];
  final tChunk = _now();
  var count = 0;
  var checksum = 0;
  final groups = <String>{};
  final kinds = <String, int>{};
  await for (final e in parseM3uBytes(Stream.fromIterable(chunks))) {
    count++;
    checksum = (checksum + checksumEntry(e)) % 1000000007;
    if (e.group != null) groups.add(e.group!);
    kinds[e.kind.name] = (kinds[e.kind.name] ?? 0) + 1;
  }
  final tParse = _now();
  return jsonEncode({
    'n': n,
    'mb': (bytes.length / 1048576).toStringAsFixed(1),
    'gen_ms': (tGen - t0).round(),
    'chunk_ms': (tChunk - tGen).round(),
    'parse_ms': (tParse - tChunk).round(),
    'items': count,
    'groups': groups.length,
    'checksum': checksum,
    'kinds': kinds,
  });
}

void main() {
  _parseExport = ((JSString s) => parseToJson(s.toDart).toJS).toJS;
  _benchExport = ((JSNumber n) => bench(n.toDartInt).then((r) => r.toJS).toJS).toJS;
}
