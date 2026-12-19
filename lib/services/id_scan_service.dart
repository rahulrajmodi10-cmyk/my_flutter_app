import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Result of parsing a scanned ID card.
class ParsedId {
  final String type; // aadhaar | pan | voter | passport | dl | other
  final String number; // full number, kept only in memory
  final String masked; // stored in DB, e.g. 'XXXX XXXX 1234'
  final String? name;
  final String? dob; // dd/mm/yyyy as printed

  /// Local path of the captured image. Used to upload the ID photo to the
  /// private `id-docs` bucket. Not persisted in the database itself.
  final String? imagePath;

  const ParsedId({
    required this.type,
    required this.number,
    required this.masked,
    this.name,
    this.dob,
    this.imagePath,
  });
}

/// On-device OCR + regex parsing of Indian ID cards.
/// Aadhaar numbers are masked (last 4 digits only) before storage.
///
/// ML Kit runs on Android/iOS only — on web and desktop the recognizer is
/// never created and [ocrImage] throws a clear error instead of a
/// MissingPluginException.
class IdScanService {
  TextRecognizer? _recognizer;

  /// True only on the platforms where the ML Kit text recognizer is
  /// available (Android and iOS).
  bool get isSupported {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  Future<String> ocrImage(String imagePath) async {
    if (!isSupported) {
      throw UnsupportedError(
        'On-device OCR is only available on Android and iOS — enter the ID manually.',
      );
    }
    final recognizer = _recognizer ??= TextRecognizer();
    final input = InputImage.fromFilePath(imagePath);
    final result = await recognizer.processImage(input);
    return result.text;
  }

  Future<void> dispose() {
    final recognizer = _recognizer;
    _recognizer = null;
    return recognizer?.close() ?? Future<void>.value();
  }

  /// Parse raw OCR text into a [ParsedId]. Returns null if no known ID found.
  ///
  /// [imagePath] is the local path of the captured image; it is carried
  /// through so the caller can upload the ID photo to the private bucket.
  ParsedId? parse(String text, {String? imagePath}) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ');

    // PAN: ABCDE1234F
    final pan = RegExp(r'\b[A-Z]{5}[0-9]{4}[A-Z]\b').firstMatch(flat);
    if (pan != null) {
      return ParsedId(
        type: 'pan',
        number: pan.group(0)!,
        masked: mask(pan.group(0)!),
        // _guessName splits on newlines — pass the original multi-line text,
        // not the flattened single line (which essentially never matches).
        name: _guessName(text, exclude: pan.group(0)!),
        imagePath: imagePath,
      );
    }

    // Aadhaar: 12 digits (often printed as XXXX XXXX XXXX)
    final aadhaar = RegExp(r'\b\d{4} ?\d{4} ?\d{4}\b').firstMatch(flat);
    if (aadhaar != null) {
      final digits = aadhaar.group(0)!.replaceAll(' ', '');
      return ParsedId(
        type: 'aadhaar',
        number: digits,
        masked: 'XXXX XXXX ${digits.substring(8)}',
        name: _guessName(text),
        dob: _match(r'\b\d{2}/\d{2}/\d{4}\b', flat),
        imagePath: imagePath,
      );
    }

    // Voter EPIC: 3 letters + 7 digits
    final voter = RegExp(r'\b[A-Z]{3}[0-9]{7}\b').firstMatch(flat);
    if (voter != null) {
      return ParsedId(
        type: 'voter',
        number: voter.group(0)!,
        masked: mask(voter.group(0)!),
        imagePath: imagePath,
      );
    }

    // Passport: letter + 7 digits
    final passport = RegExp(r'\b[A-Z][0-9]{7}\b').firstMatch(flat);
    if (passport != null) {
      return ParsedId(
        type: 'passport',
        number: passport.group(0)!,
        masked: mask(passport.group(0)!),
        imagePath: imagePath,
      );
    }

    // Driving licence: e.g. MH02 20110012345
    final dl = RegExp(r'\b[A-Z]{2}\d{2} ?\d{11}\b').firstMatch(flat);
    if (dl != null) {
      final v = dl.group(0)!.replaceAll(' ', '');
      return ParsedId(
          type: 'dl', number: v, masked: mask(v), imagePath: imagePath);
    }

    return null;
  }

  static String mask(String number) {
    if (number.length <= 4) return 'XXXX';
    return 'XXXX ${number.substring(number.length - 4)}';
  }

  String? _match(String pattern, String text) {
    final m = RegExp(pattern).firstMatch(text);
    return m?.group(0);
  }

  /// Best-effort name extraction: longest line of 2+ capitalized words.
  String? _guessName(String text, {String? exclude}) {
    final candidates = text
        .split(RegExp(r'[\n\r]'))
        .map((l) => l.trim())
        .where((l) => l != exclude)
        .where((l) => RegExp(r'^[A-Z][A-Za-z. ]{3,40}$').hasMatch(l))
        .where((l) => l.split(' ').length >= 2)
        .toList();
    candidates.sort((a, b) => b.length.compareTo(a.length));
    return candidates.isEmpty ? null : candidates.first;
  }
}
