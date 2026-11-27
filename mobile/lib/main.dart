import 'package:flutter/material.dart';

import 'models/user_model.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'services/auth_service.dart';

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
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7054A3),
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF8F7FA),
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
    setState(() => _user = null);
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

        return AuthScreen(
          onAuthenticated: _onAuthenticated,
        );
      },
    );
  }
}
