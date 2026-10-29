import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rapidnet/network/cast_server.dart';
import 'package:rapidnet/network/local_address.dart';
import 'package:rapidnet/network/receiver_info.dart';

class Receiver {
  Receiver(this.socket) : messages = StreamIterator<dynamic>(socket);
  final WebSocket socket;
  final StreamIterator<dynamic> messages;

  Future<dynamic> next() async {
    if (!await messages.moveNext().timeout(const Duration(seconds: 3))) {
      throw StateError('El socket se cerró sin respuesta');
    }
    return messages.current;
  }

  void send(Map<String, dynamic> message) => socket.add(jsonEncode(message));
  Future<void> close() async {
    await socket.close();
    await messages.cancel();
  }
}

void main() {
  late CastServer server;
  final receivers = <Receiver>[];

  setUp(() async {
    server = CastServer(
      loadAsset: (path) => File(path).readAsString(),
      controlTimeout: const Duration(milliseconds: 300),
    );
    await server.start(port: 0);
  });

  tearDown(() async {
    for (final receiver in receivers) {
      await receiver.close();
    }
    receivers.clear();
    await server.stop();
  });

  Future<Receiver> connect({
    String? pin,
    bool television = false,
    bool remote = true,
  }) async {
    final receiver = Receiver(
      await WebSocket.connect(
        'ws://127.0.0.1:${server.port}/stream',
        headers: {'Origin': 'http://127.0.0.1:${server.port}'},
      ),
    );
    receivers.add(receiver);
    if (pin != null) {
      receiver.send({
        'type': 'pair',
        'pin': pin,
        if (television) 'receiver': 'tv',
        if (television && remote) 'remote': 1,
      });
    }
    return receiver;
  }

  Map<String, dynamic> remoteState({double volume = 1, bool muted = false}) => {
    'volume': volume,
    'muted': muted,
    'rotation': 0,
    'fit': 'contain',
    'controls': true,
    'audioReady': true,
    'audioAvailable': true,
  };

  Future<(Receiver, String)> television() async {
    final receiver = await connect(pin: server.pin, television: true);
    final greeting = jsonDecode(await receiver.next() as String);
    final id = greeting['receiver']['id'] as String;
    receiver.send({'type': 'receiverState', 'state': remoteState()});
    for (
      var i = 0;
      i < 50 && server.receivers.firstWhere((r) => r.id == id).state == null;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(server.receivers.firstWhere((r) => r.id == id).state, isNotNull);
    return (receiver, id);
  }

  test(
    'el control solo llega a la TV seleccionada y confirma el estado real',
    () async {
      final (first, id) = await television();
      final (second, secondId) = await television();
      final pc = await connect(pin: server.pin);
      await pc.next();
      final pending = server.controlReceiver(
        id,
        RemoteAction.volume,
        value: .35,
      );
      final command = jsonDecode(await first.next() as String);
      expect(command['action'], 'volume');
      expect(command['value'], .35);
      first.send({
        'type': 'controlAck',
        'id': command['id'],
        'ok': true,
        'state': remoteState(volume: .35),
      });
      expect((await pending).ok, isTrue);
      expect(server.receivers.firstWhere((r) => r.id == id).state!.volume, .35);
      expect(
        server.receivers.firstWhere((r) => r.id == secondId).state!.volume,
        1,
      );
      // A command accidentally sent to another peer would arrive before this JPEG.
      server.broadcastFrame(Uint8List.fromList([255, 216, 255, 217]));
      expect(await first.next(), isA<List<int>>());
      expect(await second.next(), isA<List<int>>());
      expect(await pc.next(), isA<List<int>>());
      final pcId = server.receivers.firstWhere((r) => !r.isTelevision).id;
      expect(
        (await server.controlReceiver(pcId, RemoteAction.rotate)).ok,
        isFalse,
      );
    },
  );

  test('receptores no pueden enviar órdenes a otros receptores y se validan ajustes', () async {
    final (tv, id) = await television();
    final pc = await connect(pin: server.pin);
    await pc.next();
    pc.send({
      'type': 'control',
      'id': 999,
      'action': 'disconnect',
      'receiverId': id,
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      (await server.controlReceiver(id, RemoteAction.volume, value: 2)).ok,
      isFalse,
    );
    expect(
      (await server.controlReceiver(id, RemoteAction.mute, value: 'yes')).ok,
      isFalse,
    );
    final pending = server.controlReceiver(id, RemoteAction.rotate);
    final command = jsonDecode(await tv.next() as String);
    expect(command['action'], 'rotate');
    tv.send({
      'type': 'controlAck',
      'id': command['id'],
      'ok': true,
      'state': remoteState(),
    });
    expect((await pending).ok, isTrue);
  });

  test('no reintenta órdenes sin confirmación y cancela las pendientes al desconectar', () async {
    final (tv, id) = await television();
    final first = server.controlReceiver(id, RemoteAction.rotate);
    await tv.next();
    final timeout = await first;
    expect(timeout.ok, isFalse);
    expect(timeout.message, contains('Sin confirmación'));
    final pending = server.controlReceiver(id, RemoteAction.mute, value: true);
    final command = jsonDecode(await tv.next() as String);
    expect(
      command['action'],
      'mute',
      reason: 'No debe haber una rotación reintentada',
    );
    await tv.close();
    expect((await pending).ok, isFalse);
    final (_, newId) = await television();
    expect(newId, isNot(id));
    expect(
      (await server.controlReceiver(id, RemoteAction.disconnect)).ok,
      isFalse,
    );
    expect(server.receivers.any((r) => r.id == newId), isTrue);
  });

  test('el estado de TV inválido no sustituye un estado confirmado', () async {
    final (tv, id) = await television();
    tv.send({
      'type': 'receiverState',
      'state': {...remoteState(), 'volume': -5},
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(server.receivers.firstWhere((r) => r.id == id).state!.volume, 1);
    final pending = server.controlReceiver(id, RemoteAction.hideControls);
    await tv.next();
    await server.stop();
    expect((await pending).ok, isFalse);
  });

  test('sirve el receptor y sus recursos sin acceso a internet', () async {
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    for (final path in [
      '/',
      '/tv',
      '/tv/',
      '/tv.js',
      '/receiver.js',
      '/playback.js',
      '/style.css',
    ]) {
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.port}$path'),
      );
      final response = await request.close();
      expect(response.statusCode, 200);
      expect(response.headers.value('cache-control'), 'no-store');
      expect(
        response.headers.value('content-security-policy'),
        contains("frame-ancestors 'none'"),
      );
      expect(await response.transform(utf8.decoder).join(), isNotEmpty);
    }
    final request = await client.getUrl(
      Uri.parse('http://127.0.0.1:${server.port}/missing'),
    );
    final response = await request.close();
    expect(response.statusCode, 404);
    await response.drain<void>();
  });

  test(
    'no revela imágenes antes de emparejar y rechaza códigos incorrectos',
    () async {
      final receiver = await connect();
      expect(
        server.broadcastFrame(Uint8List.fromList([255, 216, 255, 217])),
        0,
      );
      expect(server.viewerCount, 0);
      receiver.send({'type': 'pair', 'pin': 'incorrecto'});
      expect(await receiver.messages.moveNext(), isFalse);
      expect(receiver.socket.closeCode, 4001);
      expect(server.viewerCount, 0);
    },
  );

  test(
    'envía la última imagen a un receptor que llega con pantalla estática',
    () async {
      final jpeg = Uint8List.fromList([255, 216, 10, 20, 255, 217]);
      server.broadcastFrame(jpeg);
      final receiver = await connect(pin: server.pin);
      expect(jsonDecode(await receiver.next() as String)['type'], 'paired');
      final packet = await receiver.next() as List<int>;
      expect(packet.sublist(24), jpeg);
      expect(server.viewerCount, 1);
    },
  );

  test(
    'descarta imágenes hasta recibir el ACK correcto de cada receptor',
    () async {
      final receiver = await connect(pin: server.pin);
      await receiver.next();
      final jpeg = Uint8List.fromList([255, 216, 255, 217]);
      expect(server.broadcastFrame(jpeg), 28);
      final packet = Uint8List.fromList(await receiver.next() as List<int>);
      final id = ByteData.sublistView(packet).getUint32(4);
      expect(server.broadcastFrame(jpeg), 0);
      receiver.send({'type': 'ack', 'id': id + 1});
      receiver.send({'type': 'pong'});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(server.broadcastFrame(jpeg), 0);
      receiver.send({'type': 'ack', 'id': id});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(server.broadcastFrame(jpeg), 28);
      expect((await receiver.next() as List<int>).sublist(24), jpeg);
    },
  );

  test('un receptor lento no bloquea a otro receptor', () async {
    final first = await connect(pin: server.pin);
    final second = await connect(pin: server.pin);
    await first.next();
    await second.next();
    final jpeg = Uint8List.fromList([255, 216, 255, 217]);
    expect(server.broadcastFrame(jpeg), 56);
    final packet = Uint8List.fromList(await first.next() as List<int>);
    await second.next();
    first.send({
      'type': 'ack',
      'id': ByteData.sublistView(packet).getUint32(4),
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(server.broadcastFrame(jpeg), 28);
    await first.next();
  });

  test('audio y video conservan timestamps, formato y controles de flujo independientes', () async {
    final pcm = Uint8List.fromList([0, 1, 0, 2]);
    expect(server.broadcastAudio(pcm, timestampUs: 123456), 0);
    server.setAudioState(enabled: true, message: 'Audio interno activo');
    final receiver = await connect(pin: server.pin);
    final paired = jsonDecode(await receiver.next() as String);
    expect(paired['protocol'], 2);
    expect(paired['audio']['enabled'], isTrue);
    int? firstAudioId;
    for (var i = 0; i < 6; i++) {
      expect(server.broadcastAudio(pcm, timestampUs: 123456 + i * 20000), 28);
      final packet = Uint8List.fromList(await receiver.next() as List<int>);
      final header = ByteData.sublistView(packet);
      expect(header.getUint8(0), 2);
      expect(header.getUint8(1), 2);
      expect(header.getUint16(2), 2);
      expect(header.getUint64(8), 123456 + i * 20000);
      expect(header.getUint32(16), 48000);
      expect(packet.sublist(24), pcm);
      firstAudioId ??= header.getUint32(4);
    }
    expect(server.broadcastAudio(pcm, timestampUs: 999999), 0);
    final jpeg = Uint8List.fromList([255, 216, 255, 217]);
    expect(server.broadcastFrame(jpeg, timestampUs: 888888), 28);
    final frame = Uint8List.fromList(await receiver.next() as List<int>);
    expect(ByteData.sublistView(frame).getUint8(0), 1);
    expect(ByteData.sublistView(frame).getUint64(8), 888888);
    receiver.send({'type': 'ackAudio', 'id': -1});
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(server.broadcastAudio(pcm, timestampUs: 1000000), 0);
    receiver.send({'type': 'ackAudio', 'id': firstAudioId});
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(server.broadcastAudio(pcm, timestampUs: 1000000), 28);
    await receiver.next();
    expect(server.broadcastFrame(jpeg), 0);
  });

  test('rechaza sitios web ajenos como origen del WebSocket', () async {
    await expectLater(
      WebSocket.connect(
        'ws://127.0.0.1:${server.port}/stream',
        headers: {'Origin': 'https://example.com'},
      ),
      throwsA(isA<WebSocketException>()),
    );
  });

  test(
    'limita intentos de código y termina todos los receptores al detener',
    () async {
      for (var i = 0; i < 5; i++) {
        final receiver = await connect(pin: 'incorrecto');
        expect(await receiver.messages.moveNext(), isFalse);
        expect(receiver.socket.closeCode, 4001);
      }
      final blocked = await connect(pin: server.pin);
      expect(await blocked.messages.moveNext(), isFalse);
      expect(blocked.socket.closeCode, 4003);
      await server.stop();
      expect(server.pin, isNull);
      expect(server.viewerCount, 0);
      await server.start(port: 0);
      final active = await connect(pin: server.pin);
      await active.next();
      await server.stop();
      expect(jsonDecode(await active.next() as String)['type'], 'stopped');
      expect(await active.messages.moveNext(), isFalse);
      expect(active.socket.closeCode, 4004);
    },
  );

  test('la detección solo recomienda direcciones IPv4 privadas válidas', () {
    for (final ip in [
      '192.168.43.1',
      '192.168.137.1',
      '172.16.0.1',
      '172.31.255.254',
      '10.1.2.3',
    ]) {
      expect(LocalAddress.isPrivateIpv4(ip), isTrue, reason: ip);
    }
    for (final ip in [
      '127.0.0.1',
      '8.8.8.8',
      '100.64.1.1',
      '172.32.0.1',
      '192.168.0.999',
      '::1',
      'hello',
    ]) {
      expect(LocalAddress.isPrivateIpv4(ip), isFalse, reason: ip);
    }
    expect(
      const LocalAddress('ap0', '192.168.43.1').priority,
      lessThan(const LocalAddress('wlan0', '192.168.1.2').priority),
    );
  });
}
