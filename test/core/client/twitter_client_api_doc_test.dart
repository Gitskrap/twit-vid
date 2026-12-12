import 'package:flutter_test/flutter_test.dart';
import 'package:xflow/core/client/twitter_client.dart';

void main() {
  group('TwitterClient API document parity', () {
    test('uses the primary SearchTimeline operation before legacy fallbacks', () {
      expect(
        TwitterClient.graphqlSearchTimelineUriPath,
        '/graphql/BYppgupFFS2yqVmmRNjlsw/SearchTimeline',
      );
    });
  });
}
