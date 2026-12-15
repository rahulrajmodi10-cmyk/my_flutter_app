import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Result of parsing a scanned ID card.
class ParsedId {
  final String type; // aadhaar | pan | voter | passport | dl | other
  final String number; // full number, kept only in memory
  final String masked; // stored in DB, e.g. 'XXXX XXXX 1234'
  final String? name;
  final String? dob; // dd/mm/yyyy as printed

  const ParsedId({
    required this.type,
    required this.number,
    required this.masked,
    this.name,
    this.dob,
  });
}

/// On-device OCR + regex parsing of Indian ID cards.
/// Aadhaar numbers are masked (last 4 digits only) before storage.
///
/// ML Kit runs on Android/iOS only — on web the recognizer is never created
/// and [ocrImage] throws a clear error instead of a MissingPluginException.
class IdScanService {
  TextRecognizer? _recognizer;

  bool get isSupported => !kIsWeb;

  Future<String> ocrImage(String imagePath) async {
    if (kIsWeb) {
      throw UnsupportedError('On-device OCR is not available on web — enter the ID manually.');
    }
    final recognizer = _recognizer ??= TextRecognizer();
    final input = InputImage.fromFilePath(imagePath);
    final result = await recognizer.processImage(input);
    return result.text;
  }

  void dispose() {
    _recognizer?.close();
    _recognizer = null;
  }

  /// Parse raw OCR text into a [ParsedId]. Returns null if no known ID found.
  ParsedId? parse(String text) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ');

    // PAN: ABCDE1234F
    final pan = RegExp(r'\b[A-Z]{5}[0-9]{4}[A-Z]\b').firstMatch(flat);
    if (pan != null) {
      return ParsedId(
        type: 'pan',
        number: pan.group(0)!,
        masked: mask(pan.group(0)!),
        name: _guessName(flat, exclude: pan.group(0)!),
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
        name: _guessName(flat),
        dob: _match(r'\b\d{2}/\d{2}/\d{4}\b', flat),
      );
    }

    // Voter EPIC: 3 letters + 7 digits
    final voter = RegExp(r'\b[A-Z]{3}[0-9]{7}\b').firstMatch(flat);
    if (voter != null) {
      return ParsedId(
        type: 'voter',
        number: voter.group(0)!,
        masked: mask(voter.group(0)!),
      );
    }

    // Passport: letter + 7 digits
    final passport = RegExp(r'\b[A-Z][0-9]{7}\b').firstMatch(flat);
    if (passport != null) {
      return ParsedId(
        type: 'passport',
        number: passport.group(0)!,
        masked: mask(passport.group(0)!),
      );
    }

    // Driving licence: e.g. MH02 20110012345
    final dl = RegExp(r'\b[A-Z]{2}\d{2} ?\d{11}\b').firstMatch(flat);
    if (dl != null) {
      final v = dl.group(0)!.replaceAll(' ', '');
      return ParsedId(type: 'dl', number: v, masked: mask(v));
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
