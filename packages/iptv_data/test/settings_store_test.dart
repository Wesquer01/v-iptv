import 'dart:io';

import 'package:iptv_core/iptv_core.dart';
import 'package:iptv_data/iptv_data.dart';
import 'package:test/test.dart';

void main() {
  test('configurações sobrevivem a fechar e abrir o app', () async {
    final dir = Directory.systemTemp.createTempSync('iptv_set_');
    final path = '${dir.path}${Platform.pathSeparator}biblioteca.sqlite';
    var db = LibraryDatabase.open(path);
    expect(AppSettings.fromMap(await db.readSettings()).videoDecoding, VideoDecoding.hardware);
    await db.writeSettings(const AppSettings(videoDecoding: VideoDecoding.software).toMap());
    await db.close();
    db = LibraryDatabase.open(path);
    expect(AppSettings.fromMap(await db.readSettings()).videoDecoding, VideoDecoding.software);
    await db.writeSettings(const AppSettings(videoDecoding: VideoDecoding.hardware).toMap());
    expect(AppSettings.fromMap(await db.readSettings()).videoDecoding, VideoDecoding.hardware);
    await db.close();
    dir.deleteSync(recursive: true);
  });
}
