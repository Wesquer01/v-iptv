import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

void main() {
  test('readInt aceita número, texto, decimal, booleano; o resto vira nulo', () {
    expect(readInt(5), 5);
    expect(readInt('12'), 12);
    expect(readInt(' 7 '), 7);
    expect(readInt('3.9'), 3);
    expect(readInt(2.7), 2);
    expect(readInt(true), 1);
    expect(readInt(''), isNull);
    expect(readInt('abc'), isNull);
    expect(readInt(null), isNull);
    expect(readInt(<int>[]), isNull);
  });

  test('readId trata ids como texto (evita limite de 2^53 do JavaScript)', () {
    expect(readId(12), '12');
    expect(readId('0012'), '0012');
    expect(readId(12.0), '12');
    expect(readId('12345678901234567890'), '12345678901234567890');
    expect(readId(''), isNull);
  });

  test('readBool reconhece as formas usadas pelos painéis', () {
    for (final v in [true, 1, '1', 'true', 'yes', 'TRUE']) {
      expect(readBool(v), isTrue, reason: '$v');
    }
    for (final v in [false, 0, '0', 'false', 'no', '']) {
      expect(readBool(v), isFalse, reason: '$v');
    }
    expect(readBool(null, fallback: true), isTrue);
  });

  test('readDouble aceita vírgula decimal', () {
    expect(readDouble('8,1'), 8.1);
    expect(readDouble(7), 7.0);
    expect(readDouble(''), isNull);
  });

  test('readUnixSeconds em UTC; zero e negativo viram nulo', () {
    expect(readUnixSeconds('0'), isNull);
    expect(readUnixSeconds(-5), isNull);
    expect(readUnixSeconds(1794528000), DateTime.utc(2026, 11, 13));
  });

  test('readList aceita lista ou mapa; readMap ignora não-mapas', () {
    expect(readList([1, 2]), [1, 2]);
    expect(readList({'a': 1, 'b': 2}), [1, 2]);
    expect(readList('x'), isEmpty);
    expect(readMap([1]), isEmpty);
    expect(readMap({1: 'a'}), {'1': 'a'});
  });
}
