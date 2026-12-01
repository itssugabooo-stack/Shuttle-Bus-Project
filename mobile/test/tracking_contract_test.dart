import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tram_tracking_mobile/services/auth_service.dart';
import 'package:tram_tracking_mobile/services/comparison_service.dart';
import 'package:tram_tracking_mobile/services/trip_service.dart';

Position fix({double speed = 2}) => Position(
  latitude: 14.1,
  longitude: 100.2,
  timestamp: DateTime.utc(2026, 12, 1),
  accuracy: 2,
  altitude: 0,
  altitudeAccuracy: 1,
  heading: 90,
  headingAccuracy: 1,
  speed: speed,
  speedAccuracy: 1,
);

void main() {
  setUp(() {
    AuthService.token = 'unit-test-token';
    AuthService.sourceId = 'unit-test-source';
    AuthService.vehicleId = 'unit-test-vehicle';
    TripService.activeTripId = 'unit-test-trip';
  });
  tearDown(() {
    AuthService.logout();
    TripService.activeTripId = null;
  });

  test('login uses backend identity and sends entered credentials', () async {
    await http.runWithClient(
      () => AuthService.login(sourceId: ' source ', secret: 'secret'),
      () => MockClient((request) async {
        expect(request.url.path, '/api/auth/vehicle/login');
        expect(jsonDecode(request.body), {
          'sourceId': 'source',
          'secret': 'secret',
        });
        return http.Response(
          jsonEncode({
            'token': 'server-token',
            'sourceId': 'server-source',
            'vehicleId': 'server-vehicle',
          }),
          200,
        );
      }),
    );
    expect(AuthService.isLoggedIn, isTrue);
    expect(AuthService.vehicleId, 'server-vehicle');
    expect(AuthService.sourceId, 'server-source');
  });

  for (final field in ['token', 'sourceId', 'vehicleId']) {
    test(
      'invalid $field rejects login and clears the previous session',
      () async {
        await http.runWithClient(
          () async {
            await expectLater(
              AuthService.login(sourceId: 'source', secret: 'secret'),
              throwsA(predicate((e) => e.toString().contains(field))),
            );
          },
          () => MockClient(
            (_) async => http.Response(
              jsonEncode({
                'token': 'token',
                'sourceId': 'source',
                'vehicleId': 'vehicle',
                field: '  ',
              }),
              200,
            ),
          ),
        );
        expect(AuthService.isLoggedIn, isFalse);
        expect(AuthService.vehicleId, isNull);
      },
    );
  }

  test(
    'comparison uses session vehicle, live fix, km/h and throttles uploads',
    () async {
      var now = DateTime.utc(2026, 12, 1);
      final service = ComparisonService(now: () => now);
      var requests = 0;
      await http.runWithClient(
        () async {
          expect(await service.send(fix()), isTrue);
          expect(await service.send(fix()), isFalse);
          now = now.add(const Duration(seconds: 10));
          expect(await service.send(fix()), isTrue);
          await service.pauseAndDrain();
          now = now.add(const Duration(seconds: 10));
          expect(await service.send(fix()), isFalse);
        },
        () => MockClient((request) async {
          requests++;
          expect(request.url.path, '/api/comparison/readings');
          expect(request.headers['authorization'], 'Bearer unit-test-token');
          expect(jsonDecode(request.body), {
            'vehicleId': 'unit-test-vehicle',
            'source': 'MOBILE',
            'latitude': 14.1,
            'longitude': 100.2,
            'speed': 7.2,
            'timestamp': '2026-12-01T00:00:00.000Z',
          });
          return http.Response('{}', 201);
        }),
      );
      expect(requests, 2);
    },
  );

  test('comparison refuses unauthenticated or tripless uploads', () async {
    final service = ComparisonService();
    TripService.activeTripId = null;
    await expectLater(service.send(fix()), throwsException);
    TripService.activeTripId = 'trip';
    AuthService.logout();
    await expectLater(service.send(fix()), throwsException);
  });

  test(
    'pending upload drains before trip end and cannot queue another fix',
    () async {
      final response = Completer<http.Response>();
      final service = ComparisonService();
      var drained = false;
      await http.runWithClient(() async {
        final sending = service.send(fix());
        final drain = service.pauseAndDrain().then((_) => drained = true);
        await Future<void>.delayed(Duration.zero);
        expect(drained, isFalse);
        expect(await service.send(fix()), isFalse);
        response.complete(http.Response('{}', 201));
        await sending;
        await drain;
        expect(drained, isTrue);
      }, () => MockClient((_) => response.future));
    },
  );

  test(
    'failed comparison recovers on a later fix without replaying old data',
    () async {
      var now = DateTime.utc(2026, 12, 1);
      final service = ComparisonService(now: () => now);
      var requests = 0;
      await http.runWithClient(
        () async {
          await expectLater(service.send(fix()), throwsException);
          now = now.add(const Duration(seconds: 10));
          expect(await service.send(fix()), isTrue);
        },
        () => MockClient((_) async {
          if (++requests == 1) throw http.ClientException('offline');
          return http.Response('{}', 201);
        }),
      );
      expect(requests, 2);
    },
  );

  test(
    'trip conflict resumes backend trip; failed end retains its identity',
    () async {
      await http.runWithClient(
        () async {
          final trip = await TripService.startTrip(routeId: 'route');
          expect(trip['id'], 'existing-trip');
          await expectLater(TripService.endTrip(), throwsException);
          expect(TripService.activeTripId, 'existing-trip');
        },
        () => MockClient((request) async {
          expect(request.headers['authorization'], 'Bearer unit-test-token');
          if (request.url.path.endsWith('/start')) {
            expect(jsonDecode(request.body), {'routeId': 'route'});
            return http.Response(
              '{"trip":{"id":"existing-trip","routeId":"route"}}',
              409,
            );
          }
          return http.Response('{"error":"Unavailable"}', 503);
        }),
      );
    },
  );

  test('successful end clears active trip', () async {
    await http.runWithClient(
      () => TripService.endTrip(),
      () =>
          MockClient((_) async => http.Response('{"status":"completed"}', 200)),
    );
    expect(TripService.activeTripId, isNull);
  });
}
