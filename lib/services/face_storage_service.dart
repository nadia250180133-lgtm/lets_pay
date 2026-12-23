import 'dart:convert';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';
import 'face_recognition_service.dart';

/// Metadata & template wajah terdekripsi yang terikat pada akun pengguna.
class StoredFaceTemplate {
  final String normalizedAccount;
  final List<double> embedding;
  final int featureCount;
  final DateTime registeredAt;

  const StoredFaceTemplate({
    required this.normalizedAccount,
    required this.embedding,
    required this.featureCount,
    required this.registeredAt,
  });
}

/// Penyimpanan template biometrik wajah terenkripsi AES-256-CBC + HMAC-SHA256.
/// Terikat pada identitas akun ternormalisasi dan TIDAK dihapus saat Logout.
class FaceStorageService {
  FaceStorageService._();

  static const String _masterKeyStorageKey = 'lets_pay_face_master_key_v1';
  static const String _templateKeyPrefix = 'lets_pay_face_tpl_v1_';
  static const String _attemptKeyPrefix = 'lets_pay_face_attempts_v1_';
  static const int maxFailedAttempts = 5;
  static const int lockoutSeconds = 60;

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  /// Normalisasi identitas akun (prioritas email lowercase/trim, fallback phone).
  static String normalizeAccountKey(UserModel user) {
    final email = user.email.trim().toLowerCase();
    if (email.isNotEmpty) return email;
    final phone = user.phone.trim();
    if (phone.isNotEmpty) return phone;
    return 'user_${user.id ?? user.name.trim().toLowerCase()}';
  }

  static String _hashedAccountSuffix(String normalizedAccount) {
    return sha256.convert(utf8.encode(normalizedAccount)).toString().substring(0, 24);
  }

  static String _templateStorageKey(String normalizedAccount) =>
      '$_templateKeyPrefix${_hashedAccountSuffix(normalizedAccount)}';

  static String _attemptStorageKey(String normalizedAccount) =>
      '$_attemptKeyPrefix${_hashedAccountSuffix(normalizedAccount)}';

  static Future<String> _getOrCreateMasterKey() async {
    try {
      final existing = await _secureStorage.read(key: _masterKeyStorageKey);
      if (existing != null && existing.length >= 32) {
        return existing;
      }
    } catch (e) {
      debugPrint('[KYC-Storage] FlutterSecureStorage read fallback: $e');
    }

    final prefs = await SharedPreferences.getInstance();
    final fallbackExisting = prefs.getString(_masterKeyStorageKey);
    if (fallbackExisting != null && fallbackExisting.length >= 32) {
      return fallbackExisting;
    }

    final random = math.Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final generated = base64Encode(bytes);

    try {
      await _secureStorage.write(key: _masterKeyStorageKey, value: generated);
    } catch (e) {
      debugPrint('[KYC-Storage] FlutterSecureStorage write fallback: $e');
    }
    await prefs.setString(_masterKeyStorageKey, generated);
    return generated;
  }

  static List<int> _deriveAesKey(String masterKey, String normalizedAccount) {
    return sha256
        .convert(utf8.encode('aes:$masterKey:$normalizedAccount'))
        .bytes;
  }

  static List<int> _deriveHmacKey(String masterKey, String normalizedAccount) {
    return sha256
        .convert(utf8.encode('hmac:$masterKey:$normalizedAccount'))
        .bytes;
  }

  static String _computeHmac(List<int> hmacKey, String ivB64, String ctB64) {
    final mac = Hmac(sha256, hmacKey);
    return mac.convert(utf8.encode('$ivB64.$ctB64')).toString();
  }

  /// Simpan template wajah terenkripsi untuk akun pengguna.
  static Future<bool> saveFaceTemplate({
    required UserModel user,
    required List<double> embedding,
  }) async {
    if (embedding.length != FaceRecognitionService.featureVectorLength) {
      debugPrint('[KYC-Storage] Gagal simpan: dimensi fitur tidak valid (${embedding.length}).');
      return false;
    }

    final normalizedAccount = normalizeAccountKey(user);
    final storageKey = _templateStorageKey(normalizedAccount);

    try {
      final masterKey = await _getOrCreateMasterKey();
      final aesKeyBytes = _deriveAesKey(masterKey, normalizedAccount);
      final hmacKeyBytes = _deriveHmacKey(masterKey, normalizedAccount);

      final payload = jsonEncode({
        'version': 1,
        'account': normalizedAccount,
        'featureCount': embedding.length,
        'embedding': embedding,
        'registeredAt': DateTime.now().toUtc().toIso8601String(),
      });

      final key = enc.Key(Uint8List.fromList(aesKeyBytes));
      final iv = enc.IV.fromSecureRandom(16);
      final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
      final encrypted = encrypter.encrypt(payload, iv: iv);

      final ivB64 = iv.base64;
      final ctB64 = encrypted.base64;
      final macHex = _computeHmac(hmacKeyBytes, ivB64, ctB64);

      final envelope = jsonEncode({
        'v': 1,
        'iv': ivB64,
        'ct': ctB64,
        'mac': macHex,
      });

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, envelope);
      try {
        await _secureStorage.write(key: storageKey, value: envelope);
      } catch (_) {
        // Fallback SharedPreferences sudah tersimpan dengan enkripsi AES-256 + HMAC
      }

      await resetFailedAttempts(user);
      debugPrint(
        '[KYC-Storage] Template wajah tersimpan terenkripsi untuk akun=$normalizedAccount | fitur=${embedding.length}',
      );
      return true;
    } catch (e) {
      debugPrint('[KYC-Storage] Error menyimpan template wajah untuk $normalizedAccount: $e');
      return false;
    }
  }

  /// Baca & dekripsi template wajah milik akun pengguna.
  static Future<StoredFaceTemplate?> getFaceTemplate(UserModel user) async {
    final normalizedAccount = normalizeAccountKey(user);
    final storageKey = _templateStorageKey(normalizedAccount);

    String? envelopeStr;
    try {
      envelopeStr = await _secureStorage.read(key: storageKey);
    } catch (_) {}

    if (envelopeStr == null || envelopeStr.isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      envelopeStr = prefs.getString(storageKey);
    }

    if (envelopeStr == null || envelopeStr.isEmpty) {
      debugPrint('[KYC-Storage] Template wajah TIDAK ditemukan untuk akun=$normalizedAccount');
      return null;
    }

    try {
      final envelope = jsonDecode(envelopeStr) as Map<String, dynamic>;
      final ivB64 = envelope['iv']?.toString() ?? '';
      final ctB64 = envelope['ct']?.toString() ?? '';
      final macHex = envelope['mac']?.toString() ?? '';

      if (ivB64.isEmpty || ctB64.isEmpty || macHex.isEmpty) {
        debugPrint('[KYC-Storage] Template wajah rusak (envelope tidak lengkap) untuk $normalizedAccount');
        return null;
      }

      final masterKey = await _getOrCreateMasterKey();
      final hmacKeyBytes = _deriveHmacKey(masterKey, normalizedAccount);
      final expectedMac = _computeHmac(hmacKeyBytes, ivB64, ctB64);

      if (macHex != expectedMac) {
        debugPrint('[KYC-Storage] PERINGATAN: Verifikasi HMAC gagal (data rusak/dimodifikasi) untuk $normalizedAccount');
        return null;
      }

      final aesKeyBytes = _deriveAesKey(masterKey, normalizedAccount);
      final key = enc.Key(Uint8List.fromList(aesKeyBytes));
      final iv = enc.IV.fromBase64(ivB64);
      final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
      final decrypted = encrypter.decrypt64(ctB64, iv: iv);

      final data = jsonDecode(decrypted) as Map<String, dynamic>;
      final accountInPayload = data['account']?.toString() ?? '';
      if (accountInPayload != normalizedAccount) {
        debugPrint('[KYC-Storage] Ketidakcocokan identitas akun pada template!');
        return null;
      }

      final rawEmbedding = data['embedding'];
      if (rawEmbedding is! List ||
          rawEmbedding.length != FaceRecognitionService.featureVectorLength) {
        debugPrint('[KYC-Storage] Dimensi fitur template tidak valid untuk $normalizedAccount');
        return null;
      }

      final embedding = rawEmbedding.map((e) => (e as num).toDouble()).toList();
      final registeredAt =
          DateTime.tryParse(data['registeredAt']?.toString() ?? '') ?? DateTime.now();

      debugPrint(
        '[KYC-Storage] Template wajah ditemukan & berhasil didekripsi untuk akun=$normalizedAccount | fitur=${embedding.length}',
      );
      return StoredFaceTemplate(
        normalizedAccount: normalizedAccount,
        embedding: embedding,
        featureCount: embedding.length,
        registeredAt: registeredAt,
      );
    } catch (e) {
      debugPrint('[KYC-Storage] Gagal mendekripsi template wajah untuk $normalizedAccount: $e');
      return null;
    }
  }

  /// Cek apakah akun sudah memiliki template wajah valid.
  static Future<bool> hasRegisteredFace(UserModel user) async {
    final tpl = await getFaceTemplate(user);
    return tpl != null;
  }

  /// Hapus data wajah milik akun pengguna secara eksplisit (hanya lewat menu Hapus Data Wajah).
  static Future<void> deleteFaceTemplate(UserModel user) async {
    final normalizedAccount = normalizeAccountKey(user);
    final storageKey = _templateStorageKey(normalizedAccount);

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(storageKey);
    try {
      await _secureStorage.delete(key: storageKey);
    } catch (_) {}
    await resetFailedAttempts(user);

    debugPrint('[KYC-Storage] Data wajah dihapus oleh pengguna untuk akun=$normalizedAccount');
  }

  /// Catat kegagalan verifikasi & cek apakah akun sedang dalam masa lockout.
  static Future<({bool isLockedOut, int remainingAttempts, int lockoutRemainingSeconds})>
      recordFailedAttempt(UserModel user) async {
    final normalizedAccount = normalizeAccountKey(user);
    final key = _attemptStorageKey(normalizedAccount);
    final prefs = await SharedPreferences.getInstance();

    int count = 0;
    int lockedUntilMs = 0;
    final raw = prefs.getString(key);
    if (raw != null) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        count = (json['count'] as num?)?.toInt() ?? 0;
        lockedUntilMs = (json['lockedUntilMs'] as num?)?.toInt() ?? 0;
      } catch (_) {}
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (lockedUntilMs > nowMs) {
      final remSec = ((lockedUntilMs - nowMs) / 1000).ceil();
      return (isLockedOut: true, remainingAttempts: 0, lockoutRemainingSeconds: remSec);
    }

    if (lockedUntilMs > 0 && lockedUntilMs <= nowMs) {
      count = 0;
      lockedUntilMs = 0;
    }

    count += 1;
    if (count >= maxFailedAttempts) {
      lockedUntilMs = nowMs + (lockoutSeconds * 1000);
      await prefs.setString(
        key,
        jsonEncode({'count': count, 'lockedUntilMs': lockedUntilMs}),
      );
      return (
        isLockedOut: true,
        remainingAttempts: 0,
        lockoutRemainingSeconds: lockoutSeconds,
      );
    }

    await prefs.setString(
      key,
      jsonEncode({'count': count, 'lockedUntilMs': 0}),
    );
    return (
      isLockedOut: false,
      remainingAttempts: maxFailedAttempts - count,
      lockoutRemainingSeconds: 0,
    );
  }

  /// Cek status lockout saat ini tanpa menambah hitungan gagal.
  static Future<({bool isLockedOut, int remainingAttempts, int lockoutRemainingSeconds})>
      getLockoutStatus(UserModel user) async {
    final normalizedAccount = normalizeAccountKey(user);
    final key = _attemptStorageKey(normalizedAccount);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) {
      return (
        isLockedOut: false,
        remainingAttempts: maxFailedAttempts,
        lockoutRemainingSeconds: 0,
      );
    }

    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final count = (json['count'] as num?)?.toInt() ?? 0;
      final lockedUntilMs = (json['lockedUntilMs'] as num?)?.toInt() ?? 0;
      final nowMs = DateTime.now().millisecondsSinceEpoch;

      if (lockedUntilMs > nowMs) {
        return (
          isLockedOut: true,
          remainingAttempts: 0,
          lockoutRemainingSeconds: ((lockedUntilMs - nowMs) / 1000).ceil(),
        );
      }
      if (lockedUntilMs > 0 && lockedUntilMs <= nowMs) {
        await resetFailedAttempts(user);
        return (
          isLockedOut: false,
          remainingAttempts: maxFailedAttempts,
          lockoutRemainingSeconds: 0,
        );
      }
      return (
        isLockedOut: false,
        remainingAttempts: (maxFailedAttempts - count).clamp(0, maxFailedAttempts),
        lockoutRemainingSeconds: 0,
      );
    } catch (_) {
      return (
        isLockedOut: false,
        remainingAttempts: maxFailedAttempts,
        lockoutRemainingSeconds: 0,
      );
    }
  }

  static Future<void> resetFailedAttempts(UserModel user) async {
    final normalizedAccount = normalizeAccountKey(user);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_attemptStorageKey(normalizedAccount));
  }
}
