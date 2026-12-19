import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _pin = TextEditingController();
  final _url = TextEditingController(text: SupabaseConfig.url);
  final _anonKey = TextEditingController(text: SupabaseConfig.anonKey);

  @override
  void dispose() {
    _email.dispose();
    _pin.dispose();
    _url.dispose();
    _anonKey.dispose();
    super.dispose();
  }

  bool _busy = false;
  bool _showConfig = !SupabaseConfig.isConfigured;
  bool _obscurePin = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Easy login: prefill the last used staff email, so only the PIN is needed.
    SharedPreferences.getInstance().then((p) {
      final e = p.getString('last_email');
      if (e != null && e.isNotEmpty && mounted) {
        setState(() => _email.text = e);
      }
    });
  }

  Future<void> _saveConfig() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SupabaseConfig.save(_url.text.trim(), _anonKey.text.trim());
      if (!SupabaseConfig.isConfigured) {
        throw Exception('Enter both the Supabase URL and anon key');
      }
      // Rebuild providers now that Supabase.instance exists.
      ref.invalidate(dbProvider);
      ref.invalidate(authStateProvider);
      if (mounted) setState(() => _showConfig = false);
    } catch (e) {
      setState(() => _error = 'Connection failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() async {
    if (!SupabaseConfig.isConfigured) {
      setState(() {
        _error = 'Set the connection first (Connection settings below).';
        _showConfig = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SupabaseConfig.ensureInitialized();
      await ref.read(authControllerProvider).signIn(_email.text, _pin.text);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_email', _email.text.trim());
      if (mounted) context.go('/dashboard');
    } catch (e) {
      setState(() => _error = 'Login failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Brand header
                  Column(
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: AppColors.gold,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.gold.withValues(alpha: 0.35),
                              blurRadius: 24,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.hotel_rounded,
                          color: AppColors.navy,
                          size: 38,
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'Golden Palace',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Hotel Management System',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  // Sign-in card
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 32,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Welcome back',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Sign in with your staff email and PIN',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          controller: _email,
                          decoration: const InputDecoration(
                            labelText: 'Staff email',
                            prefixIcon: Icon(Icons.alternate_email_rounded),
                          ),
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _pin,
                          decoration: InputDecoration(
                            labelText: 'PIN',
                            prefixIcon: const Icon(Icons.lock_outline_rounded),
                            suffixIcon: IconButton(
                              tooltip:
                                  _obscurePin ? 'Show PIN' : 'Hide PIN',
                              onPressed: () => setState(
                                  () => _obscurePin = !_obscurePin),
                              icon: Icon(
                                _obscurePin
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          obscureText: _obscurePin,
                          keyboardType: TextInputType.number,
                          onSubmitted: (_) => _login(),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.danger.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppColors.danger.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  color: AppColors.danger,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _error!,
                                    style: const TextStyle(
                                      color: AppColors.danger,
                                      fontSize: 12.5,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _busy ? null : _login,
                          child: _busy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('Sign in'),
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.center,
                          child: TextButton.icon(
                            onPressed: () =>
                                setState(() => _showConfig = !_showConfig),
                            icon: Icon(
                              _showConfig
                                  ? Icons.expand_less_rounded
                                  : Icons.settings_ethernet_rounded,
                              size: 18,
                            ),
                            label: const Text('Connection settings'),
                          ),
                        ),
                        if (_showConfig) ...[
                          const Divider(height: 24),
                          TextField(
                            controller: _url,
                            decoration: const InputDecoration(
                              labelText: 'Supabase URL',
                              hintText: 'https://xxx.supabase.co',
                              prefixIcon: Icon(Icons.link_rounded),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _anonKey,
                            decoration: const InputDecoration(
                              labelText: 'Anon public key',
                              prefixIcon: Icon(Icons.key_outlined),
                            ),
                            maxLines: 2,
                          ),
                          const SizedBox(height: 14),
                          OutlinedButton(
                            onPressed: _busy ? null : _saveConfig,
                            child: const Text('Save connection'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Secure staff access · Golden Palace',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 11.5,
                      letterSpacing: 0.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
