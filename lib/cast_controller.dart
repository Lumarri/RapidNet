import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'capture/screen_capture.dart';
import 'network/cast_server.dart';
import 'network/local_address.dart';
import 'network/receiver_info.dart';

enum CastState { idle, starting, streaming, stopping }

class CastController extends ChangeNotifier {
  CastController({
    required this.capture,
    required this.server,
    Future<List<LocalAddress>> Function()? discoverAddresses,
    bool? supported,
  }) : _discoverAddresses = discoverAddresses ?? LocalAddress.discover,
       isSupported = supported ?? Platform.isAndroid {
    server.onViewersChanged = _viewersChanged;
    server.onReceiverStateChanged = _changed;
    server.onError = (error) =>
        unawaited(_fail('Se perdió el servidor local: $error'));
    if (isSupported) {
      _subscription = capture.events.listen(
        _onEvent,
        onError: (Object error) => unawaited(_fail('Falló la captura: $error')),
      );
    }
  }

  final ScreenCapture capture;
  final CastServer server;
  final Future<List<LocalAddress>> Function() _discoverAddresses;
  final bool isSupported;
  StreamSubscription<dynamic>? _subscription;
  Completer<void>? _started;
  Timer? _timer;
  bool _disposed = false;
  CastState state = CastState.idle;
  CaptureQuality quality = CaptureQuality.balanced;
  int targetFps = 30;
  bool captureAudio = true;
  bool audioActive = false;
  String audioMessage = 'Audio interno · Android 10 o posterior';
  List<LocalAddress> addresses = [];
  String? selectedAddress;
  String? _manualAddress;
  String? error;
  int fps = 0;
  double megabitsPerSecond = 0;
  Duration elapsed = Duration.zero;
  DateTime? _startTime;
  int _frames = 0;
  int _bytes = 0;

  bool get isBusy => state == CastState.starting || state == CastState.stopping;
  bool get isStreaming => state == CastState.streaming;
  int get viewers => server.viewerCount;
  List<ReceiverInfo> get televisions =>
      server.receivers.where((r) => r.isTelevision).toList();
  Future<RemoteControlResult> controlTelevision(
    String id,
    RemoteAction action, {
    Object? value,
  }) => server.controlReceiver(id, action, value: value);
  String? get pin => server.pin;
  String? get receiverUrl => selectedAddress == null || !server.isRunning
      ? null
      : 'http://$selectedAddress:${server.port}';

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> refreshAddresses() async {
    var detected = <LocalAddress>[];
    try {
      detected = await _discoverAddresses();
    } catch (_) {
      if (_manualAddress == null) {
        error = 'No se pudieron leer las direcciones de red. Puedes ingresar la IP manualmente.';
      }
    }
    addresses = [...detected];
    if (_manualAddress != null &&
        !addresses.any((a) => a.address == _manualAddress)) {
      addresses.add(LocalAddress('manual', _manualAddress!));
    }
    if (!addresses.any((a) => a.address == selectedAddress)) {
      selectedAddress = addresses.isEmpty ? null : addresses.first.address;
    }
    _changed();
  }

  bool useManualAddress(String value) {
    final parsed = InternetAddress.tryParse(value.trim());
    if (parsed == null || !LocalAddress.isPrivateIpv4(parsed.address)) {
      return false;
    }
    _manualAddress = parsed.address;
    addresses = addresses.where((a) => a.interfaceName != 'manual').toList();
    if (!addresses.any((a) => a.address == parsed.address)) {
      addresses.add(LocalAddress('manual', parsed.address));
    }
    selectedAddress = parsed.address;
    _changed();
    return true;
  }

  void selectAddress(String value) {
    selectedAddress = value;
    _changed();
  }

  void selectQuality(CaptureQuality value) {
    if (state != CastState.idle) return;
    quality = value;
    _changed();
  }

  void selectFrameRate(int value) {
    if (state != CastState.idle || ![15, 30].contains(value)) return;
    targetFps = value;
    _changed();
  }

  void selectAudio(bool value) {
    if (state != CastState.idle) return;
    captureAudio = value;
    _changed();
  }

  Future<void> start() async {
    if (state != CastState.idle) return;
    error = null;
    if (!isSupported) {
      error = 'Instala RapidNet en un celular Android para transmitir.';
      _changed();
      return;
    }
    state = CastState.starting;
    _changed();
    try {
      await refreshAddresses();
      if (addresses.isEmpty) {
        throw StateError(
          'Activa el punto de acceso Wi-Fi y conecta tu PC o TV. En la PC también puedes usar anclaje USB. '
          'Después vuelve a intentar.',
        );
      }
      await server.start();
      final started = Completer<void>();
      _started = started;
      unawaited(started.future.catchError((Object _) {}));
      audioActive = false;
      audioMessage = captureAudio
          ? 'Preparando audio interno…'
          : 'Audio desactivado';
      server.setAudioState(enabled: false, message: audioMessage);
      final allowed = await capture.start(
        quality,
        fps: targetFps,
        audio: captureAudio,
      );
      if (!allowed) {
        if (!started.isCompleted) started.complete();
        await stop();
        error = 'Permiso cancelado. Para transmitir debes autorizar compartir la pantalla.';
        _changed();
        return;
      }
      await started.future.timeout(const Duration(seconds: 15));
      if (state != CastState.starting) return;
      state = CastState.streaming;
      _startTime = DateTime.now();
      elapsed = Duration.zero;
      _frames = _bytes = fps = 0;
      megabitsPerSecond = 0;
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        fps = _frames;
        megabitsPerSecond = _bytes * 8 / 1000000;
        _frames = _bytes = 0;
        elapsed = DateTime.now().difference(_startTime!);
        _changed();
      });
      await capture.setHasViewers(viewers > 0);
      _changed();
    } catch (e) {
      await _fail(
        e is SocketException
            ? 'No se pudo abrir el puerto 8787. Cierra otra sesión y vuelve a intentar.'
            : e is PlatformException
            ? (e.message ?? 'Android no pudo iniciar la captura.')
            : e.toString().replaceFirst('Bad state: ', ''),
      );
    } finally {
      _started = null;
    }
  }

  void _onEvent(dynamic event) {
    if (_disposed) return;
    if (event is Uint8List) {
      if (isStreaming) {
        final bytes = server.broadcastFrame(event);
        if (bytes > 0) {
          _frames++;
          _bytes += bytes;
        }
      }
      unawaited(capture.acknowledgeFrame().catchError((Object _) {}));
    } else if (event is Map) {
      switch (event['type']) {
        case 'video':
          if (isStreaming && event['data'] is Uint8List) {
            final bytes = server.broadcastFrame(
              event['data'] as Uint8List,
              timestampUs: event['timestampUs'] as int?,
            );
            if (bytes > 0) {
              _frames++;
              _bytes += bytes;
            }
          }
          unawaited(capture.acknowledgeFrame().catchError((Object _) {}));
        case 'audio':
          if (isStreaming && event['data'] is Uint8List) {
            _bytes += server.broadcastAudio(
              event['data'] as Uint8List,
              timestampUs: event['timestampUs'] as int,
              sampleRate: event['sampleRate'] as int? ?? 48000,
              channels: event['channels'] as int? ?? 2,
            );
          }
          unawaited(capture.acknowledgeAudio().catchError((Object _) {}));
        case 'audioState':
          audioActive = event['enabled'] == true;
          audioMessage =
              event['message']?.toString() ?? 'Audio interno no disponible';
          server.setAudioState(enabled: audioActive, message: audioMessage);
          _changed();
        case 'started':
          if (_started != null && !_started!.isCompleted) _started!.complete();
        case 'stopped':
          if (_started != null && !_started!.isCompleted) {
            _started!.completeError(StateError('Android detuvo la captura.'));
          }
          if (state == CastState.streaming) unawaited(stop());
        case 'error':
          final message =
              event['message']?.toString() ?? 'Falló la captura de pantalla.';
          if (_started != null && !_started!.isCompleted) {
            _started!.completeError(StateError(message));
          } else {
            unawaited(_fail(message));
          }
      }
    }
  }

  void _viewersChanged() {
    if (state == CastState.streaming || state == CastState.starting) {
      unawaited(capture.setHasViewers(viewers > 0).catchError((Object _) {}));
    }
    _changed();
  }

  Future<void> _fail(String message) async {
    await stop();
    error = message;
    _changed();
  }

  Future<void> stop() async {
    if (state == CastState.stopping) return;
    state = CastState.stopping;
    _timer?.cancel();
    _timer = null;
    _changed();
    try {
      if (isSupported) await capture.stop();
    } catch (_) {
      // Always close the network session even if the native side already died.
    }
    await server.stop();
    fps = 0;
    megabitsPerSecond = 0;
    audioActive = false;
    state = CastState.idle;
    _changed();
  }

  Future<void> openHotspotSettings() async {
    try {
      await capture.openHotspotSettings();
    } catch (_) {
      error = 'Abre Ajustes > Conexiones > Punto de acceso en tu celular.';
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_subscription?.cancel());
    server.onViewersChanged = null;
    server.onReceiverStateChanged = null;
    server.onError = null;
    unawaited(server.stop());
    if (isSupported) unawaited(capture.stop().catchError((Object _) {}));
    super.dispose();
  }
}
