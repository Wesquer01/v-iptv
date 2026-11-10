import 'package:iptv_core/iptv_core.dart';

/// HTTP falso para testes: responde conforme o parâmetro `action` da URL e
/// registra as URLs pedidas.
class FakeHttp implements HttpPort {
  FakeHttp(this.handler);

  final HttpResponseData Function(Uri uri) handler;
  final requests = <Uri>[];

  @override
  Future<HttpResponseData> get(Uri uri, {Duration timeout = const Duration(seconds: 30)}) async {
    requests.add(uri);
    return handler(uri);
  }

  static HttpResponseData ok(String body) => HttpResponseData(statusCode: 200, body: body);

  /// Responde por ação: {'': login, 'get_live_categories': ..., ...}
  static FakeHttp byAction(Map<String, String> bodies) => FakeHttp((u) {
        final action = u.queryParameters['action'] ?? '';
        final body = bodies[action];
        return body == null ? const HttpResponseData(statusCode: 404, body: 'not found') : ok(body);
      });
}

class ThrowingHttp implements HttpPort {
  ThrowingHttp(this.failure);
  final HttpTransportFailure failure;

  @override
  Future<HttpResponseData> get(Uri uri, {Duration timeout = const Duration(seconds: 30)}) =>
      Future.error(HttpTransportException(failure));
}
