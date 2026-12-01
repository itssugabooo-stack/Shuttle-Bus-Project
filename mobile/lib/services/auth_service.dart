import 'dart:convert';

import 'backend_http.dart';

import '../config/app_config.dart';

class AuthService {
  static const String baseUrl = AppConfig.backendUrl;

  static String? token;
  static String? vehicleId;
  static String? sourceId;

  static bool get isLoggedIn =>
      token?.trim().isNotEmpty == true &&
      vehicleId?.trim().isNotEmpty == true &&
      sourceId?.trim().isNotEmpty == true;

  static Future<void> login({
    required String sourceId,
    required String secret,
  }) async {
    final trimmedSourceId = sourceId.trim();
    final trimmedSecret = secret.trim();
    final loginUrl = '$baseUrl/api/auth/vehicle/login';

    logout();

    final response = await BackendHttp.post(
      Uri.parse(loginUrl),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'sourceId': trimmedSourceId, 'secret': trimmedSecret}),
    );

    final data = BackendHttp.decodeObject(response);

    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? data['message'] ?? 'Login failed');
    }

    final newToken = data['token'];
    final newVehicleId = data['vehicleId'];
    final newSourceId = data['sourceId'];
    final invalidFields = ['token', 'sourceId', 'vehicleId'].where((field) {
      final value = data[field];
      return value is! String || value.trim().isEmpty;
    }).toList();
    if (invalidFields.isNotEmpty) {
      throw Exception(
        'Backend login response has missing or invalid: '
        '${invalidFields.join(', ')}. Ask the backend team to check the '
        'tracking source and its vehicle assignment.',
      );
    }
    token = newToken as String;
    vehicleId = newVehicleId as String;
    AuthService.sourceId = newSourceId as String;
  }

  static void logout() {
    token = null;
    sourceId = null;
    vehicleId = null;
  }
}
