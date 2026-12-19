import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

/// Wraps a screen and intercepts the Android/system back button.
///
/// - If there is a route to pop, it pops normally.
/// - On sub-pages reached with `go()` (single-entry stack, nothing to pop),
///   back returns to the dashboard.
/// - Only on root pages (dashboard/login) does it ask before quitting.
class ExitGuard extends StatelessWidget {
  final Widget child;

  const ExitGuard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) {
          // Pop already completed. If we're now on a root page, ask to quit.
          final location = GoRouterState.of(context).matchedLocation;
          if (location == '/dashboard' || location == '/login') {
            final shouldExit = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Exit gphms?'),
                content: const Text('Do you want to quit the app?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('No, stay'),
                  ),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Yes, quit'),
                  ),
                ],
              ),
            );
            if (shouldExit == true) {
              if (kIsWeb) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Close the browser tab to exit gphms.'),
                    ),
                  );
                }
              } else {
                SystemNavigator.pop();
              }
            }
          }
          return;
        }

        // Pop was suppressed — most screens are reached with context.go()
        // (single-entry stack), so canPop() is false even on sub-pages.
        // Back there must return to the dashboard — only offer to quit from
        // a root page.
        final location = GoRouterState.of(context).matchedLocation;
        if (location != '/dashboard' && location != '/login') {
          context.go('/dashboard');
          return;
        }

        final shouldExit = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Exit gphms?'),
            content: const Text('Do you want to quit the app?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('No, stay'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Yes, quit'),
              ),
            ],
          ),
        );

        if (shouldExit == true) {
          if (kIsWeb) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Close the browser tab to exit gphms.'),
                ),
              );
            }
          } else {
            SystemNavigator.pop();
          }
        }
      },
      child: child,
    );
  }
}
