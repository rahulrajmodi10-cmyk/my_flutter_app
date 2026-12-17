import 'package:flutter_test/flutter_test.dart';
import 'package:gphms/utils/gstin_validator.dart';

void main() {
  group('GstinValidator.checkDigit', () {
    test('matches the official GSTN algorithm on known-valid GSTINs', () {
      expect(GstinValidator.checkDigit('27AAPFU0939F1Z'), 'V');
      expect(GstinValidator.checkDigit('29AAGCB7383J1Z'), '4');
    });

    test('returns null for malformed input', () {
      expect(GstinValidator.checkDigit('27AAPFU0939F1'), isNull);
      expect(GstinValidator.checkDigit('27AAPFU0939F1Z!'), isNull);
    });
  });

  group('GstinValidator.isValid', () {
    test('accepts valid GSTINs', () {
      expect(GstinValidator.isValid('27AAPFU0939F1ZV'), isTrue);
      expect(GstinValidator.isValid('29AAGCB7383J1Z4'), isTrue);
      // uppercase + surrounding whitespace is tolerated
      expect(GstinValidator.isValid('  27aapfu0939f1zv '), isTrue);
    });

    test('rejects a bad check digit', () {
      expect(GstinValidator.isValid('27AAPFU0939F1ZW'), isFalse);
    });

    test('rejects wrong length', () {
      expect(GstinValidator.isValid('27AAPFU0939F1Z'), isFalse);
      expect(GstinValidator.isValid('27AAPFU0939F1ZVX'), isFalse);
    });

    test('rejects an unknown state code', () {
      expect(GstinValidator.isValid('99AAPFU0939F1ZV'), isFalse);
    });

    test('rejects a malformed PAN', () {
      expect(GstinValidator.isValid('27AAP1U0939F1ZV'), isFalse);
    });
  });

  group('GstinValidator.describeProblem', () {
    test('explains a wrong check digit and names the expected one', () {
      expect(
        GstinValidator.describeProblem('22ACIPJ4561H1Z0'),
        contains('expected "S"'),
      );
    });

    test('explains a wrong length', () {
      expect(GstinValidator.describeProblem('22ACIPJ4561H1Z'), contains('15 characters'));
    });

    test('returns null for a valid GSTIN', () {
      expect(GstinValidator.describeProblem('27AAPFU0939F1ZV'), isNull);
    });
  });

  group('GstinValidator.state helpers', () {
    test('maps state code 22 to Chhattisgarh', () {
      expect(GstinValidator.stateCode('22ACIPJ4561H1ZS'), '22');
      expect(GstinValidator.stateName('22ACIPJ4561H1ZS'), 'Chhattisgarh');
    });

    test('returns null for unknown codes', () {
      expect(GstinValidator.stateName('99ACIPJ4561H1ZS'), isNull);
    });
  });
}
