import '../host.dart';

/// An audio track as the pick below needs it, from Jellyfin's streams or from mpv's track list.
typedef AudioOption = ({String? codec, String? language, String? title, int channels, bool isDefault});

/// The mpv in the Android apps (media_kit's default build) has no Dolby TrueHD decoder: such a track plays as
/// silence. The other systems' mpv has one.
bool cantDecode(String? codec) => Host.isAndroid && const {'truehd', 'mlp'}.contains(codec?.toLowerCase());

final _extra = RegExp(r'commentary|descripti|described|isolated', caseSensitive: false);

/// [own] is the track mpv takes by itself: the default one in the wanted language, else that language's first, else the
/// file's default. [play] is the one to play: the same, or when it would be silent the fullest other track in its
/// language (never a commentary or audio description); null when there is none. Both are places in [tracks].
({int own, int? play})? pickAudio(List<AudioOption> tracks, bool Function(String?) wanted, {bool Function(String?) silent = cantDecode}) {
  if (tracks.isEmpty) return null;
  final all = [for (var i = 0; i < tracks.length; i++) i];
  final mine = all.where((i) => wanted(tracks[i].language)).toList();
  final from = mine.isEmpty ? all : mine;
  final own = from.where((i) => tracks[i].isDefault).firstOrNull ?? from.first;
  if (!silent(tracks[own].codec)) return (own: own, play: own);
  int? best;
  for (final i in all) {
    final t = tracks[i];
    if (silent(t.codec) || _extra.hasMatch(t.title ?? '')) continue;
    if (mine.isEmpty ? t.language != tracks[own].language : !wanted(t.language)) continue;
    if (best == null || t.channels > tracks[best].channels) best = i;
  }
  return (own: own, play: best);
}
