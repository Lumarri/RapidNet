import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rapidnet/capture/screen_capture.dart';
import 'package:rapidnet/cast_controller.dart';
import 'package:rapidnet/network/cast_server.dart';
import 'package:rapidnet/network/local_address.dart';

class FakeCapture implements ScreenCapture {
  final stream = StreamController<dynamic>.broadcast(sync: true);
  bool allowed = true;
  String? startupError;
  int stops = 0;
  int? lastFps;
  bool? lastAudio;

  @override
  Stream<dynamic> get events => stream.stream;
  @override
  Future<bool> start(
    CaptureQuality quality, {
    int fps = 30,
    bool audio = true,
  }) async {
    lastFps = fps;
    lastAudio = audio;
    if (!allowed) return false;
    stream.add({
      'type': startupError == null ? 'started' : 'error',
      'message': startupError,
    });
    return true;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> acknowledgeFrame() async {}
  @override
  Future<void> acknowledgeAudio() async {}
  @override
  Future<void> setHasViewers(bool value) async {}
  @override
  Future<void> openHotspotSettings() async {}
}

void main() {
  late FakeCapture capture;
  late CastServer server;
  late CastController controller;
  var addresses = <LocalAddress>[];

  setUp(() {
    capture = FakeCapture();
    addresses = [const LocalAddress('ap0', '192.168.43.1')];
    server = CastServer(
      loadAsset: (path) => File(path).readAsString(),
      preferredPort: 0,
    );
    controller = CastController(
      capture: capture,
      server: server,
      supported: true,
      discoverAddresses: () async => addresses,
    );
  });
  tearDown(() async {
    await controller.stop();
    controller.dispose();
    await capture.stream.close();
  });

  test(
    'si falta una red no pide permiso ni deja abierto el servidor',
    () async {
      addresses = [];
      await controller.start();
      expect(controller.state, CastState.idle);
      expect(controller.error, contains('punto de acceso'));
      expect(server.isRunning, isFalse);
    },
  );

  test(
    'cancelar el permiso cierra el puerto y permite volver a iniciar',
    () async {
      capture.allowed = false;
      await controller.start();
      expect(controller.state, CastState.idle);
      expect(server.isRunning, isFalse);
      expect(controller.pin, isNull);
      expect(controller.error, contains('Permiso cancelado'));
      capture.allowed = true;
      await controller.start();
      expect(controller.isStreaming, isTrue);
      expect(controller.receiverUrl, 'http://192.168.43.1:${server.port}');
      expect(controller.pin, matches(r'^\d{8}$'));
    },
  );

  test(
    'permite usar la puerta de enlace manual cuando Android oculta la interfaz',
    () async {
      addresses = [];
      expect(controller.useManualAddress('8.8.8.8'), isFalse);
      expect(controller.useManualAddress('192.168.77.1'), isTrue);
      await controller.start();
      expect(controller.isStreaming, isTrue);
      expect(controller.receiverUrl, 'http://192.168.77.1:${server.port}');
      await controller.refreshAddresses();
      expect(controller.selectedAddress, '192.168.77.1');
    },
  );

  test(
    'envía 30 fps por defecto y conserva video si el audio no está disponible',
    () async {
      await controller.start();
      expect(capture.lastFps, 30);
      expect(capture.lastAudio, isTrue);
      capture.stream.add({
        'type': 'audioState',
        'enabled': false,
        'message': 'La app bloquea el audio',
      });
      expect(controller.isStreaming, isTrue);
      expect(controller.audioMessage, contains('bloquea'));
      await controller.stop();
      controller.selectFrameRate(15);
      controller.selectAudio(false);
      await controller.start();
      expect(capture.lastFps, 15);
      expect(capture.lastAudio, isFalse);
    },
  );

  test(
    'un error nativo al arrancar libera la sesión y muestra el motivo',
    () async {
      capture.startupError = 'La captura no está disponible';
      await controller.start();
      expect(controller.state, CastState.idle);
      expect(controller.error, contains('La captura no está disponible'));
      expect(server.isRunning, isFalse);
    },
  );

  test(
    'detener desde Android también cierra el servidor y limpia el código',
    () async {
      await controller.start();
      capture.stream.add({'type': 'stopped'});
      // Let the asynchronous stop finish without depending on frame timers.
      for (var i = 0; i < 30 && controller.state != CastState.idle; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(controller.state, CastState.idle);
      expect(server.isRunning, isFalse);
      expect(controller.pin, isNull);
    },
  );
}
