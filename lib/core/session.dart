import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'models.dart';

/// Who is signed in, the lists used everywhere, and app settings.
class AppSession extends ChangeNotifier {
  AppSession(this._prefs)
      : onboarded = _prefs.getBool('onboarded') ?? false,
        themeMode = ThemeMode.values[_prefs.getInt('theme') ?? 0] {
    _sub = Supabase.instance.client.auth.onAuthStateChange.listen((e) {
      if (e.event == AuthChangeEvent.signedIn || e.event == AuthChangeEvent.signedOut || e.event == AuthChangeEvent.initialSession) {
        load();
      }
    }, onError: (_) {});
  }

  final SharedPreferences _prefs;
  late final StreamSubscription<AuthState> _sub;

  bool onboarded;
  ThemeMode themeMode;
  bool ready = false;
  Object? error;
  Profile? me;
  List<City> cities = [];
  List<Category> categories = [];
  List<Portal> portals = [];
  List<Department> departments = [];

  /// Logo files that ship with the app, for example logo_lesco.png.
  Set<String> _logos = {};
  String? logoAsset(Department d) {
    final path = 'assets/photos/logo_${d.shortName.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '')}.png';
    return _logos.contains(path) ? path : null;
  }

  /// A guest pressed +. The post form opens by itself after sign in.
  bool postAfterSignIn = false;

  /// Goes up after every change, so open screens reload themselves.
  int version = 0;

  Future<void> load() async {
    error = null;
    if (_logos.isEmpty) {
      try {
        _logos = {for (final a in (await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets()) if (a.contains('/logo_')) a};
      } catch (_) {}
    }
    try {
      final signedIn = Supabase.instance.client.auth.currentUser != null;
      final lists = await Future.wait([Api.cities(), Api.categories(), Api.portals(), Api.departments()]);
      cities = lists[0] as List<City>;
      categories = lists[1] as List<Category>;
      portals = lists[2] as List<Portal>;
      departments = lists[3] as List<Department>;
      me = signedIn ? await Api.myProfile() : null;
      ready = true;
    } catch (e) {
      error = e;
    }
    version++;
    notifyListeners();
  }

  void changed() {
    version++;
    notifyListeners();
  }

  void finishOnboarding() {
    onboarded = true;
    _prefs.setBool('onboarded', true);
    notifyListeners();
  }

  void setTheme(ThemeMode mode) {
    themeMode = mode;
    _prefs.setInt('theme', mode.index);
    notifyListeners();
  }

  City city(int id) => cities.firstWhere((x) => x.id == id);
  Category category(int id) => categories.firstWhere((x) => x.id == id);
  Portal portal(int id) => portals.firstWhere((x) => x.id == id);
  Department department(int id) => departments.firstWhere((x) => x.id == id);

  /// The next authority for a department, for example LESCO -> NEPRA.
  Portal nextAuthority(Department d) => d.escalateTo == null ? portals.firstWhere((p) => p.isEscalation) : portal(d.escalateTo!);

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
