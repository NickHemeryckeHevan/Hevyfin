import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hevyfin/api/jellyfin.dart';
import 'package:hevyfin/state/app_state.dart';
import 'package:hevyfin/state/live.dart' show Timeline;
import 'package:hevyfin/state/live_store.dart';
import 'package:hevyfin/ui/pages/profiles.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Two people on one device: a PIN holds against Back, and nothing of one shows for the other.
Future<AppState> load({bool pin = true}) async {
  SharedPreferences.setMockInitialValues({
    'server': 'http://127.0.0.1:1', 'userId': 'a', 'userName': 'Ann', 'token': 'ta',
    'profiles': jsonEncode([
      {'id': 'a', 'name': 'Ann', 'token': 'ta'},
      {'id': 'b', 'name': 'Ben', 'token': 'tb'},
    ]),
  });
  final app = AppState(await SharedPreferences.getInstance());
  app.profiles = [
    Profile('a', 'Ann', 'ta', pin: pin ? Profile.hashPin('a', '1234') : null),
    const Profile('b', 'Ben', 'tb'),
  ];
  app.client = JellyfinClient('http://127.0.0.1:1', 'd', session: const Session('a', 'Ann', 'ta'));
  app.choosing = true;
  return app;
}

void main() {
  for (final pin in [true, false]) {
    testWidgets('Back on "Who\'s watching?" ${pin ? 'does not get past a PIN' : 'goes on as before without one'}', (t) async {
      final app = await load(pin: pin);
      await t.pumpWidget(ChangeNotifierProvider.value(value: app, child: const MaterialApp(home: ProfilesPage())));
      await t.pump(const Duration(seconds: 1));
      await t.binding.handlePopRoute();
      await t.pump(const Duration(seconds: 1));
      expect(app.choosing, pin);
    });
  }

  test('marathons stay with whoever planned them', () async {
    final app = await load();
    final json = jsonEncode([
      {'id': 'm', 'name': 'Night', 'start': DateTime.now().millisecondsSinceEpoch, 'movies': <String>[], 'breaks': <int>[],
        'show': Timeline('m', 'Night', DateTime.now(), const []).toJson()},
    ]);
    await app.prefs.setString('live.marathons.a', json);
    final live = LiveStore(app);
    expect(live.marathons, hasLength(1));
    app.client = JellyfinClient('http://127.0.0.1:1', 'd', session: const Session('b', 'Ben', 'tb'));
    app.notifyListeners();
    expect(live.marathons, isEmpty);
    expect(app.prefs.getString('live.marathons.b'), isNull);
  });
}
