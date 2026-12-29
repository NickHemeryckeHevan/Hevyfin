import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hevyfin/api/jellyfin.dart';
import 'package:hevyfin/state/app_state.dart';
import 'package:hevyfin/state/device.dart';
import 'package:hevyfin/ui/pages/collection.dart';
import 'package:hevyfin/ui/pages/search.dart';
import 'package:hevyfin/ui/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A collection of two arcs (30 and 20 episodes, the first two watched), its page with a row of episodes per arc.
final episodes = {
  for (var n = 1; n <= 50; n++)
    'e$n': {
      'Id': 'e$n', 'Name': 'Title $n', 'Type': 'Episode', 'SeriesId': 'harbor', 'SeriesName': 'Star Harbor', 'SeasonId': 's1', 'ParentIndexNumber': 1, 'IndexNumber': n,
      'RunTimeTicks': 24 * 60 * 10000000, 'UserData': {'Played': n <= 2},
    },
};
Map<String, dynamic> arc(String title, int a, int b) => {
  'arc': true, 'show': 'Star Harbor', 'kind': 'cut', 'mini': true, 'series': 'harbor', 'season': 1, 'title': title, 'group': 'Star Harbor', 'code': 'Episodes $a–$b',
  'ids': [for (var n = a; n <= b; n++) 'e$n'],
};
final box = {
  'Id': 'box', 'Name': 'Star Harbor', 'Type': 'BoxSet', 'Tags': ['franchise'],
  'ProviderIds': {
    'HevyfinStory': jsonEncode([arc('The Tide Arc', 1, 30), arc('The Siege Arc', 31, 50)]),
  },
};
const page = {
  'sections': [
    {'type': 'groups', 'style': 'episodes', 'title': 'Arc by arc'},
  ],
};
const harbor = {'Id': 'harbor', 'Name': 'Star Harbor', 'Type': 'Series'};

Future<List<String>> pump(WidgetTester t, Widget shown) async {
  t.view.physicalSize = const Size(1280, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final app = AppState(await SharedPreferences.getInstance());
  app.client = JellyfinClient('http://jf', 'test', session: const Session('u', 'me', 't'), httpClient: MockClient((r) async {
    final q = r.url.queryParameters, ids = q['ids']?.split(',');
    final items = ids != null
        ? [for (final i in ids) ?episodes[i]]
        : q['parentId'] != null
        ? [harbor]
        : [if ('${q['includeItemTypes']}'.contains('Series')) harbor, if ('${q['includeItemTypes']}'.contains('BoxSet')) box];
    return http.Response(jsonEncode(r.url.path == '/Items/box' ? box : {'Items': items}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  }));
  final went = <String>[];
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => Scaffold(body: shown)),
    GoRoute(path: '/:rest(.*)', builder: (_, s) {
      went.add('${s.uri}');
      return const SizedBox();
    }),
  ]);
  await t.pumpWidget(ChangeNotifierProvider.value(value: app, child: MaterialApp.router(routerConfig: router)));
  for (var i = 0; i < 20; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  return went;
}

LandscapeCard? focusedCard() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<LandscapeCard>();

void main() {
  testWidgets('each arc is a row of its episodes, and one plays on along the collection', (t) async {
    final went = await pump(t, UniverseView(Item(box), page));
    expect(find.text('The Tide Arc'), findsOneWidget);
    expect(find.text('2 of 30 watched'), findsOneWidget);
    expect(find.text('Title 3'), findsOneWidget); // opens on the one to watch next
    expect(find.text('Title 30'), findsNothing); // only what's in view is built
    await t.ensureVisible(find.text('Title 3'));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Title 3'));
    await t.pump(const Duration(milliseconds: 400));
    expect(went.last, '/play/e3?in=box');
  });

  testWidgets('TV: down goes from arc to arc, right along its episodes', (t) async {
    Device.isTv = true;
    addTearDown(() => Device.isTv = false);
    await pump(t, UniverseView(Item(box), page));
    Future<void> press(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
    }

    for (var i = 0; i < 6 && focusedCard() == null; i++) {
      await press(LogicalKeyboardKey.arrowDown);
    }
    final first = focusedCard()!.item.indexNumber!;
    expect(first, lessThanOrEqualTo(30));
    await press(LogicalKeyboardKey.arrowRight);
    expect(focusedCard()!.item.indexNumber, first + 1);
    await press(LogicalKeyboardKey.arrowDown);
    expect(focusedCard()!.item.indexNumber, greaterThan(30));
    await press(LogicalKeyboardKey.arrowUp);
    expect(focusedCard()!.item.indexNumber, lessThanOrEqualTo(30));
  });

  testWidgets('search shows the arcs instead of the show', (t) async {
    final went = await pump(t, const SearchPage(query: 'harbor'));
    expect(find.byType(ArcCard), findsNWidgets(2));
    expect(find.byType(PosterCard), findsNothing);
    await t.tap(find.byType(ArcCard).last);
    await t.pump(const Duration(milliseconds: 400));
    expect(went.last, '/item/e31?in=box');
  });
}
