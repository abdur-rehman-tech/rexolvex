/// Values come from the build command, so no key is written in the code:
/// flutter run --dart-define=SUPABASE_KEY=your_publishable_key
/// Use the "anon" / "publishable" key. NEVER put the service_role key in an app.
class Config {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://tmhscnenxhuszwjmmvfx.supabase.co');
  static const supabaseKey = String.fromEnvironment('SUPABASE_KEY', defaultValue: 'PASTE_ANON_KEY_HERE');

  static bool get isReady => supabaseUrl.startsWith('https://') && !supabaseKey.startsWith('PASTE');

  /// Rates and rankings are shown only from this many verified complaints.
  static const minimumSample = 10;
}
