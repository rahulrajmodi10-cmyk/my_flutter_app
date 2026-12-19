import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../services/id_scan_service.dart';

/// Scan an ID card (Aadhaar / PAN / Voter / Passport / DL) with the camera,
/// OCR it on-device, and show the parsed (masked) result for confirmation.
class ScanIdScreen extends ConsumerStatefulWidget {
  const ScanIdScreen({super.key});
  @override
  ConsumerState<ScanIdScreen> createState() => _ScanIdScreenState();
}

class _ScanIdScreenState extends ConsumerState<ScanIdScreen> {
  final _service = IdScanService();
  ParsedId? _parsed;
  String? _rawText;
  bool _busy = false;

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _scan(ImageSource source) async {
    if (_busy) return;
    final picker = ImagePicker();
    final photo = await picker.pickImage(source: source, imageQuality: 85);
    if (photo == null || !mounted) return;
    setState(() { _busy = true; _parsed = null; });
    try {
      final text = await _service.ocrImage(photo.path);
      if (!mounted) return;
      setState(() {
        _rawText = text;
        _parsed = _service.parse(text);
      });
      if (_parsed == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No known ID detected — enter manually')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('OCR failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Scan ID')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            ElevatedButton.icon(
              onPressed: _busy ? null : () => _scan(ImageSource.camera),
              icon: const Icon(Icons.document_scanner),
              label: const Text('Scan ID card (camera)'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _scan(ImageSource.gallery),
              icon: const Icon(Icons.photo_library),
              label: const Text('Pick from gallery'),
            ),
            const SizedBox(height: 16),
            if (_busy) const CircularProgressIndicator(),
            if (_parsed != null) ...[
              Card(
                child: ListTile(
                  leading: const Icon(Icons.badge),
                  title: Text('${_parsed!.type.toUpperCase()} detected'),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Number (stored masked): ${_parsed!.masked}'),
                      if (_parsed!.name != null) Text('Name: ${_parsed!.name}'),
                      if (_parsed!.dob != null) Text('DOB: ${_parsed!.dob}'),
                      const Text('Only the masked number is saved in the database.'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, _parsed),
                child: const Text('Use these details'),
              ),
            ],
            if (_rawText != null && _parsed == null)
              Expanded(child: SingleChildScrollView(child: Text(_rawText!))),
          ]),
        ),
      );
}
