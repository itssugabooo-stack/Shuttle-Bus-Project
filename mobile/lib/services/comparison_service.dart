import 'dart:async';
import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import 'auth_service.dart';
import 'backend_http.dart';
import 'trip_service.dart';

/// Uses the trip screen's GPS fixes; owns no GPS stream or retry timer.
class ComparisonService {
  // Preserve pending-upload bookkeeping across leaving/resuming the trip screen.
  static final shared = ComparisonService();

  ComparisonService({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  DateTime? _lastAttempt;
  Future<void>? _inFlight;
  bool _paused = false;

  void resume() => _paused = false;
  void pause() => _paused = true;

  /// A timeout does not prove that a POST stopped at the server. Keep the real
  /// request tracked and drain it before allowing the trip-end request.
  Future<void> pauseAndDrain() async {
    pause();
    await _inFlight?.timeout(
      const Duration(seconds: 15),
      onTimeout: () => throw TimeoutException(
        'A GPS upload is still pending. Keep internet connected and retry End Trip.',
      ),
    );
  }

  Future<bool> send(Position position) async {
    if (_paused || _inFlight != null) return false;
    if (!AuthService.isLoggedIn || TripService.activeTripId == null) {
      throw Exception('Log in and start a trip before sending GPS readings.');
    }
    if (!position.latitude.isFinite ||
        !position.longitude.isFinite ||
        position.latitude.abs() > 90 ||
        position.longitude.abs() > 180) {
      throw Exception('Phone returned invalid GPS coordinates.');
    }
    final now = _now();
    if (_lastAttempt != null &&
        now.difference(_lastAttempt!) < const Duration(seconds: 10)) {
      return false;
    }
    _lastAttempt = now;
    final request = _upload(position);
    // Drain tracks completion even if the caller's timeout has already elapsed.
    final completion = request.then<void>((_) {}, onError: (Object _) {});
    _inFlight = completion;
    unawaited(
      completion.then((_) {
        if (identical(_inFlight, completion)) _inFlight = null;
      }),
    );
    await request.timeout(const Duration(seconds: 15));
    return true;
  }

  Future<void> _upload(Position position) async {
    final response = await http.post(
      Uri.parse('${AppConfig.backendUrl}/api/comparison/readings'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${AuthService.token}',
      },
      body: jsonEncode({
        'vehicleId': AuthService.vehicleId,
        'source': 'MOBILE',
        'latitude': position.latitude,
        'longitude': position.longitude,
        // Geolocator supplies m/s; Hardware_Devices_comparison.md uses km/h.
        'speed': position.speed.isFinite && position.speed >= 0
            ? position.speed * 3.6
            : 0,
        'timestamp': position.timestamp.toUtc().toIso8601String(),
      }),
    );
    if (response.statusCode != 201) {
      final data = BackendHttp.decodeObject(response);
      throw Exception(
        data['error'] ??
            'GPS comparison upload failed (HTTP ${response.statusCode}).',
      );
    }
  }
}
