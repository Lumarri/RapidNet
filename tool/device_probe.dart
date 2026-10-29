import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Measures a real phone over its hotspot, without storing screen images.
/// dart run tool/device_probe.dart http://PHONE:8787 PIN [seconds]
Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln(
      'Uso: dart run tool/device_probe.dart http://CELULAR:8787 CODIGO [segundos]',
    );
    exitCode = 64;
    return;
  }
  final uri = Uri.parse(args[0]);
  final socket = await WebSocket.connect(
    uri.replace(scheme: 'ws', path: '/stream').toString(),
    headers: {'Origin': '${uri.scheme}://${uri.authority}'},
  );
  final duration = int.tryParse(args.elementAtOrNull(2) ?? '') ?? 10;
  final clock = Stopwatch();
  var video = 0;
  var audio = 0;
  var samples = 0;
  var energy = 0.0;
  var bytes = 0;
  final done = Completer<void>();
  Timer? timeout;
  Timer? finish;
  socket.listen(
    (dynamic data) {
      if (data is String) {
        final message = jsonDecode(data) as Map<String, dynamic>;
        if (message['type'] == 'paired') {
          timeout?.cancel();
          stdout.writeln(
            'Emparejado: protocolo ${message['protocol']}, audio ${message['audio']}',
          );
          clock.start();
          finish = Timer(Duration(seconds: duration), () {
            if (!done.isCompleted) done.complete();
          });
        } else if (message['type'] == 'audioState') {
          stdout.writeln('Audio: $message');
        } else if (message['type'] == 'ping') {
          socket.add('{"type":"pong"}');
        }
        return;
      }
      final packet = Uint8List.fromList(data as List<int>);
      if (packet.length < 24) return;
      bytes += packet.length;
      final view = ByteData.sublistView(packet);
      final type = view.getUint8(0);
      if (type == 1) video++;
      if (type == 2) {
        audio++;
        for (var offset = 24; offset + 1 < packet.length; offset += 2) {
          final sample = view.getInt16(offset, Endian.little) / 32768;
          energy += sample * sample;
          samples++;
        }
      }
      socket.add(
        jsonEncode({
          'type': type == 1 ? 'ack' : 'ackAudio',
          'id': view.getUint32(4),
        }),
      );
    },
    onDone: () {
      if (!done.isCompleted) done.complete();
    },
    onError: (Object error) {
      if (!done.isCompleted) done.completeError(error);
    },
  );
  socket.add(jsonEncode({'type': 'pair', 'pin': args[1]}));
  timeout = Timer(const Duration(seconds: 10), () {
    if (!done.isCompleted) {
      done.completeError(StateError('No se pudo emparejar'));
    }
  });
  try {
    await done.future;
    clock.stop();
    final seconds = max(.001, clock.elapsedMicroseconds / 1000000);
    stdout.writeln(
      jsonEncode({
        'seconds': seconds,
        'frames': video,
        'fps': video / seconds,
        'audioPackets': audio,
        'pcmRms': samples == 0 ? 0 : sqrt(energy / samples),
        'localMbps': bytes * 8 / seconds / 1000000,
      }),
    );
  } finally {
    timeout.cancel();
    finish?.cancel();
    await socket.close();
  }
}
