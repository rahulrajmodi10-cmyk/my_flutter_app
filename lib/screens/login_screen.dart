import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import '../providers/auth_provider.dart';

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
    setState(() { _busy = true; _error = null; });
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
    setState(() { _busy = true; _error = null; });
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
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.hotel, size: 64, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 8),
                  const Text('gphms', style: TextStyle(fontSize: 36, fontWeight: FontWeight.bold)),
                  const Text('Hotel management', style: TextStyle(color: Colors.black54)),
                  const SizedBox(height: 24),
                  if (_showConfig) ...[
                    TextField(
                      controller: _url,
                      decoration: const InputDecoration(
                        labelText: 'Supabase URL (https://xxx.supabase.co)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _anonKey,
                      decoration: const InputDecoration(
                        labelText: 'Anon public key',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _busy ? null : _saveConfig,
                        child: const Text('Save connection'),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 16),
                  ] else
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => setState(() => _showConfig = true),
                        child: const Text('Connection settings'),
                      ),
                    ),
                  TextField(
                    controller: _email,
                    decoration: const InputDecoration(labelText: 'Staff email', border: OutlineInputBorder()),
                    keyboardType: TextInputType.emailAddress,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pin,
                    decoration: const InputDecoration(labelText: 'PIN', border: OutlineInputBorder()),
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    onSubmitted: (_) => _login(),
                  ),
                  const SizedBox(height: 16),
                  if (_error != null)
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ElevatedButton(
                    onPressed: _busy ? null : _login,
                    child: _busy ? const CircularProgressIndicator() : const Text('Sign in'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
