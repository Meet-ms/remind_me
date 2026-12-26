import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/models/activity.dart';
import 'package:remind_me/models/tracked_session.dart';
import 'package:remind_me/services/tracking_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _t0 = DateTime(2026, 12, 26, 7);
const _request = TrackingRequest(
  kind: ActivityKind.drive,
  reminderId: 'r',
  title: 'Drive to work',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ActivityPromptStore', () {
    final store = ActivityPromptStore();

    test('remembers when each reminder last offered', () async {
      expect(await store.load(), isEmpty);
      await store.record(['a', 'b'], _t0, existing: {'a', 'b'});
      final later = _t0.add(const Duration(hours: 1));
      await store.record(['b'], later, existing: {'a', 'b'});
      expect(await store.load(), {'a': _t0, 'b': later});
    });

    test('forgets deleted reminders', () async {
      await store.record(['a', 'b'], _t0, existing: {'a', 'b'});
      await store.record([], _t0, existing: {'b'});
      expect((await store.load()).keys, ['b']);
    });

    test('damaged data reads as empty', () async {
      SharedPreferences.setMockInitialValues({
        'activity_prompts_v1': '[not a map',
      });
      expect(await store.load(), isEmpty);
      SharedPreferences.setMockInitialValues({
        'activity_prompts_v1': '{"a": "yesterday", "b": 0}',
      });
      expect((await store.load()).keys, ['b']);
    });
  });

  group('TrackingRequestStore', () {
    final store = TrackingRequestStore();

    test('hands a request over once', () async {
      await store.save(_request, _t0);
      expect(await store.hasPending(_t0), isTrue);
      final taken = await store.take(_t0.add(const Duration(seconds: 5)));
      expect(taken?.title, 'Drive to work');
      expect(await store.take(_t0), isNull);
      expect(await store.hasPending(_t0), isFalse);
    });

    test('drops a request that waited too long', () async {
      await store.save(_request, _t0);
      final late = _t0.add(
        TrackingRequestStore.maxAge + const Duration(seconds: 1),
      );
      expect(await store.hasPending(late), isFalse);
      expect(await store.take(late), isNull);
      // And it is gone.
      expect(await store.hasPending(_t0), isFalse);
    });

    test('damaged data is dropped', () async {
      SharedPreferences.setMockInitialValues({'tracking_request_v1': 'junk'});
      expect(await store.hasPending(_t0), isFalse);
      expect(await store.take(_t0), isNull);
    });
  });
}
