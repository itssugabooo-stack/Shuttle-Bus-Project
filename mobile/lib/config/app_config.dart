class AppConfig {
  static const String backendUrl = String.fromEnvironment(
    'BACKEND_URL',
    defaultValue: 'https://shuttle-bus-tracking-system.onrender.com',
  );
}
