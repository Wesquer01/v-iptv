import 'package:flutter_test/flutter_test.dart';
import 'package:iptv_app/src/platform/http_adapter.dart';
import 'package:iptv_core/iptv_core.dart';

void main() {
  test('classifica erros de rede do Windows sem depender do texto completo', () {
    expect(classifySocketError("Failed host lookup: 'x.invalid'", null), HttpTransportFailure.dnsFailure);
    expect(classifySocketError('qualquer', 11001), HttpTransportFailure.dnsFailure);
    expect(classifySocketError('Connection refused', null), HttpTransportFailure.noConnection);
    expect(classifySocketError('', 10061), HttpTransportFailure.noConnection);
    expect(classifySocketError('HandshakeException: certificate', null), HttpTransportFailure.tlsFailure);
    expect(classifySocketError('Connection timed out', null), HttpTransportFailure.timeout);
    expect(classifySocketError('algo novo', null), HttpTransportFailure.other);
  });
}
