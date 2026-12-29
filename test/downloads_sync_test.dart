import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hevyfin/api/jellyfin.dart';
import 'package:hevyfin/state/app_state.dart';
import 'package:hevyfin/state/downloads.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Watching a download offline: told to the server once, to the right person, and one that was
/// watched to the end starts over.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('offline viewing reaches the server once', () async {
    final dir = await Directory.systemTemp.createTemp('hevyfin-dl');
    addTearDown(() => dir.delete(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    SharedPreferences.setMockInitialValues({});
    final app = AppState(await SharedPreferences.getInstance());
    final sent = <(String, Map)>[];
    JellyfinClient client(String user) => JellyfinClient('http://jf', 'd', session: Session(user, user, 't'), httpClient: MockClient((r) async {
      if (r.url.path.endsWith('/UserData')) sent.add((r.url.queryParameters['userId']!, jsonDecode(r.body) as Map));
      return http.Response('{}', 200);
    }));
    app
      ..client = client('ann')
      ..offline = true;
    final dl = Downloads(app);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    dl.items.add(Download(id: 'x', name: 'Film', type: 'Movie', quality: DlQuality.original, added: DateTime.now(), status: 'done'));

    await dl.saveResume('x', const Duration(minutes: 10));
    expect(sent, isEmpty); // offline
    // Someone else signs in here: it isn't theirs to report.
    app
      ..client = client('ben')
      ..offline = false;
    await dl.syncProgress();
    expect(sent, isEmpty);
    app.client = client('ann');
    await dl.syncProgress();
    expect(sent.single.$1, 'ann');
    expect(sent.single.$2['PlaybackPositionTicks'], 6000000000);
    await dl.syncProgress();
    expect(sent, hasLength(1)); // not again: she may have watched on elsewhere

    await dl.saveResume('x', Duration.zero, watched: true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sent.last.$2, {'PlaybackPositionTicks': 0, 'Played': true});
    final kept = Download.fromJson(jsonDecode(jsonEncode(dl.items.single.toJson())) as Map);
    expect((kept.resume, kept.watched, kept.unsent, kept.user), (Duration.zero, true, false, 'ann'));
  });
}
