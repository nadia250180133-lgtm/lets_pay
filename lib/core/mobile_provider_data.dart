/// Model dan utilitas deteksi otomatis provider seluler Indonesia
/// serta katalog produk Pulsa & Paket Data per provider.
enum MobileProviderId {
  telkomsel,
  xlAxiata,
  axis,
  indosat,
  tri,
  smartfren,
}

class MobileProviderInfo {
  final MobileProviderId id;
  final String name;
  final String logoAsset;
  final List<String> prefixes;

  const MobileProviderInfo({
    required this.id,
    required this.name,
    required this.logoAsset,
    required this.prefixes,
  });
}

enum PhoneValidationStatus {
  empty,
  incomplete,
  invalidFormat,
  unknownProvider,
  valid,
}

class PhoneDetectionResult {
  final PhoneValidationStatus status;
  final String normalizedNumber;
  final MobileProviderInfo? provider;
  final String? message;

  const PhoneDetectionResult({
    required this.status,
    required this.normalizedNumber,
    this.provider,
    this.message,
  });

  bool get isValid => status == PhoneValidationStatus.valid && provider != null;
}

class PulsaItem {
  final MobileProviderId providerId;
  final int nominal;
  final int harga;

  const PulsaItem({
    required this.providerId,
    required this.nominal,
    required this.harga,
  });
}

class PaketDataItem {
  final MobileProviderId providerId;
  final String kuota;
  final String masaAktif;
  final int harga;

  const PaketDataItem({
    required this.providerId,
    required this.kuota,
    required this.masaAktif,
    required this.harga,
  });

  String get label => '$kuota / $masaAktif';
}

class MobileProviderDetector {
  static const int minLength = 10;
  static const int maxLength = 13;

  /// Pemetaan prefix resmi operator seluler Indonesia (4 digit awal `08xx`).
  /// Mudah diperbarui jika ada penambahan prefix baru dari operator.
  static const List<MobileProviderInfo> providers = [
    MobileProviderInfo(
      id: MobileProviderId.telkomsel,
      name: 'Telkomsel',
      logoAsset: 'assets/images/provider_telkomsel.jpg',
      prefixes: [
        '0811',
        '0812',
        '0813',
        '0821',
        '0822',
        '0823',
        '0851',
        '0852',
        '0853',
      ],
    ),
    MobileProviderInfo(
      id: MobileProviderId.xlAxiata,
      name: 'XL Axiata',
      logoAsset: 'assets/images/provider_xl.png',
      prefixes: [
        '0817',
        '0818',
        '0819',
        '0859',
        '0877',
        '0878',
        '0879',
      ],
    ),
    MobileProviderInfo(
      id: MobileProviderId.axis,
      name: 'AXIS',
      logoAsset: 'assets/images/provider_axis.png',
      prefixes: [
        '0831',
        '0832',
        '0833',
        '0838',
      ],
    ),
    MobileProviderInfo(
      id: MobileProviderId.indosat,
      name: 'Indosat (IM3)',
      logoAsset: 'assets/images/provider_indosat.png',
      prefixes: [
        '0814',
        '0815',
        '0816',
        '0855',
        '0856',
        '0857',
        '0858',
      ],
    ),
    MobileProviderInfo(
      id: MobileProviderId.tri,
      name: 'Tri (3)',
      logoAsset: 'assets/images/provider_tri.jpg',
      prefixes: [
        '0895',
        '0896',
        '0897',
        '0898',
        '0899',
      ],
    ),
    MobileProviderInfo(
      id: MobileProviderId.smartfren,
      name: 'Smartfren',
      logoAsset: 'assets/images/provider_smartfren.png',
      prefixes: [
        '0881',
        '0882',
        '0883',
        '0884',
        '0885',
        '0886',
        '0887',
        '0888',
        '0889',
      ],
    ),
  ];

  static final Map<String, MobileProviderInfo> _prefixMap = {
    for (final provider in providers)
      for (final prefix in provider.prefixes) prefix: provider,
  };

  /// Membersihkan input menjadi digit saja dan menormalkan awalan `628` -> `08`.
  static String normalizePhoneNumber(String raw) {
    final digitsOnly = raw.replaceAll(RegExp(r'\D'), '');
    if (digitsOnly.startsWith('628')) {
      return '0${digitsOnly.substring(2)}';
    }
    return digitsOnly;
  }

  /// Mendeteksi provider hanya jika nomor memenuhi format (`08...`) dan panjang valid (10-13 digit).
  static PhoneDetectionResult detect(String rawInput) {
    final normalized = normalizePhoneNumber(rawInput);

    if (normalized.isEmpty) {
      return PhoneDetectionResult(
        status: PhoneValidationStatus.empty,
        normalizedNumber: normalized,
      );
    }

    if (normalized.length == 1) {
      if (normalized != '0') {
        return PhoneDetectionResult(
          status: PhoneValidationStatus.invalidFormat,
          normalizedNumber: normalized,
          message: 'Nomor handphone tidak valid. Silakan periksa kembali nomor HP Anda.',
        );
      }
      return PhoneDetectionResult(
        status: PhoneValidationStatus.incomplete,
        normalizedNumber: normalized,
      );
    }

    if (!normalized.startsWith('08')) {
      return PhoneDetectionResult(
        status: PhoneValidationStatus.invalidFormat,
        normalizedNumber: normalized,
        message: 'Nomor handphone tidak valid. Silakan periksa kembali nomor HP Anda.',
      );
    }

    if (normalized.length > maxLength) {
      return PhoneDetectionResult(
        status: PhoneValidationStatus.invalidFormat,
        normalizedNumber: normalized,
        message: 'Nomor handphone tidak valid (maksimal 13 digit). Silakan periksa kembali nomor HP Anda.',
      );
    }

    if (normalized.length < minLength) {
      return PhoneDetectionResult(
        status: PhoneValidationStatus.incomplete,
        normalizedNumber: normalized,
      );
    }

    final prefix = normalized.substring(0, 4);
    final matched = _prefixMap[prefix];
    if (matched == null) {
      return PhoneDetectionResult(
        status: PhoneValidationStatus.unknownProvider,
        normalizedNumber: normalized,
        message: 'Provider tidak dapat dideteksi. Silakan periksa kembali nomor HP Anda.',
      );
    }

    return PhoneDetectionResult(
      status: PhoneValidationStatus.valid,
      normalizedNumber: normalized,
      provider: matched,
    );
  }
}

class MobileProviderCatalog {
  static const Map<MobileProviderId, List<PulsaItem>> _pulsaByProvider = {
    MobileProviderId.telkomsel: [
      PulsaItem(providerId: MobileProviderId.telkomsel, nominal: 15000, harga: 16500),
      PulsaItem(providerId: MobileProviderId.telkomsel, nominal: 25000, harga: 26500),
      PulsaItem(providerId: MobileProviderId.telkomsel, nominal: 50000, harga: 51500),
      PulsaItem(providerId: MobileProviderId.telkomsel, nominal: 100000, harga: 101500),
      PulsaItem(providerId: MobileProviderId.telkomsel, nominal: 150000, harga: 151500),
      PulsaItem(providerId: MobileProviderId.telkomsel, nominal: 200000, harga: 201500),
    ],
    MobileProviderId.xlAxiata: [
      PulsaItem(providerId: MobileProviderId.xlAxiata, nominal: 15000, harga: 16000),
      PulsaItem(providerId: MobileProviderId.xlAxiata, nominal: 25000, harga: 26000),
      PulsaItem(providerId: MobileProviderId.xlAxiata, nominal: 50000, harga: 51000),
      PulsaItem(providerId: MobileProviderId.xlAxiata, nominal: 100000, harga: 101000),
      PulsaItem(providerId: MobileProviderId.xlAxiata, nominal: 150000, harga: 151000),
      PulsaItem(providerId: MobileProviderId.xlAxiata, nominal: 200000, harga: 201000),
    ],
    MobileProviderId.axis: [
      PulsaItem(providerId: MobileProviderId.axis, nominal: 15000, harga: 15800),
      PulsaItem(providerId: MobileProviderId.axis, nominal: 25000, harga: 25800),
      PulsaItem(providerId: MobileProviderId.axis, nominal: 50000, harga: 50800),
      PulsaItem(providerId: MobileProviderId.axis, nominal: 100000, harga: 100800),
      PulsaItem(providerId: MobileProviderId.axis, nominal: 150000, harga: 150800),
      PulsaItem(providerId: MobileProviderId.axis, nominal: 200000, harga: 200800),
    ],
    MobileProviderId.indosat: [
      PulsaItem(providerId: MobileProviderId.indosat, nominal: 15000, harga: 16000),
      PulsaItem(providerId: MobileProviderId.indosat, nominal: 25000, harga: 26000),
      PulsaItem(providerId: MobileProviderId.indosat, nominal: 50000, harga: 51000),
      PulsaItem(providerId: MobileProviderId.indosat, nominal: 100000, harga: 101000),
      PulsaItem(providerId: MobileProviderId.indosat, nominal: 150000, harga: 151000),
      PulsaItem(providerId: MobileProviderId.indosat, nominal: 200000, harga: 201000),
    ],
    MobileProviderId.tri: [
      PulsaItem(providerId: MobileProviderId.tri, nominal: 15000, harga: 15500),
      PulsaItem(providerId: MobileProviderId.tri, nominal: 25000, harga: 25500),
      PulsaItem(providerId: MobileProviderId.tri, nominal: 50000, harga: 50500),
      PulsaItem(providerId: MobileProviderId.tri, nominal: 100000, harga: 100500),
      PulsaItem(providerId: MobileProviderId.tri, nominal: 150000, harga: 150500),
      PulsaItem(providerId: MobileProviderId.tri, nominal: 200000, harga: 200500),
    ],
    MobileProviderId.smartfren: [
      PulsaItem(providerId: MobileProviderId.smartfren, nominal: 15000, harga: 15500),
      PulsaItem(providerId: MobileProviderId.smartfren, nominal: 25000, harga: 25500),
      PulsaItem(providerId: MobileProviderId.smartfren, nominal: 50000, harga: 50500),
      PulsaItem(providerId: MobileProviderId.smartfren, nominal: 100000, harga: 100500),
      PulsaItem(providerId: MobileProviderId.smartfren, nominal: 150000, harga: 150500),
      PulsaItem(providerId: MobileProviderId.smartfren, nominal: 200000, harga: 200500),
    ],
  };

  static const Map<MobileProviderId, List<PaketDataItem>> _paketDataByProvider = {
    MobileProviderId.telkomsel: [
      PaketDataItem(providerId: MobileProviderId.telkomsel, kuota: '3 GB', masaAktif: '3 hari', harga: 18000),
      PaketDataItem(providerId: MobileProviderId.telkomsel, kuota: '5 GB', masaAktif: '7 hari', harga: 30000),
      PaketDataItem(providerId: MobileProviderId.telkomsel, kuota: '10 GB', masaAktif: '30 hari', harga: 55000),
      PaketDataItem(providerId: MobileProviderId.telkomsel, kuota: '17 GB', masaAktif: '30 hari', harga: 78000),
      PaketDataItem(providerId: MobileProviderId.telkomsel, kuota: '25 GB', masaAktif: '30 hari', harga: 105000),
      PaketDataItem(providerId: MobileProviderId.telkomsel, kuota: '50 GB', masaAktif: '30 hari', harga: 155000),
    ],
    MobileProviderId.xlAxiata: [
      PaketDataItem(providerId: MobileProviderId.xlAxiata, kuota: '4 GB', masaAktif: '7 hari', harga: 20000),
      PaketDataItem(providerId: MobileProviderId.xlAxiata, kuota: '8 GB', masaAktif: '30 hari', harga: 42000),
      PaketDataItem(providerId: MobileProviderId.xlAxiata, kuota: '15 GB', masaAktif: '30 hari', harga: 65000),
      PaketDataItem(providerId: MobileProviderId.xlAxiata, kuota: '30 GB', masaAktif: '30 hari', harga: 95000),
      PaketDataItem(providerId: MobileProviderId.xlAxiata, kuota: '55 GB', masaAktif: '30 hari', harga: 135000),
      PaketDataItem(providerId: MobileProviderId.xlAxiata, kuota: '90 GB', masaAktif: '30 hari', harga: 195000),
    ],
    MobileProviderId.axis: [
      PaketDataItem(providerId: MobileProviderId.axis, kuota: '2 GB', masaAktif: '3 hari', harga: 12000),
      PaketDataItem(providerId: MobileProviderId.axis, kuota: '5 GB', masaAktif: '7 hari', harga: 22000),
      PaketDataItem(providerId: MobileProviderId.axis, kuota: '12 GB', masaAktif: '30 hari', harga: 45000),
      PaketDataItem(providerId: MobileProviderId.axis, kuota: '24 GB', masaAktif: '30 hari', harga: 72000),
      PaketDataItem(providerId: MobileProviderId.axis, kuota: '40 GB', masaAktif: '30 hari', harga: 99000),
      PaketDataItem(providerId: MobileProviderId.axis, kuota: '80 GB', masaAktif: '30 hari', harga: 145000),
    ],
    MobileProviderId.indosat: [
      PaketDataItem(providerId: MobileProviderId.indosat, kuota: '3 GB', masaAktif: '5 hari', harga: 15000),
      PaketDataItem(providerId: MobileProviderId.indosat, kuota: '7 GB', masaAktif: '14 hari', harga: 30000),
      PaketDataItem(providerId: MobileProviderId.indosat, kuota: '12 GB', masaAktif: '30 hari', harga: 50000),
      PaketDataItem(providerId: MobileProviderId.indosat, kuota: '22 GB', masaAktif: '30 hari', harga: 75000),
      PaketDataItem(providerId: MobileProviderId.indosat, kuota: '42 GB', masaAktif: '30 hari', harga: 110000),
      PaketDataItem(providerId: MobileProviderId.indosat, kuota: '80 GB', masaAktif: '30 hari', harga: 165000),
    ],
    MobileProviderId.tri: [
      PaketDataItem(providerId: MobileProviderId.tri, kuota: '3 GB', masaAktif: '3 hari', harga: 12500),
      PaketDataItem(providerId: MobileProviderId.tri, kuota: '6 GB', masaAktif: '7 hari', harga: 22000),
      PaketDataItem(providerId: MobileProviderId.tri, kuota: '11 GB', masaAktif: '30 hari', harga: 40000),
      PaketDataItem(providerId: MobileProviderId.tri, kuota: '20 GB', masaAktif: '30 hari', harga: 62000),
      PaketDataItem(providerId: MobileProviderId.tri, kuota: '40 GB', masaAktif: '30 hari', harga: 95000),
      PaketDataItem(providerId: MobileProviderId.tri, kuota: '75 GB', masaAktif: '30 hari', harga: 135000),
    ],
    MobileProviderId.smartfren: [
      PaketDataItem(providerId: MobileProviderId.smartfren, kuota: '3 GB', masaAktif: '5 hari', harga: 14000),
      PaketDataItem(providerId: MobileProviderId.smartfren, kuota: '6 GB', masaAktif: '14 hari', harga: 25000),
      PaketDataItem(providerId: MobileProviderId.smartfren, kuota: '12 GB', masaAktif: '30 hari', harga: 45000),
      PaketDataItem(providerId: MobileProviderId.smartfren, kuota: '30 GB', masaAktif: '30 hari', harga: 75000),
      PaketDataItem(providerId: MobileProviderId.smartfren, kuota: '60 GB', masaAktif: '30 hari', harga: 115000),
      PaketDataItem(providerId: MobileProviderId.smartfren, kuota: '100 GB', masaAktif: '30 hari', harga: 160000),
    ],
  };

  static List<PulsaItem> getPulsaForProvider(MobileProviderId providerId) {
    return _pulsaByProvider[providerId] ?? const [];
  }

  static List<PaketDataItem> getPaketDataForProvider(MobileProviderId providerId) {
    return _paketDataByProvider[providerId] ?? const [];
  }
}
