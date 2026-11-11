import 'dart:async';

import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

DateTime at(int h, [int m = 0]) => DateTime.utc(2026, 11, 11, h, m);

XtreamEpgEntry prog(String title, int h1, int m1, int h2, int m2) =>
    XtreamEpgEntry(title: title, start: at(h1, m1), end: at(h2, m2));

void main() {
  group('pickNowNext', () {
    final grade = [
      prog('Jornal', 12, 0, 13, 0),
      prog('Novela', 14, 0, 15, 0), // fora de ordem de propósito
      prog('Filme', 13, 0, 14, 0),
    ];

    test('escolhe o que está no ar e o seguinte, mesmo fora de ordem', () {
      final nn = pickNowNext(grade, at(13, 30));
      expect(nn.now!.title, 'Filme');
      expect(nn.next!.title, 'Novela');
    });

    test('no limite exato: começa às 13:00 = está no ar às 13:00', () {
      expect(pickNowNext(grade, at(13)).now!.title, 'Filme');
    });

    test('buraco na grade: nada agora, mas mostra o próximo', () {
      final nn = pickNowNext([prog('A', 10, 0, 11, 0), prog('B', 12, 0, 13, 0)], at(11, 30));
      expect(nn.now, isNull);
      expect(nn.next!.title, 'B');
    });

    test('depois do último programa: vazio', () {
      expect(pickNowNext(grade, at(16)).isEmpty, isTrue);
    });

    test('progresso do programa atual', () {
      final nn = pickNowNext(grade, at(13, 15));
      expect(nn.progressAt(at(13, 15)), closeTo(0.25, 0.0001));
      expect(nn.progressAt(at(15)), 1.0); // limitado a 100%
    });
  });

  group('NowNextService', () {
    late DateTime now;
    late List<String> calls;
    late List<XtreamEpgEntry> response;
    late bool fail;
    late NowNextService svc;

    setUp(() {
      now = at(13, 30);
      calls = [];
      fail = false;
      response = [prog('Filme', 13, 0, 14, 0), prog('Novela', 14, 0, 15, 0)];
      svc = NowNextService((id) async {
        calls.add(id);
        if (fail) throw const XtreamException(XtreamErrorKind.network, 'x');
        return response;
      }, clock: () => now, ttl: const Duration(minutes: 10), failureBackoff: const Duration(minutes: 2), maxEntries: 3);
    });

    test('primeira consulta busca; a segunda usa o cache', () async {
      expect((await svc.get('1')).now!.title, 'Filme');
      expect((await svc.get('1')).now!.title, 'Filme');
      expect(calls, ['1']);
    });

    test('pedidos simultâneos do mesmo canal viram um só', () async {
      final c = Completer<List<XtreamEpgEntry>>();
      final s = NowNextService((id) {
        calls.add(id);
        return c.future;
      }, clock: () => now);
      final a = s.get('1'), b = s.get('1');
      c.complete(response);
      await Future.wait([a, b]);
      expect(calls, ['1']);
    });

    test('depois do prazo (10 min), busca de novo', () async {
      await svc.get('1');
      now = now.add(const Duration(minutes: 11));
      await svc.get('1');
      expect(calls, ['1', '1']);
    });

    test('dentro do prazo, o "agora" avança sozinho para o programa seguinte (sem rede)', () async {
      final s = NowNextService((id) async {
        calls.add(id);
        return response;
      }, clock: () => now, ttl: const Duration(hours: 2));
      await s.get('9'); // 13:30 -> Filme
      now = at(14, 5); // Filme acabou, Novela começou
      expect((await s.get('9')).now!.title, 'Novela');
      expect(calls, ['9']);
    });

    test('a segunda consulta depois de terminar a primeira não fica presa', () async {
      await svc.get('1').timeout(const Duration(seconds: 2));
      now = now.add(const Duration(minutes: 11));
      await svc.get('1').timeout(const Duration(seconds: 2));
      expect(calls, ['1', '1']);
    });

    test('quando toda a grade em cache acabou, busca de novo mesmo dentro do prazo', () async {
      final s = NowNextService((id) async {
        calls.add(id);
        return response;
      }, clock: () => now, ttl: const Duration(hours: 5));
      await s.get('1');
      now = at(15, 1); // depois do último programa conhecido
      await s.get('1');
      expect(calls, ['1', '1']);
    });

    test('buraco na grade não gera pedido a cada consulta', () async {
      response = [prog('A', 13, 0, 13, 20), prog('B', 14, 0, 15, 0)];
      await svc.get('1'); // 13:30 = buraco
      await svc.get('1');
      await svc.get('1');
      expect(calls, ['1']);
    });

    test('falha: devolve vazio sem lançar erro e só tenta de novo depois de 2 min', () async {
      fail = true;
      expect((await svc.get('1')).isEmpty, isTrue);
      expect((await svc.get('1')).isEmpty, isTrue);
      expect(calls, ['1']);
      fail = false;
      now = now.add(const Duration(minutes: 3));
      expect((await svc.get('1')).now!.title, 'Filme');
      expect(calls, ['1', '1']);
    });

    test('peek: só o cache, sem rede', () async {
      expect(svc.peek('1'), isNull);
      await svc.get('1');
      expect(svc.peek('1')!.now!.title, 'Filme');
      expect(calls, ['1']);
    });

    test('cache limitado: o canal usado há mais tempo sai primeiro', () async {
      for (final id in ['1', '2', '3']) {
        await svc.get(id);
      }
      await svc.get('1'); // 1 vira o mais recente (cache)
      await svc.get('4'); // entra 4, sai 2
      expect(svc.cachedCount, 3);
      expect(svc.peek('2'), isNull);
      expect(svc.peek('1'), isNotNull);
    });
  });
}
