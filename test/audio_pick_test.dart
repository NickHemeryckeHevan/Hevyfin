// The Android apps' mpv has no TrueHD decoder: the track to play instead.
import 'package:flutter_test/flutter_test.dart';
import 'package:hevyfin/state/audio_pick.dart';

AudioOption t(String codec, String lang, int ch, {String title = '', bool def = false}) => (codec: codec, language: lang, title: title, channels: ch, isDefault: def);
bool eng(String? l) => l == 'eng';
bool noTrueHd(String? c) => c == 'truehd';

void main() {
  final bluray = [
    t('truehd', 'eng', 8, title: 'Surround 7.1 Atmos', def: true),
    t('eac3', 'eng', 8, title: 'Surround 7.1'),
    t('ac3', 'eng', 2, title: 'Descriptive Audio'),
    t('ac3', 'fre', 6),
    t('ac3', 'spa', 6),
    t('ac3', 'eng', 2, title: 'Commentary by the director'),
  ];
  test('a silent TrueHD default gives the other full English track', () {
    expect(pickAudio(bluray, eng, silent: noTrueHd), (own: 0, play: 1));
  });
  test('where TrueHD plays, it stays', () {
    expect(pickAudio(bluray, eng, silent: (_) => false), (own: 0, play: 0));
  });
  test('another language as the default: English, not TrueHD, not Italian', () {
    final w = [t('truehd', 'eng', 8), t('eac3', 'eng', 6), t('ac3', 'eng', 6), t('ac3', 'ita', 6, def: true), t('eac3', 'ita', 6)];
    expect(pickAudio(w, eng, silent: noTrueHd), (own: 0, play: 1));
  });
  test('a playable pick is left to mpv', () {
    expect(pickAudio([t('ac3', 'jpn', 6, def: true), t('aac', 'eng', 2)], eng, silent: noTrueHd), (own: 1, play: 1));
  });
  test('only commentary or another language left: none (the server converts)', () {
    expect(pickAudio([t('truehd', 'eng', 8, def: true), t('ac3', 'eng', 2, title: 'Commentary'), t('ac3', 'fre', 6)], eng, silent: noTrueHd), (own: 0, play: null));
  });
  test('no track in the wanted language: the default one\'s language', () {
    expect(pickAudio([t('truehd', 'kor', 8, def: true), t('ac3', 'kor', 6), t('ac3', 'fre', 8)], eng, silent: noTrueHd), (own: 0, play: 1));
  });
  test('no audio at all', () => expect(pickAudio(const [], eng), isNull));
}
