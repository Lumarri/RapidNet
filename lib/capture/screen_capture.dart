import 'package:flutter/services.dart';

enum CaptureQuality {
  light('480p', 'Ligera · 480p', 480, 50),
  balanced('720p HD', 'HD · 720p', 720, 78),
  sharp('Nativa', 'Resolución original', 0, 85);

  const CaptureQuality(
    this.label,
    this.description,
    this.shortEdge,
    this.jpegQuality,
  );
  final String label;
  final String description;

  /// Shortest output side; zero keeps the source's native resolution.
  final int shortEdge;
  final int jpegQuality;

  Map<String, Object> toMap({int fps = 30, bool audio = true}) => {
    'shortEdge': shortEdge,
    'fps': fps,
    'quality': jpegQuality,
    'audio': audio,
  };
}

abstract interface class ScreenCapture {
  Stream<dynamic> get events;
  Future<bool> start(CaptureQuality quality, {int fps = 30, bool audio = true});
  Future<void> stop();
  Future<void> acknowledgeFrame();
  Future<void> acknowledgeAudio();
  Future<void> setHasViewers(bool value);
  Future<void> openHotspotSettings();
}

class AndroidScreenCapture implements ScreenCapture {
  static const _methods = MethodChannel('rapidnet/capture');
  static const _events = EventChannel('rapidnet/frames');

  @override
  Stream<dynamic> get events => _events.receiveBroadcastStream();

  @override
  Future<bool> start(
    CaptureQuality quality, {
    int fps = 30,
    bool audio = true,
  }) async =>
      await _methods.invokeMethod<bool>(
        'start',
        quality.toMap(fps: fps, audio: audio),
      ) ??
      false;

  @override
  Future<void> stop() => _methods.invokeMethod<void>('stop');

  @override
  Future<void> acknowledgeFrame() => _methods.invokeMethod<void>('ack');

  @override
  Future<void> acknowledgeAudio() => _methods.invokeMethod<void>('ackAudio');

  @override
  Future<void> setHasViewers(bool value) =>
      _methods.invokeMethod<void>('viewers', {'enabled': value});

  @override
  Future<void> openHotspotSettings() =>
      _methods.invokeMethod<void>('hotspotSettings');
}
