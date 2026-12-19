import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Wraps a screen and intercepts the Android/system back button.
///
/// - If there is a route to pop, it pops normally.
/// - If this is the root route (pressing back would exit the app), it asks
///   the user to confirm before quitting.
class ExitGuard extends StatelessWidget {
  final Widget child;

  const ExitGuard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        final navigator = Navigator.of(context);
        if (navigator.canPop()) {
          navigator.pop();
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
