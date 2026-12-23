import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/api_config.dart';

class ApiResponse {
  final bool reachable;
  final bool success;
  final int statusCode;
  final Map<String, dynamic> data;
  final String? message;

  const ApiResponse({
    required this.reachable,
    required this.success,
    required this.statusCode,
    this.data = const {},
    this.message,
  });
}

class ApiService {
  static const String _tokenKey = 'api_auth_token';

  static String get baseUrl => ApiConfig.baseUrl;

  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_tokenKey);
  }

  static Future<void> saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
  }

  static Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
  }

  static Future<Map<String, String>> _headers({
    bool withAuth = false,
    Map<String, String>? extraHeaders,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (withAuth) {
      final token = await getToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    if (extraHeaders != null) {
      headers.addAll(extraHeaders);
    }
    return headers;
  }

  static Map<String, dynamic> _decodeBody(String body) {
    if (body.isEmpty) return {};
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      return {'data': decoded};
    } catch (_) {
      return {};
    }
  }

  static String? _extractErrorMessage(Map<String, dynamic> json) {
    if (json['errors'] is Map) {
      final errors = json['errors'] as Map;
      for (final value in errors.values) {
        if (value is List && value.isNotEmpty) {
          return value.first.toString();
        }
        if (value != null) {
          return value.toString();
        }
      }
    }
    return json['message']?.toString();
  }

  static Future<ApiResponse> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? queryParams,
    Map<String, String>? extraHeaders,
    bool withAuth = false,
  }) async {
    try {
      final baseUri = Uri.parse('$baseUrl$path');
      final uri = (queryParams != null && queryParams.isNotEmpty)
          ? baseUri.replace(queryParameters: queryParams)
          : baseUri;
      final headers = await _headers(withAuth: withAuth, extraHeaders: extraHeaders);
      http.Response response;

      switch (method) {
        case 'GET':
          response = await http.get(uri, headers: headers).timeout(ApiConfig.timeout);
          break;
        case 'POST':
          response = await http
              .post(uri, headers: headers, body: jsonEncode(body ?? {}))
              .timeout(ApiConfig.timeout);
          break;
        case 'PUT':
          response = await http
              .put(uri, headers: headers, body: jsonEncode(body ?? {}))
              .timeout(ApiConfig.timeout);
          break;
        case 'PATCH':
          response = await http
              .patch(uri, headers: headers, body: jsonEncode(body ?? {}))
              .timeout(ApiConfig.timeout);
          break;
        case 'DELETE':
          response = await http.delete(uri, headers: headers).timeout(ApiConfig.timeout);
          break;
        default:
          throw UnsupportedError('Unsupported HTTP method: $method');
      }

      final json = _decodeBody(response.body);
      final ok = response.statusCode >= 200 &&
          response.statusCode < 300 &&
          (json['success'] != false);

      return ApiResponse(
        reachable: true,
        success: ok,
        statusCode: response.statusCode,
        data: json,
        message: ok ? json['message']?.toString() : _extractErrorMessage(json),
      );
    } catch (e) {
      debugPrint('ApiService [$method $path] error: $e');
      return const ApiResponse(
        reachable: false,
        success: false,
        statusCode: 0,
        message: 'Tidak dapat terhubung ke server. Pastikan server Laravel aktif.',
      );
    }
  }

  // ---- HEALTH ----
  static Future<ApiResponse> checkHealth() {
    return _request('GET', ApiConfig.health);
  }

  // ---- AUTH & PROFILE ----
  static Future<ApiResponse> register({
    required String name,
    required String nik,
    required String email,
    required String phone,
    required String password,
    String pin = '12345',
    String? accountNumber,
  }) {
    return _request('POST', ApiConfig.register, body: {
      'name': name,
      'nik': nik,
      'email': email,
      'phone': phone,
      'password': password,
      'pin': pin,
      if (accountNumber != null && accountNumber.isNotEmpty)
        'accountNumber': accountNumber,
    });
  }

  static Future<ApiResponse> login({
    required String identifier,
    required String password,
  }) {
    return _request('POST', ApiConfig.login, body: {
      'identifier': identifier,
      'password': password,
    });
  }

  static Future<ApiResponse> fetchMe() {
    return _request('GET', ApiConfig.me, withAuth: true);
  }

  static Future<ApiResponse> fetchProfile() {
    return _request('GET', ApiConfig.profile, withAuth: true);
  }

  static Future<ApiResponse> updateProfile({
    String? name,
    String? nik,
    String? email,
    String? phone,
  }) {
    return _request(
      'PUT',
      ApiConfig.profile,
      withAuth: true,
      body: {
        if (name != null) 'name': name,
        if (nik != null) 'nik': nik,
        if (email != null) 'email': email,
        if (phone != null) 'phone': phone,
      },
    );
  }

  static Future<ApiResponse> fetchBalance() {
    return _request('GET', ApiConfig.balance, withAuth: true);
  }

  static Future<ApiResponse> lookupAccount(String accountNumber) {
    return _request(
      'GET',
      ApiConfig.lookupAccount,
      withAuth: true,
      queryParams: {'accountNumber': accountNumber},
    );
  }

  static Future<ApiResponse> logout() {
    return _request('POST', ApiConfig.logout, withAuth: true);
  }

  static Future<ApiResponse> updatePin(String newPin) {
    return _request(
      'PUT',
      ApiConfig.updatePin,
      body: {'pin': newPin},
      withAuth: true,
    );
  }

  static Future<ApiResponse> verifyPin(String pin) {
    return _request(
      'POST',
      ApiConfig.verifyPin,
      body: {'pin': pin},
      withAuth: true,
    );
  }

  static Future<ApiResponse> updatePassword({
    required String password,
    String? currentPassword,
  }) {
    return _request(
      'PUT',
      ApiConfig.updatePassword,
      withAuth: true,
      body: {
        'password': password,
        if (currentPassword != null && currentPassword.isNotEmpty)
          'current_password': currentPassword,
      },
    );
  }

  static Future<ApiResponse> updateSettings({
    bool? isPinEnabled,
    bool? isPasswordEnabled,
    bool? isNotificationsEnabled,
  }) {
    return _request(
      'PUT',
      ApiConfig.updateSettings,
      withAuth: true,
      body: {
        if (isPinEnabled != null) 'isPinEnabled': isPinEnabled,
        if (isPasswordEnabled != null) 'isPasswordEnabled': isPasswordEnabled,
        if (isNotificationsEnabled != null)
          'isNotificationsEnabled': isNotificationsEnabled,
      },
    );
  }

  // ---- TRANSACTIONS ----

  /// Mengirim transaksi ke endpoint spesifik sesuai fitur (Transfer, Top Up, VA, Pulsa/Data, PLN, BPJS, atau generik QRIS).
  static Future<ApiResponse> createTransaction({
    required String transactionType,
    required String provider,
    required String recipientName,
    required String accountNumber,
    required double amount,
    double adminFee = 0.0,
    String? receiptNumber,
    String? transactionNumber,
    String? terminalId,
    String? sourceBank,
    String? pin,
    String? notes,
  }) {
    final typeLower = transactionType.toLowerCase();
    final extraHeaders = (transactionNumber != null && transactionNumber.isNotEmpty)
        ? {'Idempotency-Key': transactionNumber}
        : null;

    if (typeLower.contains('transfer')) {
      final isBank = typeLower.contains('bank');
      return _request(
        'POST',
        ApiConfig.transfer,
        withAuth: true,
        extraHeaders: extraHeaders,
        body: {
          'transferMode': isBank ? 'bank' : 'sesama',
          'provider': provider,
          'bankName': provider,
          'recipientName': recipientName,
          'accountNumber': accountNumber,
          'amount': amount,
          'adminFee': adminFee,
          if (receiptNumber != null) 'receiptNumber': receiptNumber,
          if (transactionNumber != null) 'transactionNumber': transactionNumber,
          if (terminalId != null) 'terminalId': terminalId,
          if (pin != null) 'pin': pin,
          if (notes != null) 'notes': notes,
        },
      );
    }

    if (typeLower.contains('top up') || typeLower.contains('ewallet') || typeLower.contains('e-wallet')) {
      return _request(
        'POST',
        ApiConfig.topup,
        withAuth: true,
        extraHeaders: extraHeaders,
        body: {
          'provider': provider,
          'recipientName': recipientName,
          'accountNumber': accountNumber,
          'phoneNumber': accountNumber,
          'amount': amount,
          'adminFee': adminFee,
          if (receiptNumber != null) 'receiptNumber': receiptNumber,
          if (transactionNumber != null) 'transactionNumber': transactionNumber,
          if (terminalId != null) 'terminalId': terminalId,
          if (pin != null) 'pin': pin,
          if (notes != null) 'notes': notes,
        },
      );
    }

    if (typeLower.contains('virtual') || typeLower.contains('va')) {
      return _request(
        'POST',
        ApiConfig.virtualAccount,
        withAuth: true,
        extraHeaders: extraHeaders,
        body: {
          'provider': provider,
          'institutionName': recipientName,
          'recipientName': recipientName,
          'vaNumber': accountNumber,
          'accountNumber': accountNumber,
          'amount': amount,
          'adminFee': adminFee,
          if (receiptNumber != null) 'receiptNumber': receiptNumber,
          if (transactionNumber != null) 'transactionNumber': transactionNumber,
          if (terminalId != null) 'terminalId': terminalId,
          if (pin != null) 'pin': pin,
          if (notes != null) 'notes': notes,
        },
      );
    }

    if (typeLower.contains('pulsa') || typeLower.contains('paket') || typeLower.contains('data')) {
      final isPaketData = typeLower.contains('paket') || typeLower.contains('data');
      return _request(
        'POST',
        ApiConfig.pulsaData,
        withAuth: true,
        extraHeaders: extraHeaders,
        body: {
          'serviceType': isPaketData ? 'paket_data' : 'pulsa',
          'transactionType': transactionType,
          'provider': provider,
          'phoneNumber': accountNumber,
          'accountNumber': accountNumber,
          'recipientName': recipientName,
          'packageName': recipientName,
          'amount': amount,
          'adminFee': adminFee,
          if (receiptNumber != null) 'receiptNumber': receiptNumber,
          if (transactionNumber != null) 'transactionNumber': transactionNumber,
          if (terminalId != null) 'terminalId': terminalId,
          if (pin != null) 'pin': pin,
          if (notes != null) 'notes': notes,
        },
      );
    }

    if (typeLower.contains('pln') || typeLower.contains('listrik')) {
      final isTagihan = typeLower.contains('tagihan');
      return _request(
        'POST',
        ApiConfig.pln,
        withAuth: true,
        extraHeaders: extraHeaders,
        body: {
          'serviceType': isTagihan ? 'tagihan' : 'token',
          'transactionType': transactionType,
          'provider': provider,
          'meterNumber': accountNumber,
          'accountNumber': accountNumber,
          'recipientName': recipientName,
          'amount': amount,
          'adminFee': adminFee,
          if (receiptNumber != null) 'receiptNumber': receiptNumber,
          if (transactionNumber != null) 'transactionNumber': transactionNumber,
          if (terminalId != null) 'terminalId': terminalId,
          if (pin != null) 'pin': pin,
          if (notes != null) 'notes': notes,
        },
      );
    }

    if (typeLower.contains('bpjs')) {
      return _request(
        'POST',
        ApiConfig.bpjs,
        withAuth: true,
        extraHeaders: extraHeaders,
        body: {
          'provider': provider,
          'programName': recipientName,
          'recipientName': recipientName,
          'participantNumber': accountNumber,
          'accountNumber': accountNumber,
          'amount': amount,
          'adminFee': adminFee,
          if (receiptNumber != null) 'receiptNumber': receiptNumber,
          if (transactionNumber != null) 'transactionNumber': transactionNumber,
          if (terminalId != null) 'terminalId': terminalId,
          if (pin != null) 'pin': pin,
          if (notes != null) 'notes': notes,
        },
      );
    }

    // Generik (QRIS & transaksi lainnya)
    return _request(
      'POST',
      ApiConfig.transactions,
      withAuth: true,
      extraHeaders: extraHeaders,
      body: {
        'transactionType': transactionType,
        'provider': provider,
        'recipientName': recipientName,
        'accountNumber': accountNumber,
        'amount': amount,
        'adminFee': adminFee,
        if (receiptNumber != null) 'receiptNumber': receiptNumber,
        if (transactionNumber != null) 'transactionNumber': transactionNumber,
        if (terminalId != null) 'terminalId': terminalId,
        if (sourceBank != null) 'sourceBank': sourceBank,
        if (pin != null) 'pin': pin,
        if (notes != null) 'notes': notes,
      },
    );
  }

  static Future<ApiResponse> fetchTransactions({String? category, int limit = 50}) {
    final query = <String, String>{'limit': limit.toString()};
    if (category != null && category.isNotEmpty) {
      query['category'] = category;
    }
    return _request(
      'GET',
      ApiConfig.transactions,
      withAuth: true,
      queryParams: query,
    );
  }

  static Future<ApiResponse> fetchTransactionDetail(int id) {
    return _request('GET', '${ApiConfig.transactions}/$id', withAuth: true);
  }

  // ---- NOTIFICATIONS ----
  static Future<ApiResponse> fetchNotifications() {
    return _request('GET', ApiConfig.notifications, withAuth: true);
  }

  static Future<ApiResponse> pushNotification({
    required String id,
    required String title,
    required String description,
    required String category,
    String? transactionType,
    double? amount,
    String? recipient,
  }) {
    return _request(
      'POST',
      ApiConfig.notifications,
      withAuth: true,
      body: {
        'id': id,
        'title': title,
        'description': description,
        'category': category,
        if (transactionType != null) 'transactionType': transactionType,
        if (amount != null) 'amount': amount,
        if (recipient != null) 'recipient': recipient,
      },
    );
  }

  static Future<ApiResponse> markNotificationRead(String id) {
    return _request('PATCH', '${ApiConfig.notifications}/$id/read', withAuth: true);
  }

  // ---- FIREBASE GOOGLE & FCM SYNC ----
  static Future<ApiResponse> googleLogin({
    required String email,
    required String name,
    required String firebaseUid,
    String? fcmToken,
  }) {
    return _request(
      'POST',
      ApiConfig.googleLogin,
      body: {
        'email': email,
        'name': name,
        'firebaseUid': firebaseUid,
        if (fcmToken != null && fcmToken.isNotEmpty) 'fcmToken': fcmToken,
      },
    );
  }

  static Future<ApiResponse> syncFcmToken({
    required String fcmToken,
    String? firebaseUid,
  }) {
    return _request(
      'POST',
      ApiConfig.fcmToken,
      withAuth: true,
      body: {
        'fcmToken': fcmToken,
        if (firebaseUid != null && firebaseUid.isNotEmpty) 'firebaseUid': firebaseUid,
      },
    );
  }

  // ---- PAYMENT GATEWAY (MIDTRANS) ----
  static Future<ApiResponse> createTopupGateway({
    required double amount,
    String channel = 'midtrans_snap',
  }) {
    return _request(
      'POST',
      ApiConfig.topupGateway,
      withAuth: true,
      body: {
        'amount': amount,
        'channel': channel,
      },
    );
  }

  static Future<ApiResponse> checkPaymentStatus(String orderId) {
    return _request(
      'GET',
      '${ApiConfig.paymentStatus}/$orderId',
      withAuth: true,
    );
  }

  // ---- EXPEDITION / SHIPMENTS (RAJAONGKIR) ----
  static Future<ApiResponse> fetchShipmentCities() {
    return _request('GET', ApiConfig.shipmentCities, withAuth: true);
  }

  static Future<ApiResponse> calculateShippingCost({
    required String originCityId,
    required String destinationCityId,
    required int weightGrams,
    required String courier,
  }) {
    return _request(
      'POST',
      ApiConfig.shipmentCost,
      withAuth: true,
      body: {
        'originCityId': originCityId,
        'destinationCityId': destinationCityId,
        'weightGrams': weightGrams,
        'courier': courier,
      },
    );
  }

  static Future<ApiResponse> fetchShipments() {
    return _request('GET', ApiConfig.shipments, withAuth: true);
  }

  static Future<ApiResponse> createShipment({
    required String courier,
    required String service,
    required String originCity,
    required String destinationCity,
    required String destinationAddress,
    double? destinationLat,
    double? destinationLng,
    required String recipientName,
    required String recipientPhone,
    required String itemDescription,
    required int weightGrams,
    required double shippingCost,
    String? estimatedDays,
    required String pin,
  }) {
    return _request(
      'POST',
      ApiConfig.shipments,
      withAuth: true,
      body: {
        'courier': courier,
        'service': service,
        'originCity': originCity,
        'destinationCity': destinationCity,
        'destinationAddress': destinationAddress,
        if (destinationLat != null) 'destinationLat': destinationLat,
        if (destinationLng != null) 'destinationLng': destinationLng,
        'recipientName': recipientName,
        'recipientPhone': recipientPhone,
        'itemDescription': itemDescription,
        'weightGrams': weightGrams,
        'shippingCost': shippingCost,
        if (estimatedDays != null) 'estimatedDays': estimatedDays,
        'pin': pin,
      },
    );
  }

  static Future<ApiResponse> trackShipment(String trackingNumber) {
    return _request(
      'GET',
      '${ApiConfig.shipments}/$trackingNumber/track',
      withAuth: true,
    );
  }
}
