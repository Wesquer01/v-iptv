// Adaptador de rede: implementa a HttpPort do núcleo usando o pacote `http`.
// SEGURANÇA: nenhuma mensagem de erro daqui carrega a URL (URLs IPTV contêm usuário e senha),
// e por isso os detalhes das exceções originais são descartados de propósito.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:iptv_core/iptv_core.dart';

class HttpPackageAdapter implements HttpPort {
  HttpPackageAdapter({http.Client? client, this.userAgent = 'IPTVPlayer/0.1'})
      : _client = client ?? http.Client();

  final http.Client _client;
  final String userAgent;

  @override
  Future<HttpResponseData> get(Uri uri, {Duration timeout = const Duration(seconds: 30)}) async {
    try {
      final r = await _client.get(uri, headers: {'User-Agent': userAgent}).timeout(timeout);
      return HttpResponseData(
        statusCode: r.statusCode,
        body: utf8.decode(r.bodyBytes, allowMalformed: true),
        headers: r.headers,
      );
    } on TimeoutException {
      throw const HttpTransportException(HttpTransportFailure.timeout);
    } on HandshakeException {
      throw const HttpTransportException(HttpTransportFailure.tlsFailure);
    } on TlsException {
      throw const HttpTransportException(HttpTransportFailure.tlsFailure);
    } on SocketException catch (e) {
      throw HttpTransportException(classifySocketError(e.message, e.osError?.errorCode));
    } on http.ClientException catch (e) {
      // No Windows o pacote `http` embrulha erros de socket numa ClientException.
      throw HttpTransportException(classifySocketError(e.message, null));
    }
  }

  void close() => _client.close();
}

/// Classifica a falha pelo texto/código do sistema, sem guardar o texto (pode conter o endereço).
HttpTransportFailure classifySocketError(String message, int? osCode) {
  final m = message.toLowerCase();
  // 11001 = WSAHOST_NOT_FOUND no Windows
  if (osCode == 11001 || m.contains('host lookup') || m.contains('no such host') || m.contains('nodename')) {
    return HttpTransportFailure.dnsFailure;
  }
  if (m.contains('handshake') || m.contains('certificate')) return HttpTransportFailure.tlsFailure;
  if (m.contains('timed out')) return HttpTransportFailure.timeout;
  if (m.contains('network is unreachable') || m.contains('connection refused') ||
      m.contains('connection reset') || m.contains('connection failed') || osCode == 10051 || osCode == 10061) {
    return HttpTransportFailure.noConnection;
  }
  return HttpTransportFailure.other;
}
