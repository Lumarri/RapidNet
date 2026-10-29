import 'dart:typed_data';

/// Protocol v2: type:u8, version:u8, channels:u16, id:u32,
/// monotonic timestamp in microseconds:u64, sampleRate:u32, reserved:u32,
/// followed by JPEG (type 1) or interleaved signed PCM16 little-endian (type 2).
abstract final class MediaPacket {
  static const headerSize = 24;
  static const video = 1;
  static const audio = 2;

  static Uint8List encode({
    required int type,
    required int id,
    required int timestampUs,
    required Uint8List payload,
    int sampleRate = 0,
    int channels = 0,
  }) {
    final packet = Uint8List(headerSize + payload.length);
    final header = ByteData.sublistView(packet);
    header.setUint8(0, type);
    header.setUint8(1, 2);
    header.setUint16(2, channels);
    header.setUint32(4, id);
    header.setUint64(8, timestampUs);
    header.setUint32(16, sampleRate);
    packet.setRange(headerSize, packet.length, payload);
    return packet;
  }
}
