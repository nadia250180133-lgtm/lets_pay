import 'package:flutter/foundation.dart';

/// Konfigurasi terpusat untuk koneksi server & REST API WEB MOBILE UAS (Laravel).
///
/// Untuk mengganti alamat server saat menjalankan / build aplikasi:
/// flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8000/api
class ApiConfig {
  ApiConfig._();

  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');

  /// Base URL default berdasarkan platform:
  /// - Android Emulator : http://10.0.2.2:8000/api
  /// - Web / Desktop    : http://127.0.0.1:8000/api
  static String get baseUrl {
    if (_envBaseUrl.isNotEmpty) return _envBaseUrl;
    if (kIsWeb) return 'http://127.0.0.1:8000/api';
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000/api';
    }
    return 'http://127.0.0.1:8000/api';
  }

  static const Duration timeout = Duration(seconds: 12);

  // Auth & Profile
  static const String health = '/health';
  static const String register = '/auth/register';
  static const String login = '/auth/login';
  static const String googleLogin = '/auth/google';
  static const String fcmToken = '/auth/fcm-token';
  static const String logout = '/auth/logout';
  static const String me = '/auth/me';
  static const String profile = '/profile';
  static const String balance = '/balance';
  static const String lookupAccount = '/accounts/lookup';
  static const String verifyPin = '/auth/verify-pin';
  static const String updatePin = '/auth/pin';
  static const String updatePassword = '/auth/password';
  static const String updateSettings = '/auth/settings';

  // Transactions
  static const String transactions = '/transactions';
  static const String transfer = '/transactions/transfer';
  static const String topup = '/transactions/topup';
  static const String virtualAccount = '/transactions/virtual-account';
  static const String pulsaData = '/transactions/pulsa-data';
  static const String pln = '/transactions/pln';
  static const String bpjs = '/transactions/bpjs';

  // Payment Gateway (Midtrans)
  static const String topupGateway = '/payments/topup/gateway';
  static const String paymentStatus = '/payments/status';

  // Expedition / Shipments (RajaOngkir)
  static const String shipmentCities = '/shipments/cities';
  static const String shipmentCost = '/shipments/cost';
  static const String shipments = '/shipments';

  // Notifications
  static const String notifications = '/notifications';
}
