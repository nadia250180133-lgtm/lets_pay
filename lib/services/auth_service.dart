import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_service.dart';
import 'notification_service.dart';

class UserModel {
  final int? id;
  final String name;
  final String nik;
  final String email;
  final String phone;
  final String password;
  final String pin;
  final String accountNumber;
  final double balance;
  final bool hasPin;
  final bool hasPassword;
  final bool isPinEnabled;
  final bool isPasswordEnabled;
  final bool isNotificationsEnabled;

  UserModel({
    this.id,
    required this.name,
    this.nik = '',
    required this.email,
    required this.phone,
    this.password = '',
    this.pin = '12345',
    String? accountNumber,
    double? balance,
    this.hasPin = true,
    this.hasPassword = true,
    this.isPinEnabled = true,
    this.isPasswordEnabled = true,
    this.isNotificationsEnabled = true,
  })  : accountNumber = (accountNumber != null && accountNumber.isNotEmpty)
            ? accountNumber
            : _deriveAccountNumber(name, phone),
        balance = balance ?? 0.0;

  static String _deriveAccountNumber(String name, String phone) {
    final digits = phone.replaceAll(RegExp(r'\D+'), '');
    if (digits.isNotEmpty) return digits;
    return '';
  }

  String get initial {
    if (name.trim().isEmpty) return '?';
    return name.trim()[0].toUpperCase();
  }

  /// Serialisasi non-sensitif untuk cache sesi lokal (password & PIN TIDAK disimpan).
  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'name': name,
        'nik': nik,
        'email': email.trim().toLowerCase(),
        'phone': phone.trim(),
        'accountNumber': accountNumber,
        'balance': balance,
        'hasPin': hasPin,
        'hasPassword': hasPassword,
        'isPinEnabled': isPinEnabled,
        'isPasswordEnabled': isPasswordEnabled,
        'isNotificationsEnabled': isNotificationsEnabled,
      };

  factory UserModel.fromJson(Map<String, dynamic> json) => UserModel(
        id: json['id'] is int ? json['id'] as int : int.tryParse('${json['id']}'),
        name: json['name']?.toString() ?? '',
        nik: json['nik']?.toString() ?? '',
        email: json['email']?.toString() ?? '',
        phone: json['phone']?.toString() ?? '',
        password: '',
        pin: '',
        accountNumber: json['accountNumber']?.toString() ??
            json['account_number']?.toString() ??
            json['phone']?.toString() ??
            '',
        balance: (json['balance'] as num?)?.toDouble() ?? 0.0,
        hasPin: json['hasPin'] == true || (json['pin']?.toString().isNotEmpty ?? false),
        hasPassword: json['hasPassword'] != false,
        isPinEnabled: json['isPinEnabled'] != false,
        isPasswordEnabled: json['isPasswordEnabled'] != false,
        isNotificationsEnabled: json['isNotificationsEnabled'] != false,
      );
}

class AuthService {
  static const String _currentUserKey = 'current_user';
  static const String defaultPin = '12345';

  /// Pesan error terakhir dari backend untuk ditampilkan di UI.
  static String? lastErrorMessage;

  static Future<void> _cacheUserLocally(UserModel user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_currentUserKey, jsonEncode(user.toJson()));
  }

  static Future<UserModel?> _readCachedUser() async {
    final prefs = await SharedPreferences.getInstance();
    final userJson = prefs.getString(_currentUserKey);
    if (userJson == null || userJson.isEmpty) return null;
    try {
      return UserModel.fromJson(jsonDecode(userJson) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  // 1. Registrasi Akun Baru ke Database Website (Laravel API)
  static Future<bool> registerUser(UserModel newUser) async {
    lastErrorMessage = null;

    final apiRes = await ApiService.register(
      name: newUser.name,
      nik: newUser.nik,
      email: newUser.email,
      phone: newUser.phone,
      password: newUser.password,
      pin: newUser.pin.isNotEmpty ? newUser.pin : defaultPin,
      accountNumber: newUser.accountNumber.isNotEmpty ? newUser.accountNumber : null,
    );

    if (!apiRes.reachable) {
      lastErrorMessage = apiRes.message ??
          'Tidak dapat terhubung ke server website. Pastikan server Laravel aktif.';
      return false;
    }

    if (!apiRes.success) {
      lastErrorMessage =
          apiRes.message ?? 'Pendaftaran gagal. Email atau nomor HP mungkin sudah terdaftar.';
      return false;
    }

    final token = apiRes.data['token']?.toString();
    if (token != null && token.isNotEmpty) {
      await ApiService.saveToken(token);
    }

    final serverUserJson = apiRes.data['user'];
    if (serverUserJson is Map<String, dynamic>) {
      final syncedUser = UserModel.fromJson(serverUserJson);
      await _cacheUserLocally(syncedUser);
    }

    return true;
  }

  // 2. Verifikasi Login Melalui Backend Website (Laravel API)
  static Future<UserModel?> loginUser(String identifier, String password) async {
    lastErrorMessage = null;

    final apiRes = await ApiService.login(
      identifier: identifier.trim(),
      password: password,
    );

    if (!apiRes.reachable) {
      lastErrorMessage = apiRes.message ??
          'Tidak dapat terhubung ke server website. Pastikan server Laravel aktif.';
      return null;
    }

    if (!apiRes.success) {
      lastErrorMessage = apiRes.message ?? 'Email/No HP atau kata sandi salah.';
      return null;
    }

    final token = apiRes.data['token']?.toString();
    if (token != null && token.isNotEmpty) {
      await ApiService.saveToken(token);
    }

    final serverUserJson = apiRes.data['user'];
    if (serverUserJson is Map<String, dynamic>) {
      final activeUser = UserModel.fromJson(serverUserJson);
      await _cacheUserLocally(activeUser);
      await NotificationService.instance.resetForAccountSwitch();
      await NotificationService.instance.loadNotifications();
      return activeUser;
    }

    lastErrorMessage = 'Respon data akun dari server tidak valid.';
    return null;
  }

  // 3. Ambil Data User yang Sedang Login (Live dari Database Website)
  static Future<UserModel?> getCurrentUser() async {
    final token = await ApiService.getToken();
    if (token != null && token.isNotEmpty) {
      final apiRes = await ApiService.fetchMe();
      if (apiRes.reachable && apiRes.success && apiRes.data['user'] is Map<String, dynamic>) {
        final serverUser = UserModel.fromJson(apiRes.data['user'] as Map<String, dynamic>);
        await _cacheUserLocally(serverUser);
        return serverUser;
      }
      if (apiRes.reachable && apiRes.statusCode == 401) {
        await ApiService.clearToken();
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_currentUserKey);
        return null;
      }
    }

    return _readCachedUser();
  }

  // 4. Perbarui Profil Pengguna ke Database Website
  static Future<UserModel?> updateProfile({
    String? name,
    String? nik,
    String? email,
    String? phone,
  }) async {
    lastErrorMessage = null;

    final apiRes = await ApiService.updateProfile(
      name: name,
      nik: nik,
      email: email,
      phone: phone,
    );

    if (!apiRes.reachable || !apiRes.success) {
      lastErrorMessage = apiRes.message ?? 'Gagal memperbarui profil ke server.';
      return null;
    }

    final serverUserJson = apiRes.data['user'];
    if (serverUserJson is Map<String, dynamic>) {
      final updated = UserModel.fromJson(serverUserJson);
      await _cacheUserLocally(updated);
      return updated;
    }

    return getCurrentUser();
  }

  // 5. Perbarui Kata Sandi ke Database Website
  static Future<bool> updatePassword(
    String newPassword, {
    String? currentPassword,
  }) async {
    lastErrorMessage = null;
    final apiRes = await ApiService.updatePassword(
      password: newPassword,
      currentPassword: currentPassword,
    );

    if (!apiRes.reachable || !apiRes.success) {
      lastErrorMessage = apiRes.message ?? 'Gagal memperbarui kata sandi.';
      return false;
    }
    return true;
  }

  // 6. Logout (Hapus Token Sanctum & Bersihkan Sesi Lokal agar Data User Tidak Tertukar)
  static Future<void> logout() async {
    await ApiService.logout();
    await ApiService.clearToken();
    await NotificationService.instance.resetForAccountSwitch();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_currentUserKey);
  }

  // 7. Ambil PIN Default (Hanya untuk kompatibilitas API lama; verifikasi asli selalu di server)
  static Future<String> getUserPin() async {
    return defaultPin;
  }

  // 8. Verifikasi PIN Akun Melalui Backend Website
  static Future<bool> verifyPin(String enteredPin) async {
    lastErrorMessage = null;
    final apiRes = await ApiService.verifyPin(enteredPin);
    if (!apiRes.reachable) {
      lastErrorMessage = apiRes.message ?? 'Tidak dapat terhubung ke server untuk verifikasi PIN.';
      return false;
    }
    if (!apiRes.success || apiRes.data['valid'] != true) {
      lastErrorMessage = apiRes.message ?? 'PIN yang kamu masukkan salah.';
      return false;
    }
    return true;
  }

  // 9. Perbarui PIN Akun ke Database Website
  static Future<bool> updateUserPin(String newPin) async {
    lastErrorMessage = null;
    final apiRes = await ApiService.updatePin(newPin);
    if (!apiRes.reachable || !apiRes.success) {
      lastErrorMessage = apiRes.message ?? 'Gagal memperbarui PIN ke server.';
      return false;
    }

    final serverUserJson = apiRes.data['user'];
    if (serverUserJson is Map<String, dynamic>) {
      await _cacheUserLocally(UserModel.fromJson(serverUserJson));
    }
    return true;
  }

  // 10. Sinkronkan Saldo Terbaru dari Server Laravel ke Cache Lokal
  static Future<void> syncLocalBalance(double newBalance) async {
    final currentUser = await _readCachedUser();
    if (currentUser != null) {
      final updatedUser = UserModel(
        id: currentUser.id,
        name: currentUser.name,
        nik: currentUser.nik,
        email: currentUser.email,
        phone: currentUser.phone,
        accountNumber: currentUser.accountNumber,
        balance: newBalance,
        hasPin: currentUser.hasPin,
        hasPassword: currentUser.hasPassword,
        isPinEnabled: currentUser.isPinEnabled,
        isPasswordEnabled: currentUser.isPasswordEnabled,
        isNotificationsEnabled: currentUser.isNotificationsEnabled,
      );
      await _cacheUserLocally(updatedUser);
    }
  }

  // 11. Ambil Saldo Live dari Database Website
  static Future<double> getUserBalance() async {
    final token = await ApiService.getToken();
    if (token != null && token.isNotEmpty) {
      final apiRes = await ApiService.fetchBalance();
      if (apiRes.reachable && apiRes.success && apiRes.data['balance'] != null) {
        final liveBalance = (apiRes.data['balance'] as num).toDouble();
        await syncLocalBalance(liveBalance);
        return liveBalance;
      }
    }

    final cached = await _readCachedUser();
    return cached?.balance ?? 0.0;
  }

  // 12. Ambil Nomor Rekening Pengguna Saat Ini
  static Future<String> getUserAccountNumber() async {
    final currentUser = await getCurrentUser();
    if (currentUser != null && currentUser.accountNumber.isNotEmpty) {
      return currentUser.accountNumber;
    }
    return '';
  }

  // 13. Ambil Nama Pengguna Saat Ini
  static Future<String> getUserName() async {
    final currentUser = await getCurrentUser();
    if (currentUser != null && currentUser.name.isNotEmpty) {
      return currentUser.name;
    }
    return 'Pengguna';
  }
}
