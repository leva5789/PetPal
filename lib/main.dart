import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'login_screen.dart';
import 'app_theme.dart';
import 'firebase_options.dart';
import 'pet_public_profile.dart';
import 'homepage.dart';
import 'admin_dashboard_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => MyAppState();

  static MyAppState? of(BuildContext context) =>
      context.findAncestorStateOfType<MyAppState>();
}

class MyAppState extends State<MyApp> {
  ThemeMode themeMode = ThemeMode.light;

  void toggleTheme(ThemeMode mode) {
    setState(() {
      themeMode = mode;
    });
  }

  Widget _getInitialScreen() {
    if (kIsWeb) {
      final fragment = Uri.base.fragment;
      if (fragment.isNotEmpty) {
        final uri = Uri.parse(fragment);
        if (uri.pathSegments.length >= 2 && uri.pathSegments[0] == 'pet') {
          final petId = uri.pathSegments[1];
          return PetPublicProfilePage(petId: petId);
        }
      }
    }
    return const AuthGate();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PetPal',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      home: _getInitialScreen(),
      onGenerateRoute: (settings) {
        final uri = Uri.parse(settings.name ?? '/');

        if (uri.pathSegments.length >= 2 && uri.pathSegments[0] == 'pet') {
          final petId = uri.pathSegments[1];
          return MaterialPageRoute(
            builder: (context) => PetPublicProfilePage(petId: petId),
          );
        }

        return MaterialPageRoute(
          builder: (context) => LoginScreen(),
        );
      },
    );
  }
}

/// Indításkor megnézi, van-e még érvényes bejelentkezés (a Firebase megjegyzi),
/// és ha igen, rögtön a főoldalra / admin felületre visz, nem a belépőképernyőre.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final Future<Widget> _startPage = _resolveStartPage();

  Future<Widget> _resolveStartPage() async {
    final user = await FirebaseAuth.instance.authStateChanges().first;
    if (user == null) return LoginScreen();
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      if (!doc.exists) return LoginScreen();
      final isAdmin = (doc.data()?['isAdmin'] as bool?) ?? false;
      return isAdmin
          ? const AdminDashboardScreen()
          : HomePage(currentLanguage: 'en');
    } catch (_) {
      return LoginScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Widget>(
      future: _startPage,
      builder: (context, snapshot) {
        if (snapshot.hasData) return snapshot.data!;
        return const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        );
      },
    );
  }
}
