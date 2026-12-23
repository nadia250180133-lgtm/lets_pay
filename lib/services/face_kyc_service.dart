import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/face_models.dart';
import 'auth_service.dart';
import 'face_detector/face_detector_service.dart';
import 'face_recognition_service.dart';
import 'face_storage_service.dart';

/// Layanan orkestrasi KYC Wajah: izin kamera, pendaftaran (registerFace),
/// verifikasi identitas (verifyFace), lockout, dan logging debugging yang aman.
class FaceKycService {
  FaceKycService._();

  /// Minta izin kamera sesuai platform (Android runtime permission; Web via browser).
  static Future<({bool granted, String? errorMessage})> ensureCameraPermission() async {
    if (kIsWeb) {
      // Pada Flutter Web, izin kamera diminta otomatis oleh browser saat CameraController.initialize().
      return (granted: true, errorMessage: null);
    }

    try {
      final status = await Permission.camera.status;
      if (status.isGranted) {
        return (granted: true, errorMessage: null);
      }

      final result = await Permission.camera.request();
      if (result.isGranted) {
        return (granted: true, errorMessage: null);
      }

      if (result.isPermanentlyDenied) {
        return (
          granted: false,
          errorMessage:
              'Izin kamera ditolak permanen. Aktifkan izin kamera di Pengaturan aplikasi perangkat Anda.',
        );
      }

      return (
        granted: false,
        errorMessage:
            'Izin kamera diperlukan untuk pemindaian wajah. Silakan izinkan akses kamera.',
      );
    } catch (e) {
      debugPrint('[KYC] Error memeriksa izin kamera: $e');
      return (
        granted: false,
        errorMessage: 'Gagal memeriksa izin kamera: $e',
      );
    }
  }

  /// Inisialisasi kamera depan dengan fallback resolusi (medium -> low) dan pesan error spesifik.
  static Future<({CameraController? controller, String? errorMessage})> initializeFrontCamera() async {
    final perm = await ensureCameraPermission();
    if (!perm.granted) {
      return (controller: null, errorMessage: perm.errorMessage ?? 'Izin kamera ditolak.');
    }

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        return (controller: null, errorMessage: 'Kamera tidak ditemukan pada perangkat ini.');
      }

      // Prioritaskan kamera depan, namun coba kamera lain jika kamera pertama gagal (umum di Web/Windows)
      final orderedCameras = [
        ...cameras.where((c) => c.lensDirection == CameraLensDirection.front),
        ...cameras.where((c) => c.lensDirection != CameraLensDirection.front),
      ];

      String? lastError;
      for (final cam in orderedCameras) {
        for (final preset in [
          ResolutionPreset.medium,
          ResolutionPreset.low,
          ResolutionPreset.high,
        ]) {
          final controller = CameraController(cam, preset, enableAudio: false);
          try {
            await controller.initialize();
            return (controller: controller, errorMessage: null);
          } on CameraException catch (e) {
            await controller.dispose();
            debugPrint('[KYC] CameraException (${cam.name}, $preset): ${e.code} - ${e.description}');
            lastError = _mapCameraException(e);
            // Jika izin ditolak, langsung berhenti karena semua kamera akan ditolak
            final codeLower = e.code.toLowerCase();
            if (codeLower.contains('denied') ||
                codeLower.contains('notallowed') ||
                codeLower.contains('permission')) {
              return (controller: null, errorMessage: lastError);
            }
          } catch (e) {
            await controller.dispose();
            lastError = 'Gagal mengaktifkan kamera: $e';
          }
        }
      }

      return (controller: null, errorMessage: lastError ?? 'Kamera tidak dapat diinisialisasi.');
    } on CameraException catch (e) {
      debugPrint('[KYC] availableCameras CameraException: ${e.code} - ${e.description}');
      return (controller: null, errorMessage: _mapCameraException(e));
    } catch (e) {
      debugPrint('[KYC] availableCameras error: $e');
      return (controller: null, errorMessage: 'Gagal mendeteksi kamera: $e');
    }
  }

  static String _mapCameraException(CameraException e) {
    final codeLower = e.code.toLowerCase();
    if (codeLower.contains('denied') ||
        codeLower.contains('notallowed') ||
        codeLower.contains('permission') ||
        codeLower.contains('restricted')) {
      return 'Akses kamera ditolak (${e.code}). Izinkan kamera pada browser/perangkat Anda.';
    }
    if (codeLower.contains('notfound') || codeLower.contains('not_found')) {
      return 'Kamera tidak ditemukan pada perangkat ini (${e.code}).';
    }
    return 'Kamera sedang digunakan aplikasi lain atau tidak tersedia (${e.code}).';
  }

  /// Proses pendaftaran wajah (`registerFace`):
  /// Validasi ulang kualitas frame, ekstrak embedding konsisten, dan simpan terenkripsi.
  static Future<FaceRegistrationResult> registerFace({
    required UserModel user,
    required Uint8List primaryFrame,
    Uint8List? secondaryFrame,
    required FaceDetectorService detector,
  }) async {
    final account = FaceStorageService.normalizeAccountKey(user);
    debugPrint('[KYC-Register] Memulai pendaftaran wajah untuk akun=$account');

    try {
      final det1 = await detector.detectFromImageBytes(primaryFrame);
      if (!det1.isReady || det1.primaryFace == null) {
        debugPrint('[KYC-Register] Ditolak pada validasi ulang frame 1: ${det1.status} (${det1.instruction})');
        return FaceRegistrationResult(
          success: false,
          featureCount: 0,
          message: 'Pendaftaran wajah gagal. Silakan coba kembali. (${det1.instruction})',
          debugReason: 'Validasi ulang gagal: ${det1.status}',
        );
      }

      final emb1 = FaceRecognitionService.extractEmbedding(
        primaryFrame,
        det1.primaryFace!,
      );
      if (emb1 == null) {
        debugPrint('[KYC-Register] Gagal mengekstrak fitur wajah dari frame 1.');
        return const FaceRegistrationResult(
          success: false,
          featureCount: 0,
          message: 'Pendaftaran wajah gagal. Silakan coba kembali. (Gagal mengekstrak fitur wajah)',
          debugReason: 'Ekstraksi fitur mengembalikan null',
        );
      }

      final samples = <List<double>>[emb1];

      // Jika tersedia frame kedua, pastikan stabil dan berasal dari wajah yang sama
      if (secondaryFrame != null) {
        final det2 = await detector.detectFromImageBytes(secondaryFrame);
        if (det2.faceCount == 1 && det2.primaryFace != null) {
          final emb2 = FaceRecognitionService.extractEmbedding(
            secondaryFrame,
            det2.primaryFace!,
          );
          if (emb2 != null) {
            final consistency = FaceRecognitionService.cosineSimilarity(emb1, emb2);
            debugPrint(
              '[KYC-Register] Konsistensi antar-frame pendaftaran: ${consistency.toStringAsFixed(4)}',
            );
            if (consistency >= 0.78) {
              samples.add(emb2);
            }
          }
        }
      }

      final averagedTemplate = FaceRecognitionService.buildAveragedTemplate(samples);
      if (averagedTemplate == null) {
        return const FaceRegistrationResult(
          success: false,
          featureCount: 0,
          message: 'Pendaftaran wajah gagal. Silakan coba kembali. (Template tidak valid)',
          debugReason: 'buildAveragedTemplate gagal',
        );
      }

      final saved = await FaceStorageService.saveFaceTemplate(
        user: user,
        embedding: averagedTemplate,
      );

      if (!saved) {
        return const FaceRegistrationResult(
          success: false,
          featureCount: 0,
          message: 'Pendaftaran wajah gagal. Silakan coba kembali. (Gagal menyimpan ke penyimpanan aman)',
          debugReason: 'saveFaceTemplate mengembalikan false',
        );
      }

      debugPrint(
        '[KYC-Register] Pendaftaran wajah BERHASIL untuk akun=$account | fitur=${averagedTemplate.length} | sampel=${samples.length}',
      );
      return FaceRegistrationResult(
        success: true,
        featureCount: averagedTemplate.length,
        message: 'Pendaftaran wajah berhasil!',
        debugReason: 'Berhasil menyimpan template ${averagedTemplate.length} dimensi',
      );
    } catch (e) {
      debugPrint('[KYC-Register] Exception saat pendaftaran wajah: $e');
      return FaceRegistrationResult(
        success: false,
        featureCount: 0,
        message: 'Pendaftaran wajah gagal. Silakan coba kembali. (Kesalahan sistem)',
        debugReason: 'Exception: $e',
      );
    }
  }

  /// Proses verifikasi wajah (`verifyFace`):
  /// Bandingkan wajah kamera dengan template terenkripsi milik akun.
  static Future<FaceVerificationResult> verifyFace({
    required UserModel user,
    required Uint8List primaryFrame,
    Uint8List? secondFrame,
    required FaceDetectorService detector,
  }) async {
    final account = FaceStorageService.normalizeAccountKey(user);
    const threshold = FaceRecognitionService.similarityThreshold;
    debugPrint('[KYC-Verify] Memulai verifikasi wajah untuk akun=$account');

    // 1. Cek lockout percobaan gagal
    final lockStatus = await FaceStorageService.getLockoutStatus(user);
    if (lockStatus.isLockedOut) {
      debugPrint(
        '[KYC-Verify] DITOLAK (Lockout aktif) untuk akun=$account | sisa=${lockStatus.lockoutRemainingSeconds}s',
      );
      return FaceVerificationResult(
        success: false,
        similarity: 0.0,
        threshold: threshold,
        message:
            'Terlalu banyak percobaan gagal. Silakan coba lagi dalam ${lockStatus.lockoutRemainingSeconds} detik.',
        debugReason: 'Akun terkunci sementara (lockout)',
        isLockedOut: true,
        remainingAttempts: 0,
        lockoutRemainingSeconds: lockStatus.lockoutRemainingSeconds,
      );
    }

    // 2. Ambil & dekripsi template wajah dari penyimpanan persisten
    final storedTemplate = await FaceStorageService.getFaceTemplate(user);
    if (storedTemplate == null) {
      debugPrint('[KYC-Verify] Template wajah tidak ditemukan atau rusak untuk akun=$account');
      return const FaceVerificationResult(
        success: false,
        similarity: 0.0,
        threshold: threshold,
        message: 'Data wajah belum didaftarkan atau rusak. Silakan daftarkan wajah terlebih dahulu.',
        debugReason: 'Template tidak ditemukan / gagal dekripsi',
      );
    }

    debugPrint(
      '[KYC-Verify] Template ditemukan | akun=$account | fitur=${storedTemplate.featureCount}',
    );

    try {
      // 3. Deteksi wajah pada frame kamera langsung
      final det1 = await detector.detectFromImageBytes(primaryFrame);
      if (det1.faceCount == 0 || det1.primaryFace == null) {
        debugPrint('[KYC-Verify] Wajah tidak terdeteksi pada kamera.');
        return FaceVerificationResult(
          success: false,
          similarity: 0.0,
          threshold: threshold,
          message: 'Arahkan wajah Anda ke kamera.',
          debugReason: 'Wajah tidak terdeteksi',
          remainingAttempts: lockStatus.remainingAttempts,
        );
      }

      if (det1.faceCount > 1) {
        debugPrint('[KYC-Verify] Terdeteksi lebih dari satu wajah (${det1.faceCount}).');
        return FaceVerificationResult(
          success: false,
          similarity: 0.0,
          threshold: threshold,
          message: 'Pastikan hanya satu wajah yang terlihat.',
          debugReason: 'Multi-wajah terdeteksi (${det1.faceCount})',
          remainingAttempts: lockStatus.remainingAttempts,
        );
      }

      if (det1.status == FaceQualityStatus.lowLight) {
        debugPrint('[KYC-Verify] Pencahayaan terlalu rendah (luma=${det1.averageLuminance.toStringAsFixed(1)}).');
        return FaceVerificationResult(
          success: false,
          similarity: 0.0,
          threshold: threshold,
          message: 'Pencahayaan kurang, cari tempat yang lebih terang.',
          debugReason: 'Pencahayaan kurang',
          remainingAttempts: lockStatus.remainingAttempts,
        );
      }

      // 4. Pemeriksaan liveness / anti-static-frame jika didukung
      if (det1.isLivenessSupported && det1.livenessPassed == false) {
        debugPrint('[KYC-Verify] Pemeriksaan liveness (mata terbuka) belum terpenuhi.');
        return FaceVerificationResult(
          success: false,
          similarity: 0.0,
          threshold: threshold,
          message: 'Pastikan mata Anda terbuka dan lihat langsung ke kamera.',
          debugReason: 'Liveness check (mata terbuka) gagal',
          remainingAttempts: lockStatus.remainingAttempts,
        );
      }

      if (secondFrame != null) {
        final frameDiff = FaceRecognitionService.computeFrameDifference(
          primaryFrame,
          secondFrame,
        );
        debugPrint('[KYC-Verify] Variasi antar-frame (anti-static): ${frameDiff.toStringAsFixed(3)}');
        if (frameDiff < 0.25) {
          debugPrint('[KYC-Verify] Frame kamera terlalu statis (indikasi gambar diam/beku).');
          return FaceVerificationResult(
            success: false,
            similarity: 0.0,
            threshold: threshold,
            message: 'Gerakkan sedikit kepala atau berkedip agar kamera dapat memverifikasi keaktifan wajah.',
            debugReason: 'Frame terlalu statis (MAD=$frameDiff)',
            remainingAttempts: lockStatus.remainingAttempts,
          );
        }
      }

      // 5. Ekstrak embedding dengan pipeline IDENTIK seperti saat pendaftaran
      final liveEmbedding = FaceRecognitionService.extractEmbedding(
        primaryFrame,
        det1.primaryFace!,
      );
      if (liveEmbedding == null) {
        return FaceVerificationResult(
          success: false,
          similarity: 0.0,
          threshold: threshold,
          message: 'Gagal memproses fitur wajah. Silakan coba kembali.',
          debugReason: 'Ekstraksi fitur live mengembalikan null',
          remainingAttempts: lockStatus.remainingAttempts,
        );
      }

      // 6. Hitung Cosine Similarity
      double similarity = FaceRecognitionService.cosineSimilarity(
        storedTemplate.embedding,
        liveEmbedding,
      );

      // Jika ada frame kedua yang valid, ambil similarity terbaik dari keduanya untuk mengurangi noise kamera sesaat
      if (secondFrame != null) {
        final det2 = await detector.detectFromImageBytes(secondFrame);
        if (det2.faceCount == 1 && det2.primaryFace != null) {
          final emb2 = FaceRecognitionService.extractEmbedding(
            secondFrame,
            det2.primaryFace!,
          );
          if (emb2 != null) {
            final sim2 = FaceRecognitionService.cosineSimilarity(
              storedTemplate.embedding,
              emb2,
            );
            if (sim2 > similarity) similarity = sim2;
          }
        }
      }

      final accepted = similarity >= threshold;
      debugPrint(
        '[KYC-Verify] Hasil pencocokan | akun=$account | similarity=${similarity.toStringAsFixed(4)} | threshold=$threshold | status=${accepted ? "DITERIMA" : "DITOLAK"}',
      );

      if (accepted) {
        await FaceStorageService.resetFailedAttempts(user);
        return FaceVerificationResult(
          success: true,
          similarity: similarity,
          threshold: threshold,
          message: 'Verifikasi wajah berhasil',
          debugReason: 'Similarity ${similarity.toStringAsFixed(4)} >= $threshold',
          remainingAttempts: FaceStorageService.maxFailedAttempts,
        );
      }

      final attemptResult = await FaceStorageService.recordFailedAttempt(user);
      final msg = attemptResult.isLockedOut
          ? 'Wajah tidak dikenali. Percobaan habis, coba lagi dalam ${attemptResult.lockoutRemainingSeconds} detik.'
          : 'Wajah tidak dikenali. Silakan coba kembali.';

      return FaceVerificationResult(
        success: false,
        similarity: similarity,
        threshold: threshold,
        message: msg,
        debugReason: 'Similarity ${similarity.toStringAsFixed(4)} < $threshold',
        isLockedOut: attemptResult.isLockedOut,
        remainingAttempts: attemptResult.remainingAttempts,
        lockoutRemainingSeconds: attemptResult.lockoutRemainingSeconds,
      );
    } catch (e) {
      debugPrint('[KYC-Verify] Exception saat verifikasi wajah: $e');
      return FaceVerificationResult(
        success: false,
        similarity: 0.0,
        threshold: threshold,
        message: 'Terjadi kesalahan saat memverifikasi wajah. Silakan coba kembali.',
        debugReason: 'Exception: $e',
        remainingAttempts: lockStatus.remainingAttempts,
      );
    }
  }
}
