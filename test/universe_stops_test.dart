import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hevyfin/api/jellyfin.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> raw(String id, {String type = 'Movie', String? date, String? series, String? season, int? s, int? e, bool played = false}) => {
  'Id': id,
  'Name': id,
  'Type': type,
  'PremiereDate': ?date,
  'SeriesId': ?series,
  'SeasonId': ?season,
  'ParentIndexNumber': ?s,
  'IndexNumber': ?e,
  'RunTimeTicks': 45 * 60 * 10000000,
  'UserData': {'Played': played},
};

void main() {
  // A film, a show's season 1 (two episodes), a one-episode cut of another show, a film.
  final films = [
    raw('first-film', date: '2008-05-02', played: true),
    raw('hero', type: 'Series', date: '2015-04-10'),
    raw('sideshow', type: 'Series', date: '2013-09-24'),
    raw('sequel', date: '2015-05-01'),
  ];
  final episodes = [
    raw('dd1', type: 'Episode', series: 'hero', season: 'dd-s1', s: 1, e: 1),
    raw('dd2', type: 'Episode', series: 'hero', season: 'dd-s1', s: 1, e: 2),
    raw('side16', type: 'Episode', series: 'sideshow', season: 'side-s1', s: 1, e: 16),
  ];
  final seasons = [raw('dd-s1', type: 'Season', series: 'hero'), raw('side-s1', type: 'Season', series: 'sideshow')];
  final story = [
    {'kind': 'movie', 'ids': ['first-film'], 'title': 'first-film', 'date': '2008-05-02', 'group': 'Phase One'},
    {'kind': 'season', 'ids': ['dd1', 'dd2'], 'series': 'hero', 'season': 1, 'title': 'hero', 'code': 'Season 1', 'date': '2015-04-10', 'group': 'TV'},
    {'kind': 'cut', 'ids': ['side16'], 'series': 'sideshow', 'season': 1, 'title': 'Side Story: The Turn', 'code': 'S1 · E16', 'date': '2014-04-08', 'group': 'TV', 'art': {'id': 'side16', 'tag': 't1'}},
    {'kind': 'movie', 'ids': ['sequel'], 'title': 'sequel', 'date': '2015-05-01', 'group': 'Phase Two'},
  ];
  final box = {...raw('saga', type: 'BoxSet'), 'Name': 'Example Saga', 'ProviderIds': {'HevyfinStory': jsonEncode(story)}};

  JellyfinClient client({bool withStory = true}) {
    final all = {for (final i in [...films, ...episodes, ...seasons]) i['Id']: i};
    final mock = MockClient((r) async {
      final q = r.url.queryParameters;
      Object? body;
      if (r.url.path == '/Items/saga') {
        body = withStory ? box : raw('saga', type: 'BoxSet');
      } else if (r.url.path == '/Items' && q['parentId'] == 'saga') {
        body = {'Items': films};
      } else if (r.url.path == '/Items' && q['ids'] != null) {
        body = {'Items': [for (final id in q['ids']!.split(',')) ?all[id]]};
      } else if (r.url.path == '/Shows/sideshow/Episodes') {
        body = {'Items': [episodes[2], raw('side17', type: 'Episode', series: 'sideshow', s: 1, e: 17)]};
      } else {
        body = {'Items': []};
      }
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
    });
    return JellyfinClient('http://jf', 'test', session: const Session('u', 'me', 't'), httpClient: mock);
  }

  List<Item> items(List<Map<String, dynamic>> l) => [for (final m in l) Item(m)];

  test('story order follows the job\'s list: seasons and cuts are their own stops', () async {
    final stops = await client().universeStops(Item(box), items(films), story: true);
    expect(stops.map((s) => s.title), ['first-film', 'hero', 'Side Story: The Turn', 'sequel']);
    expect(stops[1].parts.map((p) => p.id), ['dd1', 'dd2']);
    expect(stops[1].season?.id, 'dd-s1');
    expect(stops[1].code, 'Season 1');
    expect(stops[2].season, isNull);
    expect(stops[2].route, '/item/side-s1?in=saga');
    expect(stops[2].art?.id, 'side16'); // a cut's own poster, kept on its first episode
    expect(client().stopPoster(stops[2]), contains('/Items/side16/Images/Box'));
    expect(stops[1].art, isNull);
    expect(stops.first.played, isTrue);
    expect(stops[1].played, isFalse);
  });

  test('release order sorts the stops by date', () async {
    final stops = await client().universeStops(Item(box), items(films));
    expect(stops.map((s) => s.title), ['first-film', 'Side Story: The Turn', 'hero', 'sequel']);
  });

  test('without the job\'s list every title is a stop', () async {
    final stops = await client(withStory: false).universeStops(Item(raw('saga', type: 'BoxSet')), items(films), story: true);
    expect(stops.map((s) => s.item.id), ['first-film', 'hero', 'sideshow', 'sequel']);
    expect(stops.every((s) => !s.isPart), isTrue);
  });

  test('from the universe, what plays next follows its path', () async {
    final c = client();
    Future<String?> next(Map<String, dynamic> m) async => (await c.nextInUniverse('saga', Item(m), story: true))?.id;
    expect(await next(films[0]), 'dd1'); // a film into the next stop, a season: its first episode
    expect(await next(episodes[0]), 'dd2'); // on through the season
    expect(await next(episodes[1]), 'side16'); // the season's end: into the cut
    expect(await next(episodes[2]), 'sequel'); // the cut's end: not the show's E17, the next film
    expect(await next(films[3]), isNull); // the last stop
    expect(await next(raw('side17', type: 'Episode', series: 'sideshow', s: 1, e: 17)), isNull); // off the path
  });

  test('an anime by arcs: hundreds of episodes in batches, and each arc opens as its own', () async {
    // Two arcs in one season (as long anime have), the second running on into the next season.
    final eps = [for (var n = 1; n <= 297; n++) raw('e$n', type: 'Episode', series: 'harbor', season: n <= 35 ? 'n-s1' : 'n-s2', s: n <= 35 ? 1 : 2, e: n)];
    final all = {
      for (final i in [...eps, raw('n-s1', type: 'Season', series: 'harbor'), raw('n-s2', type: 'Season', series: 'harbor'), raw('harbor', type: 'Series')]) i['Id']: i,
    };
    Map<String, dynamic> arc(String title, int a, int b) =>
        {'kind': 'cut', 'ids': [for (var n = a; n <= b; n++) 'e$n'], 'series': 'harbor', 'season': 1, 'title': title, 'code': 'Episodes $a–$b', 'mini': true, 'group': 'Star Harbor'};
    final box = {
      ...raw('arcs', type: 'BoxSet'),
      'ProviderIds': {'HevyfinStory': jsonEncode([arc('The Tide Arc', 1, 19), arc('Ōkami Trials', 20, 297)])},
    };
    final asked = <int>[];
    final c = JellyfinClient('http://jf', 'test', session: const Session('u', 'me', 't'), httpClient: MockClient((r) async {
      final ids = r.url.queryParameters['ids']?.split(',');
      if (ids != null) asked.add(ids.length);
      final Object? body = r.url.path == '/Items/arcs'
          ? box
          : r.url.path.startsWith('/Items/')
          ? all[r.url.pathSegments.last]
          : {'Items': ids == null ? [raw('harbor', type: 'Series')] : [for (final id in ids) ?all[id]]};
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    final stops = await c.universeStops(Item(box), [Item(raw('harbor', type: 'Series'))], story: true);
    expect(stops.map((s) => s.parts.length), [19, 278]);
    expect(asked.every((n) => n <= 100), isTrue);
    expect(stops.map((s) => s.route), ['/item/e1?in=arcs', '/item/e20?in=arcs']);
    final opened = await c.onPath(Item(all['e20']!), 'arcs');
    expect(opened?.miniStop?.title, 'Ōkami Trials');
    expect(await c.onPath(Item(all['e21']!), 'arcs'), isNull); // not an arc's first: opens as usual
    expect((await c.nextInUniverse('arcs', Item(all['e19']!), story: true))?.id, 'e20'); // one arc into the next
  });

  test('search finds arcs by show, chapter or name, in the show\'s place', () async {
    Map<String, dynamic> arc(String show, String title, String first, {String? group}) => {
      'arc': true, 'kind': 'cut', 'mini': true, 'ids': [first, '${first}b'], 'series': 'id-$show', 'show': show, 'title': title, 'group': group ?? show,
      'code': 'Episodes 1–2', 'art': {'id': first, 'tag': 't'},
    };
    Map<String, dynamic> collection(String id, List<Map> stops) => {
      ...raw(id, type: 'BoxSet'),
      'Tags': ['franchise'],
      'ProviderIds': {'HevyfinStory': jsonEncode(stops)},
    };
    final c = JellyfinClient('http://jf', 'test', session: const Session('u', 'me', 't'), httpClient: MockClient((r) async => http.Response(jsonEncode({
      'Items': [
        collection('harborbox', [arc('Star Harbor', 'Ōkami Trials', 'n20'), arc('Star Harbor Voyages', "Storm's Assault", 's152')]),
        collection('bladesbox', [arc('Night Blades', 'The Long Frost', 'b367', group: 'Thousand-Year Winter')]),
        collection('saga', story), // no arcs: its shows stay in the results
      ],
    }), 200, headers: {'content-type': 'application/json; charset=utf-8'})));
    Future<List<String>> titles(String q) async => [for (final a in (await c.searchArcs(q)).arcs) a.title];
    expect(await titles('harbor'), ['Ōkami Trials', "Storm's Assault"]);
    expect(await titles('Star Harbor Voyages'), ["Storm's Assault"]);
    expect(await titles('okami'), ['Ōkami Trials']);
    expect(await titles('storms assault'), ["Storm's Assault"]);
    expect(await titles('thousand year winter'), ['The Long Frost']);
    expect(await titles('part two'), isEmpty);
    expect(await titles(' - '), isEmpty);
    final found = await c.searchArcs('blades');
    expect(found.arcs.single.route, '/item/b367?in=bladesbox');
    expect(c.stopPoster(found.arcs.single), contains('/Items/b367/Images/Box'));
    expect(found.shows, {'id-Star Harbor', 'id-Star Harbor Voyages', 'id-Night Blades'});
  });
}
