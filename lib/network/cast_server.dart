import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'media_packet.dart';
import 'receiver_info.dart';

typedef AssetLoader = Future<String> Function(String path);

class _Viewer {
  _Viewer(
    this.socket,
    this.id,
    this.name,
    this.isTelevision,
    this.supportsRemote,
  );
  final WebSocket socket;
  final String id;
  final String name;
  final bool isTelevision;
  final bool supportsRemote;
  ReceiverRemoteState? state;
  final controls = <int, Completer<RemoteControlResult>>{};
  int? pendingFrame;
  final pendingAudio = <int>{};
  DateTime lastAcknowledged = DateTime.now();
}

/// Local receiver and JPEG transport. No discovery, cloud, or STUN servers
/// are involved, so the phone can itself be the hotspot host.
class CastServer {
  CastServer({
    required this.loadAsset,
    this.preferredPort = 8787,
    this.controlTimeout = const Duration(seconds: 3),
  });

  final AssetLoader loadAsset;
  final int preferredPort;
  final Duration controlTimeout;
  int _nextViewerId = 0;
  int _nextControlId = 0;
  int _tvSequence = 0;
  int _pcSequence = 0;
  final _viewers = <_Viewer>{};
  final _pendingSockets = <WebSocket>{};
  final _attempts = <String, List<DateTime>>{};
  HttpServer? _server;
  Timer? _heartbeat;
  String? _pin;
  int _frameId = 0;
  Uint8List? _latestFrame;
  int _latestFrameTimestamp = 0;
  int _audioId = 0;
  final _clock = Stopwatch()..start();
  Map<String, dynamic> _audioState = {
    'enabled': false,
    'message': 'Esperando audio del celular',
  };
  bool _closing = false;

  void Function()? onViewersChanged;
  void Function()? onReceiverStateChanged;
  void Function(Object error)? onError;
  int get viewerCount => _viewers.length;
  List<ReceiverInfo> get receivers => List.unmodifiable(
    _viewers.map(
      (viewer) => ReceiverInfo(
        id: viewer.id,
        name: viewer.name,
        isTelevision: viewer.isTelevision,
        supportsRemote: viewer.supportsRemote,
        state: viewer.state,
      ),
    ),
  );
  int get port => _server?.port ?? 0;
  String? get pin => _pin;
  bool get isRunning => _server != null;

  Future<void> start({int? port}) async {
    if (_server != null) return;
    final files = <String, (String, String)>{};
    for (final entry in const {
      '/': ('assets/receiver/index.html', 'text/html; charset=utf-8'),
      '/tv': ('assets/receiver/index.html', 'text/html; charset=utf-8'),
      '/tv/': ('assets/receiver/index.html', 'text/html; charset=utf-8'),
      '/tv.js': ('assets/receiver/tv.js', 'text/javascript; charset=utf-8'),
      '/receiver.js': (
        'assets/receiver/receiver.js',
        'text/javascript; charset=utf-8',
      ),
      '/playback.js': (
        'assets/receiver/playback.js',
        'text/javascript; charset=utf-8',
      ),
      '/style.css': ('assets/receiver/style.css', 'text/css; charset=utf-8'),
    }.entries) {
      files[entry.key] = (await loadAsset(entry.value.$1), entry.value.$2);
    }
    final random = Random.secure();
    _pin = (10000000 + random.nextInt(90000000)).toString();
    _frameId = 0;
    _tvSequence = _pcSequence = 0;
    _closing = false;
    _attempts.clear();
    final server = await HttpServer.bind(
      InternetAddress.anyIPv4,
      port ?? preferredPort,
      shared: false,
    );
    _server = server;
    server.listen(
      (request) => unawaited(_handle(request, files)),
      onError: (Object error) => onError?.call(error),
    );
    _heartbeat = Timer.periodic(const Duration(seconds: 5), (_) {
      final now = DateTime.now();
      for (final viewer in _viewers.toList()) {
        if (now.difference(viewer.lastAcknowledged).inSeconds > 20) {
          _remove(viewer);
          unawaited(viewer.socket.close(4000, 'Receptor sin respuesta'));
        } else {
          try {
            viewer.socket.add('{"type":"ping"}');
          } catch (_) {
            _remove(viewer);
          }
        }
      }
      _attempts.removeWhere((_, times) {
        times.removeWhere((t) => now.difference(t).inMinutes >= 1);
        return times.isEmpty;
      });
    });
  }

  Future<void> _handle(
    HttpRequest request,
    Map<String, (String, String)> files,
  ) async {
    try {
      final response = request.response;
      response.headers
        ..set('Cache-Control', 'no-store')
        ..set('X-Content-Type-Options', 'nosniff')
        ..set('Referrer-Policy', 'no-referrer')
        ..set('X-Frame-Options', 'DENY')
        ..set(
          'Content-Security-Policy',
          "default-src 'none'; script-src 'self'; style-src 'self'; "
              "img-src 'self' blob:; connect-src 'self'; "
              "frame-ancestors 'none'; base-uri 'none'; form-action 'self'",
        );
      if (_closing || request.method != 'GET') {
        response.statusCode = HttpStatus.methodNotAllowed;
        await response.close();
        return;
      }
      if (request.uri.path == '/stream') {
        if (!WebSocketTransformer.isUpgradeRequest(request)) {
          response.statusCode = HttpStatus.upgradeRequired;
          await response.close();
          return;
        }
        final origin = request.headers.value('origin');
        final host = request.headers.value('host');
        // Prevent an unrelated website from pairing to the local server.
        if (origin == null || origin != 'http://$host') {
          response.statusCode = HttpStatus.forbidden;
          await response.close();
          return;
        }
        if (_viewers.length + _pendingSockets.length >= 8) {
          response.statusCode = HttpStatus.serviceUnavailable;
          await response.close();
          return;
        }
        final ip = request.connectionInfo?.remoteAddress.address ?? 'unknown';
        final socket = await WebSocketTransformer.upgrade(request);
        if (_closing) {
          await socket.close(WebSocketStatus.goingAway);
          return;
        }
        socket.pingInterval = const Duration(seconds: 10);
        _accept(socket, ip);
        return;
      }
      final file = files[request.uri.path];
      if (file == null) {
        response.statusCode = HttpStatus.notFound;
      } else {
        response.headers.set('Content-Type', file.$2);
        response.write(file.$1);
      }
      await response.close();
    } catch (_) {
      // A browser closing a tab during a response is not a session failure.
      try {
        await request.response.close();
      } catch (_) {}
    }
  }

  void _accept(WebSocket socket, String ip) {
    _pendingSockets.add(socket);
    _Viewer? viewer;
    final timeout = Timer(const Duration(seconds: 15), () {
      if (viewer == null) unawaited(socket.close(4001, 'Falta el código'));
    });
    socket.listen(
      (dynamic data) {
        if (data is! String || data.length > 1024) {
          unawaited(socket.close(4002, 'Mensaje inválido'));
          return;
        }
        Map<String, dynamic> message;
        try {
          message = jsonDecode(data) as Map<String, dynamic>;
        } catch (_) {
          unawaited(socket.close(4002, 'Mensaje inválido'));
          return;
        }
        if (viewer == null) {
          final now = DateTime.now();
          // Bound memory even on networks with many clients.
          if (!_attempts.containsKey(ip) && _attempts.length >= 128) {
            unawaited(socket.close(4003, 'Inténtalo en un minuto'));
            return;
          }
          final attempts = _attempts.putIfAbsent(ip, () => []);
          attempts.removeWhere((t) => now.difference(t).inMinutes >= 1);
          if (attempts.length >= 5) {
            unawaited(
              socket.close(4003, 'Demasiados intentos. Espera un minuto.'),
            );
            return;
          }
          if (message['type'] != 'pair' || message['pin'] != _pin) {
            attempts.add(now);
            unawaited(socket.close(4001, 'Código incorrecto'));
            return;
          }
          timeout.cancel();
          _pendingSockets.remove(socket);
          final television = message['receiver'] == 'tv';
          final name = television
              ? 'TV ${++_tvSequence}'
              : 'PC ${++_pcSequence}';
          viewer = _Viewer(
            socket,
            'receiver-${++_nextViewerId}',
            name,
            television,
            television && message['remote'] == 1,
          );
          _viewers.add(viewer!);
          socket.add(
            jsonEncode({
              'type': 'paired',
              'protocol': 2,
              'audio': _audioState,
              'receiver': {
                'id': viewer!.id,
                'name': name,
                'remote': viewer!.supportsRemote,
              },
            }),
          );
          // New receivers get the latest image even if the phone is static.
          if (_latestFrame != null) {
            broadcastFrame(_latestFrame!, timestampUs: _latestFrameTimestamp);
          }
          onViewersChanged?.call();
        } else if (message['type'] == 'receiverState' &&
            viewer!.supportsRemote) {
          final state = ReceiverRemoteState.tryParse(message['state']);
          if (state != null) {
            viewer!.state = state;
            onReceiverStateChanged?.call();
          }
        } else if (message['type'] == 'controlAck' && viewer!.supportsRemote) {
          final pending = viewer!.controls.remove(message['id']);
          if (pending != null) {
            final state = ReceiverRemoteState.tryParse(message['state']);
            if (state != null) viewer!.state = state;
            final description = message['message'];
            pending.complete(
              RemoteControlResult(
                message['ok'] == true,
                description is String
                    ? description.substring(0, min(description.length, 160))
                    : '',
              ),
            );
            onReceiverStateChanged?.call();
          }
        } else if (message['type'] == 'ack' &&
            message['id'] == viewer!.pendingFrame) {
          viewer!
            ..pendingFrame = null
            ..lastAcknowledged = DateTime.now();
        } else if (message['type'] == 'ackAudio') {
          if (viewer!.pendingAudio.remove(message['id'])) {
            viewer!.lastAcknowledged = DateTime.now();
          }
        } else if (message['type'] == 'pong') {
          // A heartbeat must not unlock an unacknowledged JPEG frame.
          if (viewer!.pendingFrame == null) {
            viewer!.lastAcknowledged = DateTime.now();
          }
        }
      },
      onDone: () {
        timeout.cancel();
        _pendingSockets.remove(socket);
        if (viewer != null) _remove(viewer!);
      },
      onError: (Object error) {
        timeout.cancel();
        _pendingSockets.remove(socket);
        if (viewer != null) _remove(viewer!);
        unawaited(socket.close());
      },
      cancelOnError: true,
    );
  }

  void _remove(_Viewer viewer) {
    if (_viewers.remove(viewer)) {
      _cancelControls(viewer);
      onViewersChanged?.call();
    }
  }

  void _cancelControls(_Viewer viewer) {
    for (final pending in viewer.controls.values) {
      if (!pending.isCompleted) {
        pending.complete(
          const RemoteControlResult(false, 'La TV se desconectó.'),
        );
      }
    }
    viewer.controls.clear();
  }

  /// Only the phone calls this method. Receivers cannot issue commands to other
  /// receivers, and no unauthenticated HTTP remote-control endpoint is exposed.
  Future<RemoteControlResult> controlReceiver(
    String id,
    RemoteAction action, {
    Object? value,
  }) async {
    _Viewer? target;
    for (final viewer in _viewers) {
      if (viewer.id == id) {
        target = viewer;
        break;
      }
    }
    if (_closing ||
        target == null ||
        target.socket.readyState != WebSocket.open) {
      return const RemoteControlResult(false, 'La TV ya no está conectada.');
    }
    if (!target.supportsRemote || target.state == null) {
      return const RemoteControlResult(
        false,
        'Recarga el modo TV y conecta con el código para habilitar el control.',
      );
    }
    if ((action == RemoteAction.volume &&
            (value is! num || !value.isFinite || value < 0 || value > 1)) ||
        (action == RemoteAction.mute && value is! bool) ||
        (action == RemoteAction.fit && !['contain', 'cover'].contains(value))) {
      return const RemoteControlResult(false, 'El ajuste no es válido.');
    }
    if (target.controls.length >= 4) {
      return const RemoteControlResult(false, 'Espera la respuesta de la TV.');
    }
    final commandId = ++_nextControlId;
    final pending = Completer<RemoteControlResult>();
    target.controls[commandId] = pending;
    try {
      target.socket.add(
        jsonEncode({
          'type': 'control',
          'id': commandId,
          'action': action.name,
          'value': value,
        }),
      );
    } catch (_) {
      _remove(target);
    }
    // Never retry a timed-out rotation or OK: the TV might already have applied it.
    return pending.future
        .timeout(
          controlTimeout,
          onTimeout: () => const RemoteControlResult(
            false,
            'Sin confirmación de la TV. Comprueba la conexión.',
          ),
        )
        .whenComplete(() => target!.controls.remove(commandId));
  }

  /// One frame in flight per viewer: a slow PC never queues stale images.
  /// Audio and video share the sender's monotonic clock for playback sync.
  int broadcastFrame(Uint8List jpeg, {int? timestampUs}) {
    if (_closing || jpeg.isEmpty) return 0;
    _latestFrame = jpeg;
    _latestFrameTimestamp = timestampUs ?? _clock.elapsedMicroseconds;
    final available = _viewers
        .where(
          (v) =>
              v.pendingFrame == null && v.socket.readyState == WebSocket.open,
        )
        .toList();
    if (available.isEmpty) return 0;
    _frameId = (_frameId + 1) & 0xffffffff;
    final packet = MediaPacket.encode(
      type: MediaPacket.video,
      id: _frameId,
      timestampUs: _latestFrameTimestamp,
      payload: jpeg,
    );
    var sent = 0;
    for (final viewer in available) {
      try {
        viewer.pendingFrame = _frameId;
        viewer.socket.add(packet);
        sent += packet.length;
      } catch (_) {
        _remove(viewer);
        unawaited(viewer.socket.close());
      }
    }
    return sent;
  }

  void setAudioState({required bool enabled, required String message}) {
    _audioState = {'enabled': enabled, 'message': message};
    final update = jsonEncode({'type': 'audioState', ..._audioState});
    for (final viewer in _viewers.toList()) {
      try {
        viewer.socket.add(update);
      } catch (_) {
        _remove(viewer);
      }
    }
  }

  /// At most six 20 ms audio chunks in flight per receiver. Slow receivers
  /// drop audio instead of growing a stale, unbounded playback queue.
  int broadcastAudio(
    Uint8List pcm, {
    required int timestampUs,
    int sampleRate = 48000,
    int channels = 2,
  }) {
    if (_closing ||
        pcm.isEmpty ||
        channels < 1 ||
        channels > 2 ||
        sampleRate < 8000 ||
        sampleRate > 96000 ||
        pcm.length % (channels * 2) != 0) {
      return 0;
    }
    final available = _viewers
        .where(
          (v) =>
              v.pendingAudio.length < 6 &&
              v.socket.readyState == WebSocket.open,
        )
        .toList();
    if (available.isEmpty) return 0;
    _audioId = (_audioId + 1) & 0xffffffff;
    final packet = MediaPacket.encode(
      type: MediaPacket.audio,
      id: _audioId,
      timestampUs: timestampUs,
      payload: pcm,
      sampleRate: sampleRate,
      channels: channels,
    );
    var sent = 0;
    for (final viewer in available) {
      try {
        viewer.pendingAudio.add(_audioId);
        viewer.socket.add(packet);
        sent += packet.length;
      } catch (_) {
        _remove(viewer);
      }
    }
    return sent;
  }

  Future<void> stop() async {
    _closing = true;
    _heartbeat?.cancel();
    _heartbeat = null;
    final sockets = [..._viewers.map((v) => v.socket), ..._pendingSockets];
    for (final viewer in _viewers) {
      _cancelControls(viewer);
    }
    _viewers.clear();
    _pendingSockets.clear();
    _attempts.clear();
    _pin = null;
    _latestFrame = null;
    _audioState = {'enabled': false, 'message': 'Audio detenido'};
    final server = _server;
    _server = null;
    for (final socket in sockets) {
      if (socket.readyState != WebSocket.open) continue;
      try {
        socket.add('{"type":"stopped"}');
      } catch (_) {
        // Already-closed pending sockets must not interrupt session cleanup.
      }
      // Do not wait for an unreachable receiver's close handshake.
      unawaited(socket.close(4004, 'El celular detuvo la transmisión'));
    }
    await server?.close(force: true);
    onViewersChanged?.call();
  }
}
