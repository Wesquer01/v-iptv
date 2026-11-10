/// Leitura TOLERANTE de JSON.
///
/// Painéis IPTV diferentes devolvem o mesmo campo com tipos diferentes:
/// "category_id": 12  ou  "12"  ou  ""  ou  null;  "auth": 1  ou  "1"  ou  true.
/// Estas funções nunca lançam erro: devolvem null (ou o padrão) quando não dá para converter.
library;

int? readInt(Object? v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is double) return v.isFinite ? v.truncate() : null;
  if (v is bool) return v ? 1 : 0;
  if (v is String) {
    final s = v.trim();
    if (s.isEmpty) return null;
    return int.tryParse(s) ?? double.tryParse(s)?.truncate();
  }
  return null;
}

double? readDouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  if (v is String) {
    final s = v.trim().replaceAll(',', '.');
    return s.isEmpty ? null : double.tryParse(s);
  }
  return null;
}

String? readString(Object? v) {
  if (v == null) return null;
  if (v is String) {
    final s = v.trim();
    return s.isEmpty ? null : s;
  }
  if (v is num || v is bool) return v.toString();
  return null;
}

/// Identificador como texto ("12" e 12 viram "12"). IDs são tratados como texto no
/// núcleo para evitar o limite de 2^53 do JavaScript com números grandes.
String? readId(Object? v) {
  if (v is double && v == v.truncateToDouble()) return v.toInt().toString();
  return readString(v);
}

bool readBool(Object? v, {bool fallback = false}) {
  if (v == null) return fallback;
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.trim().toLowerCase();
    if (s == '1' || s == 'true' || s == 'yes') return true;
    if (s == '0' || s == 'false' || s == 'no' || s.isEmpty) return false;
  }
  return fallback;
}

/// Data a partir de segundos Unix (número ou texto). Devolve UTC.
DateTime? readUnixSeconds(Object? v) {
  final s = readInt(v);
  if (s == null || s <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
}

Map<String, Object?> readMap(Object? v) =>
    v is Map ? v.map((k, val) => MapEntry(k.toString(), val as Object?)) : const {};

/// Lista; aceita também um mapa {"1": x, "2": y} (alguns painéis fazem isso) e devolve os valores.
List<Object?> readList(Object? v) {
  if (v is List) return v.cast<Object?>();
  if (v is Map) return v.values.cast<Object?>().toList();
  return const [];
}

List<String> readStringList(Object? v) => [for (final x in readList(v)) ?readString(x)];
