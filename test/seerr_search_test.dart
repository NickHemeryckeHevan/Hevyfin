import 'package:flutter_test/flutter_test.dart';
import 'package:hevyfin/api/seerr.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('a search with an apostrophe or ! reaches Seerr encoded (it refuses them bare)', () async {
    final asked = <String>[];
    final s = http.runWithClient(() => SeerrClient('http://seerr'), () => MockClient((r) async {
      asked.add('${r.url}');
      return http.Response('{"results": []}', 200);
    }));
    await s.search("What's up (now)!");
    expect(asked.single, contains('query=What%27s%20up%20%28now%29%21'));
  });
}
