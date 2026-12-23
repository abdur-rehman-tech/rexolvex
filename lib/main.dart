import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/icons.dart';
import 'core/config.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'core/widgets.dart';
import 'screens/account_screens.dart';
import 'screens/add_complaint_screen.dart';
import 'screens/auth_screens.dart';
import 'screens/department_screens.dart';
import 'screens/feed_screens.dart';
import 'screens/home_screens.dart';
import 'screens/public_screens.dart';

/// Every simple screen has a name, so any button can open it.
class Routes {
  static const signIn = '/sign-in',
      add = '/add',
      portals = '/portals',
      map = '/map',
      trending = '/trending',
      feed = '/feed',
      compare = '/compare',
      notices = '/notices',
      profile = '/profile',
      inbox = '/inbox',
      guide = '/guide';
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!Config.isReady) {
    runApp(const _SetupNeeded());
    return;
  }
  await Supabase.initialize(url: Config.supabaseUrl, anonKey: Config.supabaseKey);
  final prefs = await SharedPreferences.getInstance();
  runApp(ChangeNotifierProvider(create: (_) => AppSession(prefs), child: const RexolveXApp()));
}

class RexolveXApp extends StatelessWidget {
  const RexolveXApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'RexolveX',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: context.select<AppSession, ThemeMode>((s) => s.themeMode),
        home: const _Gate(),
        routes: {
          Routes.signIn: (_) => const SignInScreen(),
          Routes.add: (_) => const AddComplaintScreen(),
          Routes.portals: (_) => const PortalsScreen(),
          Routes.map: (_) => const IssueMapScreen(),
          Routes.trending: (_) => const TrendingScreen(),
          Routes.feed: (_) => const FeedScreen(),
          Routes.compare: (_) => const CompareScreen(),
          Routes.notices: (_) => const NoticesScreen(),
          Routes.profile: (_) => const EditProfileScreen(),
          Routes.inbox: (_) => const DepartmentInboxScreen(),
          Routes.guide: (_) => const GuideScreen(),
        },
      );
}

/// Decides the first screen: loading, welcome, or the app.
class _Gate extends StatelessWidget {
  const _Gate();
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSession>();
    if (!s.ready) {
      return Scaffold(
        body: Center(
          child: s.error == null
              ? const PakistanFlag(height: 64)
              : EmptyState(
                  icon: AppIcons.cloud_off_outlined,
                  title: 'Could not connect',
                  body: 'Check your internet. If this is a new setup, check that the database schema was run in Supabase.',
                  action: 'Try again',
                  onAction: s.load),
        ),
      );
    }
    if (!s.onboarded) return const WelcomeScreen();
    return Shell(key: ValueKey(s.me?.id));
  }
}

class _SetupNeeded extends StatelessWidget {
  const _SetupNeeded();
  @override
  Widget build(BuildContext context) => const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(28),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                PakistanFlag(height: 56),
                SizedBox(height: 24),
                Text('One step left', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                SizedBox(height: 8),
                Text('Open lib/core/config.dart and paste your Supabase URL and anon key.', textAlign: TextAlign.center),
              ]),
            ),
          ),
        ),
      );
}
