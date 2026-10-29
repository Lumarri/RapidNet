enum RemoteAction {
  up,
  down,
  left,
  right,
  select,
  back,
  showControls,
  hideControls,
  rotate,
  volume,
  mute,
  fit,
  disconnect,
}

class ReceiverRemoteState {
  const ReceiverRemoteState({
    required this.volume,
    required this.muted,
    required this.rotation,
    required this.fillScreen,
    required this.controlsVisible,
    required this.audioReady,
    required this.audioAvailable,
  });

  final double volume;
  final bool muted;
  final int rotation;
  final bool fillScreen;
  final bool controlsVisible;
  final bool audioReady;
  final bool audioAvailable;

  static ReceiverRemoteState? tryParse(dynamic value) {
    if (value is! Map) return null;
    final volume = value['volume'];
    final rotation = value['rotation'];
    if (volume is! num ||
        !volume.isFinite ||
        volume < 0 ||
        volume > 1 ||
        rotation is! int ||
        rotation < 0 ||
        rotation > 3 ||
        value['muted'] is! bool ||
        value['controls'] is! bool ||
        value['audioReady'] is! bool ||
        value['audioAvailable'] is! bool ||
        !['contain', 'cover'].contains(value['fit'])) {
      return null;
    }
    return ReceiverRemoteState(
      volume: volume.toDouble(),
      muted: value['muted'] as bool,
      rotation: rotation,
      fillScreen: value['fit'] == 'cover',
      controlsVisible: value['controls'] as bool,
      audioReady: value['audioReady'] as bool,
      audioAvailable: value['audioAvailable'] as bool,
    );
  }
}

class ReceiverInfo {
  const ReceiverInfo({
    required this.id,
    required this.name,
    required this.isTelevision,
    required this.supportsRemote,
    required this.state,
  });

  final String id;
  final String name;
  final bool isTelevision;
  final bool supportsRemote;
  final ReceiverRemoteState? state;
}

class RemoteControlResult {
  const RemoteControlResult(this.ok, [this.message = '']);
  final bool ok;
  final String message;
}
