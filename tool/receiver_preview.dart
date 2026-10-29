import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:rapidnet/network/cast_server.dart';
import 'package:rapidnet/network/receiver_info.dart';

/// Run `dart run tool/receiver_preview.dart [image.jpg]` to exercise the real
/// local receiver on a PC. This does not pretend to capture an Android device.
Future<void> main(List<String> args) async {
  final server = CastServer(loadAsset: (path) => File(path).readAsString());
  await server.start();
  stdout.writeln('Receptor: http://127.0.0.1:${server.port}');
  stdout.writeln('Código: ${server.pin}');
  Timer? timer;
  Timer? audioTimer;
  final clock = Stopwatch()..start();
  if (args.isNotEmpty) {
    final jpeg = Uint8List.fromList(await File(args.first).readAsBytes());
    timer = Timer.periodic(
      Duration(microseconds: 1000000 ~/ (args.contains('--30fps') ? 30 : 4)),
      (_) =>
          server.broadcastFrame(jpeg, timestampUs: clock.elapsedMicroseconds),
    );
    stdout.writeln(
      'Imagen de prueba: ${args.first} (no es captura del celular)',
    );
  }
  if (args.contains('--audio')) {
    server.setAudioState(
      enabled: true,
      message: 'Tono de prueba generado · 440 Hz',
    );
    var sampleIndex = 0;
    audioTimer = Timer.periodic(const Duration(milliseconds: 20), (_) {
      final pcm = Uint8List(960 * 4);
      final bytes = ByteData.sublistView(pcm);
      for (var i = 0; i < 960; i++) {
        final value = (sin(2 * pi * 440 * sampleIndex++ / 48000) * 5000)
            .round();
        bytes.setInt16(i * 4, value, Endian.little);
        bytes.setInt16(i * 4 + 2, value, Endian.little);
      }
      server.broadcastAudio(
        pcm,
        timestampUs: max(0, clock.elapsedMicroseconds - 20000),
      );
    });
  }
  // Used by the browser smoke test to exercise a graceful sender stop.
  stdin.transform(utf8.decoder).transform(const LineSplitter()).listen((
    line,
  ) async {
    if (line.trim() == 'stop') {
      timer?.cancel();
      audioTimer?.cancel();
      await server.stop();
      stdout.writeln('Sesión detenida');
    } else if (line.startsWith('{')) {
      // Trusted local stdin exercises the same API the Flutter remote uses.
      // This deliberately adds no network control endpoint.
      final request = jsonDecode(line) as Map<String, dynamic>;
      final tvs = server.receivers.where((r) => r.isTelevision).toList();
      final action = RemoteAction.values.firstWhere(
        (a) => a.name == request['action'],
      );
      final result = tvs.isEmpty
          ? const RemoteControlResult(false, 'No hay TV')
          : await server.controlReceiver(
              tvs.first.id,
              action,
              value: request['value'],
            );
      stdout.writeln(
        'Control ${request['request']}: ${jsonEncode({'ok': result.ok, 'message': result.message})}',
      );
    }
  });
  ProcessSignal.sigint.watch().listen((_) async {
    timer?.cancel();
    audioTimer?.cancel();
    await server.stop();
    exit(0);
  });
}
