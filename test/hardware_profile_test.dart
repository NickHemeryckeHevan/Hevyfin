// The TV's device profile: direct play only what its hardware decodes (the TV player shows hardware frames only);
// an AV1 or 10-bit file the hardware can't do is the server's transcode (a black picture before).
import 'package:flutter_test/flutter_test.dart';
import 'package:hevyfin/api/jellyfin.dart';
import 'package:hevyfin/state/device.dart';

void main() {
  // as a Chromecast with Google TV 4K could answer: no AV1, HEVC and VP9 with 10-bit, H.264 8-bit only
  const ccgtv = [
    HwDecoder('hevc', tenBit: true, maxWidth: 4096, maxHeight: 2176),
    HwDecoder('vp9', tenBit: true, maxWidth: 4096, maxHeight: 2176),
    HwDecoder('h264', maxWidth: 4096, maxHeight: 2176),
  ];

  test('direct play lists only the hardware codecs; a codec without 10-bit gets a bit-depth limit', () {
    final p = JellyfinClient.hardwareProfile(ccgtv, null);
    final direct = (p['DirectPlayProfiles'] as List).single as Map;
    expect(direct['VideoCodec'], 'hevc,vp9,h264');
    expect(direct['VideoCodec'], isNot(contains('av1')), reason: 'AV1 is transcoded by the server');
    final byCodec = {for (final c in p['CodecProfiles'] as List) (c as Map)['Codec']: c['Conditions'] as List};
    expect([for (final c in byCodec['h264']!) '${(c as Map)['Property']} ${c['Value']}'], ['VideoBitDepth 8', 'Width 4096', 'Height 2176']);
    expect(byCodec['hevc']!.any((c) => (c as Map)['Property'] == 'VideoBitDepth'), isFalse, reason: 'HEVC 10-bit plays');
    expect((p['TranscodingProfiles'] as List).single, containsPair('VideoCodec', 'h264'));
  });

  test('a quality cap still means a transcode, as before', () {
    expect(JellyfinClient.hardwareProfile(ccgtv, 8000000)['DirectPlayProfiles'], isEmpty);
  });

  test('the decoder list from Android', () {
    final d = HwDecoder.fromMap({'codec': 'av1', 'tenBit': true, 'maxWidth': 3840, 'maxHeight': 2160});
    expect([d.codec, d.tenBit, d.maxWidth, d.maxHeight], ['av1', true, 3840, 2160]);
  });

  test("a transcode's audio track is the one in its URL, not the server's default", () {
    PlaybackInfo info(String url) => PlaybackInfo('s', {'TranscodingUrl': url, 'DefaultAudioStreamIndex': 3});
    expect(info('/videos/x/master.m3u8?MediaSourceId=a&AudioStreamIndex=1&VideoCodec=h264').transcodeAudio, 1);
    expect(info('/videos/x/master.m3u8?MediaSourceId=a&VideoCodec=h264').transcodeAudio, isNull, reason: 'none named: ask for it');
  });
}
