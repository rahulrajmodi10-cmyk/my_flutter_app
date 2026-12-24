import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_version.dart';
import '../services/update_installer.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';

/// Show the update dialog. Returns `true` when the user chose "Later" (so the
/// automatic checker can stop prompting for this version).
Future<bool> showUpdateDialog(BuildContext context, AppUpdate update) async {
  final skipped = await showDialog<bool>(
    context: context,
    builder: (c) => UpdateDialog(update: update),
  );
  return skipped ?? true;
}

class UpdateDialog extends StatefulWidget {
  final AppUpdate update;

  const UpdateDialog({super.key, required this.update});

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _busy = false;
  int _received = 0;
  int _total = -1;
  String? _status;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _isWeb => kIsWeb;

  String get _actionLabel {
    if (_busy) return 'Updating…';
    if (_isWeb) return 'Reload app';
    if (_isAndroid) return 'Update now';
    return 'Download update';
  }

  String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  String get _progressLabel {
    if (_received > 0 && _total > 0) {
      final pct = (_received / _total * 100).clamp(0, 100).toStringAsFixed(0);
      return 'Downloading update… $pct% (${_mb(_received)} / ${_mb(_total)} MB)';
    }
    if (_received > 0) return 'Downloading update… ${_mb(_received)} MB';
    return 'Preparing…';
  }

  double? get _progressValue {
    if (_total <= 0 || _received <= 0) return null;
    return (_received / _total).clamp(0, 1).toDouble();
  }

  Future<void> _startUpdate() async {
    if (_busy) return;
    final update = widget.update;

    if (_isWeb) {
      try {
        final ok = await launchUrl(
          Uri.parse(Uri.base.toString()),
          webOnlyWindowName: '_self',
        );
        if (!ok) {
          await launchUrl(
            Uri.parse(update.releaseUrl),
            webOnlyWindowName: '_blank',
          );
        }
        if (mounted) Navigator.of(context).pop(false);
      } catch (e) {
        if (mounted) setState(() => _status = 'Could not reload: $e');
      }
      return;
    }

    if (_isAndroid) {
      setState(() {
        _busy = true;
        _status = null;
        _received = 0;
        _total = -1;
      });
      try {
        final allowed = await canInstallPackages();
        if (!allowed) {
          await openInstallPermissionSettings();
          if (!mounted) return;
          setState(() {
            _busy = false;
            _status = 'Allow "Install unknown apps" for gphms, then tap Update now again.';
          });
          return;
        }
        final url = update.downloadUrl;
        if (url == null || url.isEmpty) {
          throw Exception('No APK asset found in the latest release');
        }
        final digest = update.sha256Digest;
        if (digest == null) {
          throw Exception('Release APK has no SHA-256 digest');
        }
        final path = await downloadApk(
          url: url,
          fileName: 'gphms-${update.version}.apk',
          expectedSha256: digest,
          onProgress: (received, total) {
            if (!mounted) return;
            setState(() {
              _received = received;
              _total = total;
            });
          },
        );
        if (!mounted) return;
        final result = await installApk(path);
        if (!mounted) return;
        if (result == 'started') {
          Navigator.of(context).pop(false);
          return;
        }
        if (result == 'permission_required') {
          await openInstallPermissionSettings();
          if (!mounted) return;
          setState(() {
            _busy = false;
            _status = 'Allow "Install unknown apps" for gphms, then confirm the install.';
          });
          return;
        }
        setState(() {
          _busy = false;
          _status = 'Could not start the installer: $result';
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _status = 'Update failed: $e';
        });
      }
      return;
    }

    // Desktop (Windows/Linux/macOS): open the release download in a browser.
    final uri = Uri.tryParse(update.downloadUrl ?? update.releaseUrl);
    if (uri == null) {
      setState(() => _status = 'No download link available');
      return;
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop(false);
      } else {
        setState(() => _status = 'Could not open the download link');
      }
    } catch (e) {
      if (mounted) setState(() => _status = 'Could not open link: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final update = widget.update;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.goldSoft,
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.system_update_alt_rounded,
                color: AppColors.navy,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text('Update ${update.tag} available')),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'You are on v${AppInfo.version}. The latest release is v${update.version}.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMuted,
                    height: 1.35,
                  ),
                ),
                if (update.notes.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 170),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.cream,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        update.notes.trim(),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.navy,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ),
                ],
                if (_busy) ...[
                  const SizedBox(height: 14),
                  LinearProgressIndicator(value: _progressValue),
                  const SizedBox(height: 6),
                  Text(
                    _progressLabel,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
                if (_status != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _status!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.danger,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(true),
            child: const Text('Later'),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _startUpdate,
            icon: _busy
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    _isWeb ? Icons.refresh_rounded : Icons.download_rounded,
                    size: 17,
                  ),
            label: Text(_actionLabel),
          ),
        ],
      ),
    );
  }
}
