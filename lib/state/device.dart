import 'package:flutter/services.dart';

import '../host.dart';

/// What kind of screen we run on. Android TV / Google TV is detected natively;
/// HEVYFIN_TV=1 turns the TV interface on elsewhere (for testing with a keyboard).
abstract final class Device {
  static bool isTv = false;

  /// The TV's hardware video decoders (`{codec, tenBit, maxWidth, maxHeight}`), read once at the start; null when
  /// not a TV or not readable (then the player asks for direct play of everything, as before).
  static List<HwDecoder>? decoders;

  static Future<void> init() async {
    if (Host.env('HEVYFIN_TV') == '1') {
      isTv = true;
      return;
    }
    if (!Host.isAndroid) return;
    try {
      isTv = await const MethodChannel('hevyfin/device').invokeMethod<bool>('isTv') ?? false;
      if (isTv) {
        final l = await const MethodChannel('hevyfin/device').invokeMethod<List>('decoders');
        decoders = [for (final d in l ?? const []) if (d is Map) HwDecoder.fromMap(d)];
      }
    } catch (_) {}
  }
}

/// One codec the device decodes in hardware (Jellyfin's codec name).
class HwDecoder {
  final String codec;
  final bool tenBit;
  final int maxWidth, maxHeight;
  const HwDecoder(this.codec, {this.tenBit = false, this.maxWidth = 0, this.maxHeight = 0});

  factory HwDecoder.fromMap(Map m) => HwDecoder('${m['codec']}',
      tenBit: m['tenBit'] == true, maxWidth: (m['maxWidth'] as num?)?.toInt() ?? 0, maxHeight: (m['maxHeight'] as num?)?.toInt() ?? 0);
}
