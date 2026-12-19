import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';

/// An image stored in a private Supabase Storage bucket.
///
/// The buckets (`guest-photos`, `id-docs`, `invoices`) are not public, so the
/// stored path is exchanged for a short-lived signed URL before the image is
/// loaded. The signed URL is never persisted.
class PrivateImage extends ConsumerStatefulWidget {
  final String bucket;
  final String? path;
  final Widget fallback;
  final double? size;
  final BoxFit fit;

  const PrivateImage({
    super.key,
    required this.bucket,
    required this.path,
    required this.fallback,
    this.size,
    this.fit = BoxFit.cover,
  });

  @override
  ConsumerState<PrivateImage> createState() => _PrivateImageState();
}

class _PrivateImageState extends ConsumerState<PrivateImage> {
  String? _url;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PrivateImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) _load();
  }

  Future<void> _load() async {
    final path = widget.path;
    if (path == null || path.isEmpty) {
      if (mounted) setState(() => _url = null);
      return;
    }
    setState(() => _loading = true);
    try {
      final url = await ref
          .read(dbProvider)
          .signedUrl(widget.bucket, path, expiresIn: 3600);
      if (mounted) setState(() => _url = url);
    } catch (_) {
      // Leave the fallback in place.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: CircularProgressIndicator(),
      );
    }
    if (_url == null) return widget.fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        _url!,
        width: widget.size,
        height: widget.size,
        fit: widget.fit,
        errorBuilder: (context, error, stackTrace) => widget.fallback,
      ),
    );
  }
}
