
import 'package:flutter/material.dart';

import '../models/user_model.dart';
import '../services/auth_service.dart';

const Color _bg = Color(0xFF0D0D12);
const Color _surface = Color(0xFF171720);
const Color _card = Color(0xFF1D1D28);
const Color _border = Color(0xFF30303D);
const Color _accent = Color(0xFFB9A2E8);
const Color _text = Color(0xFFF3EFF9);
const Color _muted = Color(0xFFA5A0B2);
const Color _danger = Color(0xFFE58C9B);

class AuthScreen extends StatefulWidget {
  final ValueChanged<UserModel> onAuthenticated;

  const AuthScreen({
    super.key,
    required this.onAuthenticated,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();
  final _usernameController = TextEditingController();
  final _displayNameController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isRegister = false;
  bool _loading = false;
  bool _obscurePassword = true;
  String? _error;
  String? _success;

  @override
  void dispose() {
    _emailController.dispose();
    _usernameController.dispose();
    _displayNameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _googleSignIn() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final user = await AuthService.googleLogin();
      if (!mounted) return;
      widget.onAuthenticated(user);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _loading = true;
      _error = null;
      _success = null;
    });

    try {
      late UserModel user;
      if (_isRegister) {
        await AuthService.register(
          email: _emailController.text,
          username: _usernameController.text,
          displayName: _displayNameController.text,
          password: _passwordController.text,
        );

        if (!mounted) return;
        setState(() {
          _isRegister = false;
          _success = 'Account created successfully. Please log in now.';
          _passwordController.clear();
          _obscurePassword = true;
        });
        return;
      } else {
        user = await AuthService.login(
          usernameOrEmail: _emailController.text,
          password: _passwordController.text,
        );
      }

      if (!mounted) return;
      widget.onAuthenticated(user);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool password = false,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: password && _obscurePassword,
      validator: validator,
      style: const TextStyle(
        color: _text,
        fontSize: 14,
      ),
      cursorColor: _accent,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: _muted),
        floatingLabelStyle: const TextStyle(color: _accent),
        prefixIcon: Icon(icon, color: _muted, size: 20),
        filled: true,
        fillColor: _bg,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 17,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: _border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: _border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: _accent, width: 1.3),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: _danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: _danger),
        ),
        errorStyle: const TextStyle(color: _danger, fontSize: 11),
        suffixIcon: password
            ? IconButton(
                onPressed: () {
                  setState(() => _obscurePassword = !_obscurePassword);
                },
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: _muted,
                  size: 20,
                ),
              )
            : null,
      ),
    );
  }

  Widget _brand() {
    return Column(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: const Color(0xFF30283E),
            borderRadius: BorderRadius.circular(21),
            border: Border.all(
              color: _accent.withValues(alpha: 0.3),
            ),
          ),
          child: const Icon(
            Icons.forum_rounded,
            size: 31,
            color: _accent,
          ),
        ),
        const SizedBox(height: 17),
        const Text(
          'Eunoia',
          style: TextStyle(
            color: _text,
            fontSize: 31,
            fontWeight: FontWeight.w700,
            letterSpacing: -1.1,
          ),
        ),
        const SizedBox(height: 7),
        const Text(
          'Communication with understanding.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _muted,
            fontSize: 12,
            letterSpacing: 0.25,
          ),
        ),
      ],
    );
  }

  Widget _header() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _isRegister ? 'Create your account' : 'Welcome back',
          style: const TextStyle(
            color: _text,
            fontSize: 23,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          _isRegister
              ? 'Set up your space for better conversations.'
              : 'Sign in to continue your conversations.',
          style: const TextStyle(
            color: _muted,
            fontSize: 12,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.topCenter,
            radius: 1.15,
            colors: [
              Color(0xFF211B2C),
              _bg,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 22,
                vertical: 30,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  children: [
                    _brand(),
                    const SizedBox(height: 34),
                    Container(
                      padding: const EdgeInsets.all(26),
                      decoration: BoxDecoration(
                        color: _surface,
                        borderRadius: BorderRadius.circular(23),
                        border: Border.all(color: _border),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.22),
                            blurRadius: 35,
                            offset: const Offset(0, 15),
                          ),
                        ],
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _header(),
                            const SizedBox(height: 27),

                            if (_isRegister) ...[
                              _field(
                                controller: _displayNameController,
                                label: 'Display name',
                                icon: Icons.person_outline,
                                validator: (v) =>
                                    v == null || v.trim().isEmpty
                                        ? 'Enter your display name'
                                        : null,
                              ),
                              const SizedBox(height: 16),
                              _field(
                                controller: _usernameController,
                                label: 'Username',
                                icon: Icons.alternate_email,
                                validator: (v) {
                                  if (v == null || v.trim().length < 3) {
                                    return 'Username must have at least 3 characters';
                                  }
                                  if (!RegExp(r'^[a-zA-Z0-9_]+$')
                                      .hasMatch(v.trim())) {
                                    return 'Use letters, numbers and underscores only';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 16),
                            ],

                            _field(
                              controller: _emailController,
                              label: _isRegister
                                  ? 'Email address'
                                  : 'Username or email',
                              icon: Icons.email_outlined,
                              validator: (v) =>
                                  v == null || v.trim().isEmpty
                                      ? 'This field is required'
                                      : null,
                            ),
                            const SizedBox(height: 16),

                            _field(
                              controller: _passwordController,
                              label: 'Password',
                              icon: Icons.lock_outline,
                              password: true,
                              validator: (v) {
                                if (v == null || v.isEmpty) {
                                  return 'Enter your password';
                                }
                                if (_isRegister && v.length < 8) {
                                  return 'Password must have at least 8 characters';
                                }
                                return null;
                              },
                            ),

                            if (_success != null) ...[
                              const SizedBox(height: 15),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF20352B),
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: const Color(0xFF78C99B).withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Text(
                                  _success!,
                                  style: const TextStyle(
                                    color: Color(0xFF78C99B),
                                    fontSize: 12,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],

                            if (_error != null) ...[
                              const SizedBox(height: 15),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF38232A),
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: _danger.withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      Icons.error_outline,
                                      color: _danger,
                                      size: 17,
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Text(
                                        _error!,
                                        style: const TextStyle(
                                          color: _danger,
                                          fontSize: 12,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            const SizedBox(height: 24),

                            SizedBox(
                              height: 51,
                              child: FilledButton(
                                onPressed: _loading ? null : _submit,
                                style: FilledButton.styleFrom(
                                  backgroundColor: _accent,
                                  foregroundColor: _bg,
                                  disabledBackgroundColor:
                                      _accent.withValues(alpha: 0.4),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                  elevation: 0,
                                ),
                                child: _loading
                                    ? const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: _bg,
                                        ),
                                      )
                                    : Text(
                                        _isRegister
                                            ? 'Create account'
                                            : 'Log in',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                        ),
                                      ),
                              ),
                            ),

                            const SizedBox(height: 17),

                            SizedBox(
                              height: 49,
                              child: OutlinedButton.icon(
                                onPressed: _loading ? null : _googleSignIn,
                                icon: const Icon(
                                  Icons.g_mobiledata_rounded,
                                  size: 27,
                                  color: _text,
                                ),
                                label: const Text(
                                  'Continue with Google',
                                  style: TextStyle(
                                    color: _text,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(color: _border),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 17),

                            Row(
                              children: [
                                const Expanded(
                                  child: Divider(color: _border),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Text(
                                    'OR',
                                    style: TextStyle(
                                      color: _muted.withValues(alpha: 0.7),
                                      fontSize: 10,
                                      letterSpacing: 1.5,
                                    ),
                                  ),
                                ),
                                const Expanded(
                                  child: Divider(color: _border),
                                ),
                              ],
                            ),

                            const SizedBox(height: 13),

                            TextButton(
                              onPressed: _loading
                                  ? null
                                  : () {
                                      setState(() {
                                        _isRegister = !_isRegister;
                                        _error = null;
                                        _success = null;
                                        _obscurePassword = true;
                                        _formKey.currentState?.reset();
                                      });
                                    },
                              style: TextButton.styleFrom(
                                foregroundColor: _accent,
                              ),
                              child: Text(
                                _isRegister
                                    ? 'Already have an account? Log in'
                                    : "Don't have an account? Create one",
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 25),
                    const Text(
                      'A more thoughtful way to communicate.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _muted,
                        fontSize: 11,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
