import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hevyfin/api/jellyfin.dart';
import 'package:hevyfin/api/seerr.dart';
import 'package:hevyfin/state/app_state.dart';
import 'package:hevyfin/state/device.dart';
import 'package:hevyfin/state/downloads.dart';
import 'package:hevyfin/state/live_store.dart';
import 'package:hevyfin/ui/pages/details.dart';
import 'package:hevyfin/ui/pages/discover.dart';
import 'package:hevyfin/ui/player.dart';
import 'package:hevyfin/ui/player_controls.dart';
import 'package:hevyfin/ui/shell.dart';
import 'package:hevyfin/ui/tv_focus.dart';
import 'package:hevyfin/ui/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The pages under a TV remote: every step goes where you'd expect, and never off the line.

class FakeSeerr extends SeerrClient {
  FakeSeerr() : super('http://seerr');
  final asked = <int?>[];
  List<SeerrMedia> _page(int page) => [for (var i = 0; i < 20; i++) SeerrMedia({'id': page * 100 + i, 'mediaType': 'tv', 'name': 'Show $page-$i'})];
  @override
  Future<List<SeerrMedia>> trending({int page = 1}) async => _page(page);
  @override
  Future<List<SeerrMedia>> popularTv({int page = 1, int? genre}) async {
    if (page == 1) asked.add(genre);
    return _page(page);
  }

  @override
  Future<List<SeerrGenre>> genres(String type) async =>
      [for (final (i, g) in const ['Drama', 'Western'].indexed) SeerrGenre(i + 1, g), for (var i = 3; i < 17; i++) SeerrGenre(i, 'Genre number $i'), SeerrClient.horrorTv];
}

Map<String, dynamic> season(int n) => {'Id': 's$n', 'Name': 'Season $n', 'Type': 'Season', 'IndexNumber': n, 'SeriesId': 'show'};
Map<String, dynamic> episode(int s, int n) => {
  'Id': 's${s}e$n', 'Name': 'Title $n', 'Type': 'Episode', 'SeriesId': 'show', 'SeriesName': 'Show', 'SeasonId': 's$s', 'ParentIndexNumber': s, 'IndexNumber': n,
  'UserData': {'Played': s == 9 && n < 4},
};
const show = {'Id': 'show', 'Name': 'Show', 'Type': 'Series', 'UserData': {}};

late AppState app;

Future<void> pump(WidgetTester t, String at, {FakeSeerr? seerr, bool tv = true, Size size = const Size(960, 540)}) async {
  Device.isTv = tv;
  addTearDown(() => Device.isTv = false);
  t.view.physicalSize = size; // (a 1080p TV has 960x540)
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  app = AppState(await SharedPreferences.getInstance());
  app.client = JellyfinClient('http://jf', 'test', session: const Session('u', 'me', 't'), httpClient: MockClient((r) async {
    final q = r.url.queryParameters, p = r.url.path;
    Object body = {'Items': []};
    if (p == '/Items/show' || p == '/Users/u/Items/show') body = show;
    if (p.endsWith('/Seasons')) body = {'Items': [for (var n = 1; n <= 14; n++) season(n)]};
    if (p.endsWith('/Episodes')) {
      final s = int.parse('${q['seasonId']}'.substring(1));
      body = {'Items': [for (var n = 1; n <= 12; n++) episode(s, n)]};
    }
    if (p == '/Shows/NextUp') body = {'Items': [episode(9, 4)]};
    return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  }));
  app.seerr = seerr;
  app.seerrReady = seerr != null;
  final router = GoRouter(initialLocation: at, routes: [
    ShellRoute(
      builder: (_, _, child) => AppShell(child: child),
      routes: [
        GoRoute(path: '/discover', builder: (_, s) => DiscoverPage(tab: s.uri.queryParameters['tab'])),
        GoRoute(path: '/item/:id', builder: (_, s) => DetailsPage(id: s.pathParameters['id']!)),
      ],
    ),
  ]);
  await t.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider(create: (_) => LiveStore(app)),
        ChangeNotifierProvider(create: (_) => Downloads(app)),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await settle(t, 20);
}

Future<void> settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> press(WidgetTester t, LogicalKeyboardKey k, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await t.sendKeyEvent(k);
    await settle(t);
  }
}

const left = LogicalKeyboardKey.arrowLeft, right = LogicalKeyboardKey.arrowRight;
const up = LogicalKeyboardKey.arrowUp, down = LogicalKeyboardKey.arrowDown, ok = LogicalKeyboardKey.select;

/// The pill the remote is on.
String? pill() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<Pill>()?.label;
String? node() => FocusManager.instance.primaryFocus?.debugLabel;

class FakePlayer extends Fake implements Player {
  @override
  PlayerState state = const PlayerState(playing: true, duration: Duration(minutes: 40), position: Duration(minutes: 5), buffering: false);
  final _playing = StreamController<bool>.broadcast();
  final did = <String>[];
  @override
  late final PlayerStream stream = PlayerStream(
    const Stream.empty(), _playing.stream, const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(),
    const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(),
    const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(),
    const Stream.empty(), const Stream.empty(), const Stream.empty(), const Stream.empty(),
  );
  @override
  Future<void> playOrPause() async {
    did.add('playOrPause');
    state = state.copyWith(playing: !state.playing);
    _playing.add(state.playing);
  }

  @override
  Future<void> seek(Duration to) async => did.add('seek ${to.inSeconds}');
}

void main() {
  testWidgets('New & Popular: right walks the tabs and the genres without leaving the line', (t) async {
    final seerr = FakeSeerr();
    await pump(t, '/discover?tab=shows', seerr: seerr);
    expect(t.widgetList<Pill>(find.byType(Pill)).map((p) => p.label), containsAll(['All', 'Horror', 'Western']));
    // Put the remote on "All" and walk right: the line's end is where it stops.
    final start = find.widgetWithText(Pill, 'All');
    Focus.of(t.element(find.descendant(of: start, matching: find.text('All')))).requestFocus();
    await settle(t);
    final y = t.getCenter(start).dy;
    final walked = <String>[];
    for (var i = 0; i < 20; i++) {
      await press(t, right);
      walked.add(pill()!);
      expect((t.getCenter(find.widgetWithText(Pill, pill()!)).dy - y).abs(), lessThan(20), reason: 'left the line at ${pill()}');
    }
    expect(walked.toSet().length, greaterThan(2));
    // Down to the line Horror is on, along it, and OK asks for it.
    final horror = find.widgetWithText(Pill, 'Horror');
    double off() => t.getCenter(find.widgetWithText(Pill, pill()!)).dy - t.getCenter(horror).dy;
    for (var i = 0; i < 12 && off().abs() > 20; i++) {
      await press(t, down);
    }
    for (var i = 0; i < 12 && pill() != 'Horror'; i++) {
      await press(t, t.getCenter(find.widgetWithText(Pill, pill()!)).dx < t.getCenter(horror).dx ? right : left);
    }
    expect(pill(), 'Horror');
    await press(t, ok);
    expect(seerr.asked.last, SeerrClient.horrorTv.id);
    expect(pill(), 'Horror'); // and the remote stays there
  });

  testWidgets('New & Popular fits a phone and a computer', (t) async {
    for (final size in const [Size(390, 844), Size(820, 1180), Size(1440, 900)]) {
      await pump(t, '/discover?tab=shows', seerr: FakeSeerr(), tv: false, size: size);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Drama'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    }
  });

  testWidgets('seasons: up lands on the one showing, right picks the next ones, down opens on its episode', (t) async {
    await pump(t, '/item/show');
    for (var i = 0; i < 8 && !(node() ?? '').startsWith('episode'); i++) {
      await press(t, down);
    }
    expect(node(), 'episode 4'); // the next one to watch, in season 9
    await press(t, up);
    expect(pill(), 'Season 9');
    await press(t, right);
    expect(pill(), 'Season 10');
    await press(t, right, 6);
    expect(pill(), 'Season 14'); // the last: stays there
    await press(t, left, 4);
    expect(pill(), 'Season 10');
    await press(t, down);
    expect(node(), 'episode 1');
    await press(t, right, 3);
    expect(node(), 'episode 4');
    await press(t, up);
    expect(pill(), 'Season 10');
    await press(t, down);
    expect(node(), 'episode 4'); // back where the row was
  });

  testWidgets('a long row scrolls on to items that are not built yet, then stops', (t) async {
    Device.isTv = true;
    addTearDown(() => Device.isTv = false);
    t.view.physicalSize = const Size(1000, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TvArea(
          child: Column(children: [
            for (final row in ['a', 'b'])
              SizedBox(
                height: 80,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (var i = 0; i < 30; i++)
                    Padding(padding: const EdgeInsets.only(right: 400), child: Pill(label: '$row$i', selected: false, onTap: () {})),
                ]),
              ),
          ]),
        ),
      ),
    ));
    await settle(t);
    expect(pill(), 'a0');
    await press(t, down);
    for (var i = 1; i < 30; i++) {
      await press(t, right);
      expect(pill(), 'b$i');
    }
    await press(t, right);
    expect(pill(), 'b29');
  });

  testWidgets('player: once the buttons have faded, OK pauses, whatever button had the remote', (t) async {
    Device.isTv = true;
    addTearDown(() => Device.isTv = false);
    final player = FakePlayer();
    var opened = 0;
    final key = GlobalKey<PlayerControlsState>();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PlayerControls(key: key, player: player, title: 'A film', onBack: () {}, onTracks: () => opened++, tv: true),
      ),
    ));
    await settle(t);
    await press(t, up); // onto the buttons
    final button = FocusManager.instance.primaryFocus!;
    expect(node(), 'first-action');
    await press(t, ok);
    expect(opened, 1);
    // They fade while the remote is still on one (as after a menu closed).
    key.currentState!.hide();
    await settle(t);
    button.requestFocus();
    await settle(t);
    await press(t, ok);
    expect(opened, 1);
    expect(player.did, ['playOrPause']);
    expect(node(), 'player-keys');
    await press(t, right);
    expect(player.did.last, startsWith('seek'));
  });

  testWidgets('subtitle menu: opens on what is on, columns keep their place, OK picks and closes', (t) async {
    Device.isTv = true;
    addTearDown(() => Device.isTv = false);
    final picked = <String>[];
    final subs = ['Off', for (var i = 1; i < 25; i++) 'Subtitle $i'];
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            autofocus: true,
            onPressed: () => showGeneralDialog<void>(
              context: context,
              pageBuilder: (_, _, _) => TvTrackColumns(
                audio: [(label: 'English', on: true, pick: () => picked.add('English')), (label: 'Japanese', on: false, pick: () => picked.add('Japanese'))],
                subtitles: [for (final s in subs) (label: s, on: s == 'Subtitle 18', pick: () => picked.add(s))],
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await press(t, ok);
    expect(find.byType(TvTrackColumns), findsOneWidget);
    expect(find.text('Subtitle 18').hitTestable(), findsOneWidget); // far down the list, and on screen
    await press(t, down);
    await press(t, left);
    await press(t, down, 5); // two audio tracks: stops at the last
    await press(t, right);
    await press(t, ok);
    expect(picked, ['Subtitle 19']);
    expect(find.byType(TvTrackColumns), findsNothing);
    await press(t, ok);
    await press(t, left);
    await press(t, down);
    await press(t, ok);
    expect(picked.last, 'Japanese');
  });

  testWidgets('a picker opens on the current choice and closes on OK', (t) async {
    Device.isTv = true;
    addTearDown(() => Device.isTv = false);
    int? got;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(autofocus: true, onPressed: () async => got = await showBlurPicker(context, ['One', 'Two', 'Three'], selected: 1), child: const Text('open')),
        ),
      ),
    ));
    await press(t, ok);
    await press(t, down);
    await press(t, ok);
    expect(got, 2);
  });
}
