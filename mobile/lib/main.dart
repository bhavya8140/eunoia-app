
import 'package:flutter/material.dart';

import 'models/user_model.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'services/auth_service.dart';

const Color eunoiaBackground = Color(0xFF0D0D12);
const Color eunoiaSurface = Color(0xFF171720);
const Color eunoiaCard = Color(0xFF1D1D28);
const Color eunoiaAccent = Color(0xFFB9A2E8);
const Color eunoiaText = Color(0xFFF3EFF9);
const Color eunoiaMuted = Color(0xFFA5A0B2);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EunoiaApp());
}

class EunoiaApp extends StatelessWidget {
  const EunoiaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Eunoia',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: eunoiaBackground,
        colorScheme: ColorScheme.fromSeed(
          seedColor: eunoiaAccent,
          brightness: Brightness.dark,
          surface: eunoiaSurface,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: eunoiaBackground,
          foregroundColor: eunoiaText,
          elevation: 0,
          centerTitle: false,
          surfaceTintColor: Colors.transparent,
          titleTextStyle: TextStyle(
            color: eunoiaText,
            fontSize: 23,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
        ),
        cardTheme: const CardThemeData(
          color: eunoiaCard,
          elevation: 0,
          margin: EdgeInsets.zero,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(18)),
            side: BorderSide(
              color: Color(0xFF30303D),
              width: 1,
            ),
          ),
        ),
        textTheme: const TextTheme(
          headlineLarge: TextStyle(
            color: eunoiaText,
            fontWeight: FontWeight.w700,
            letterSpacing: -1,
          ),
          titleLarge: TextStyle(
            color: eunoiaText,
            fontWeight: FontWeight.w700,
          ),
          titleMedium: TextStyle(
            color: eunoiaText,
            fontWeight: FontWeight.w600,
          ),
          bodyLarge: TextStyle(color: eunoiaText),
          bodyMedium: TextStyle(color: eunoiaMuted),
          bodySmall: TextStyle(color: eunoiaMuted),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: eunoiaSurface,
          hintStyle: const TextStyle(color: eunoiaMuted),
          labelStyle: const TextStyle(color: eunoiaMuted),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 15,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xFF353541)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xFF353541)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(
              color: eunoiaAccent,
              width: 1.5,
            ),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: eunoiaAccent,
            foregroundColor: Color(0xFF17111F),
            elevation: 0,
            padding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 14,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
            ),
            textStyle: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: eunoiaAccent,
            side: const BorderSide(color: Color(0xFF454052)),
            padding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 13,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
            ),
          ),
        ),
        dividerTheme: const DividerThemeData(
          color: Color(0xFF30303D),
          thickness: 1,
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: eunoiaCard,
          contentTextStyle: const TextStyle(color: eunoiaText),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        progressIndicatorTheme: const ProgressIndicatorThemeData(
          color: eunoiaAccent,
        ),
      ),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late Future<UserModel?> _session;
  UserModel? _user;

  @override
  void initState() {
    super.initState();
    _session = AuthService.restoreSession();
  }

  void _onAuthenticated(UserModel user) {
    setState(() => _user = user);
  }

  Future<void> _logout() async {
    await AuthService.logout();
    if (!mounted) return;
    // Clear the resolved startup-session future too, so FutureBuilder cannot
    // restore the previous user after an explicit logout.
    setState(() {
      _user = null;
      _session = Future<UserModel?>.value(null);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_user != null) {
      return HomeScreen(
        user: _user!,
        onLogout: _logout,
      );
    }

    return FutureBuilder<UserModel?>(
      future: _session,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasData && snapshot.data != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _user == null) {
              setState(() => _user = snapshot.data);
            }
          });

          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            backgroundColor: eunoiaBackground,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_outlined,
                        color: eunoiaMuted, size: 38),
                    const SizedBox(height: 16),
                    const Text(
                      'Unable to connect to Eunoia',
                      style: TextStyle(
                        color: eunoiaText,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Your saved login is still on this device. Check your connection and try again.',
                      style: TextStyle(color: eunoiaMuted, height: 1.5),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: () {
                        setState(() {
                          _session = AuthService.restoreSession();
                        });
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry connection'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return AuthScreen(
          onAuthenticated: _onAuthenticated,
        );
      },
    );
  }
}
