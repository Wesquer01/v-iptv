// O encerramento do controle precisa terminar em todos os cenários
// (a tela do player cancela o próprio ouvinte antes de encerrar o controle).
import 'dart:async';

import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

import 'playback_controller_test.dart' show FakeEngine, live;
import 'support/fake_http.dart';

PlaybackController make(FakeEngine e) =>
    PlaybackController(engine: e, http: FakeHttp((_) => FakeHttp.ok('')), delay: (_) => Completer<void>().future);

void main() {
  test('com o ouvinte já cancelado (caso da tela do player)', () async {
    final ctl = make(FakeEngine());
    final sub = ctl.states.listen((_) {});
    await ctl.play(live('1'));
    await sub.cancel();
    await ctl.dispose().timeout(const Duration(seconds: 5));
  });

  test('sem nunca ter tido ouvinte', () async {
    final ctl = make(FakeEngine());
    await ctl.play(live('1'));
    await ctl.dispose().timeout(const Duration(seconds: 5));
  });

  test('com ouvinte ativo', () async {
    final ctl = make(FakeEngine());
    ctl.states.listen((_) {});
    await ctl.play(live('1'));
    await ctl.dispose().timeout(const Duration(seconds: 5));
  });

  test('sinais do motor depois do encerramento são ignorados (sem erro)', () async {
    final engine = FakeEngine();
    final ctl = make(engine);
    await ctl.play(live('1'));
    await ctl.dispose();
    await engine.emit(EngineState.error);
    expect(ctl.state.phase, isNot(PlaybackPhase.reconnecting));
  });
}
