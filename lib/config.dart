class AppConfig {
  const AppConfig._();

  /// `flutter run -d chrome` uses Supabase. Add `--dart-define=DEMO=true`
  /// to run with the in-memory demo data instead.
  static const bool demoMode = bool.fromEnvironment('DEMO');

  // The publishable key is meant to be public (it ships in every web build);
  // the data is protected by RLS. Never put the secret/service_role key here.
  // Both values can still be overridden with --dart-define.
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://qrvpcueshhmofherertv.supabase.co',
  );
  static const String supabaseKey = String.fromEnvironment(
    'SUPABASE_KEY',
    defaultValue: 'sb_publishable_CJPh-Gp0-F3Fc7RKiEKbWQ_-drQQvYn',
  );

  static bool get hasBackend =>
      !demoMode && supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;
}
