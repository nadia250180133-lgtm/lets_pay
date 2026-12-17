import 'package:flutter_test/flutter_test.dart';
import 'package:lets_pay/core/mobile_provider_data.dart';

void main() {
  group('MobileProviderDetector', () {
    test('returns empty for empty input', () {
      final res = MobileProviderDetector.detect('');
      expect(res.status, PhoneValidationStatus.empty);
      expect(res.provider, isNull);
    });

    test('returns incomplete when number is under 10 digits with valid prefix start', () {
      expect(MobileProviderDetector.detect('0').status, PhoneValidationStatus.incomplete);
      expect(MobileProviderDetector.detect('0812').status, PhoneValidationStatus.incomplete);
      expect(MobileProviderDetector.detect('081234567').status, PhoneValidationStatus.incomplete);
      expect(MobileProviderDetector.detect('081234567').provider, isNull);
    });

    test('returns invalidFormat when number does not start with 08 or exceeds max length', () {
      expect(MobileProviderDetector.detect('1').status, PhoneValidationStatus.invalidFormat);
      expect(MobileProviderDetector.detect('07123456789').status, PhoneValidationStatus.invalidFormat);
      expect(MobileProviderDetector.detect('08123456789012').status, PhoneValidationStatus.invalidFormat);
    });

    test('returns unknownProvider for valid 08 format with unrecognized prefix', () {
      final res = MobileProviderDetector.detect('08001234567');
      expect(res.status, PhoneValidationStatus.unknownProvider);
      expect(res.provider, isNull);
    });

    test('detects all 6 supported Indonesian providers accurately', () {
      final cases = <String, MobileProviderId>{
        '081234567890': MobileProviderId.telkomsel,
        '085112345678': MobileProviderId.telkomsel,
        '081712345678': MobileProviderId.xlAxiata,
        '087812345678': MobileProviderId.xlAxiata,
        '083112345678': MobileProviderId.axis,
        '083812345678': MobileProviderId.axis,
        '085612345678': MobileProviderId.indosat,
        '081512345678': MobileProviderId.indosat,
        '089512345678': MobileProviderId.tri,
        '089912345678': MobileProviderId.tri,
        '088112345678': MobileProviderId.smartfren,
        '088912345678': MobileProviderId.smartfren,
      };

      for (final entry in cases.entries) {
        final res = MobileProviderDetector.detect(entry.key);
        expect(res.status, PhoneValidationStatus.valid, reason: entry.key);
        expect(res.provider?.id, entry.value, reason: entry.key);
      }
    });

    test('normalizes 628 prefix to 08', () {
      final res = MobileProviderDetector.detect('6281234567890');
      expect(res.status, PhoneValidationStatus.valid);
      expect(res.normalizedNumber, '081234567890');
      expect(res.provider?.id, MobileProviderId.telkomsel);
    });
  });

  group('MobileProviderCatalog', () {
    test('every provider has pulsa and paket data items matching its providerId', () {
      for (final provider in MobileProviderDetector.providers) {
        final pulsa = MobileProviderCatalog.getPulsaForProvider(provider.id);
        final paket = MobileProviderCatalog.getPaketDataForProvider(provider.id);

        expect(pulsa, isNotEmpty);
        expect(paket, isNotEmpty);
        expect(pulsa.every((item) => item.providerId == provider.id), isTrue);
        expect(paket.every((item) => item.providerId == provider.id), isTrue);
      }
    });
  });
}
