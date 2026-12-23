import 'dart:ui';

/// Status kualitas deteksi wajah secara real-time untuk panduan UI oval.
enum FaceQualityStatus {
  noFace,
  multipleFaces,
  offCenter,
  tooFar,
  tooClose,
  lowLight,
  ready,
}

/// Warna indikator bingkai oval.
enum OvalIndicatorState {
  /// Abu-abu atau biru: wajah belum terdeteksi.
  neutral,

  /// Merah: posisi wajah belum sesuai atau terdapat masalah.
  error,

  /// Hijau: wajah sudah berada di posisi yang benar dan siap.
  ready,
}

/// Bounding box & landmark wajah dalam koordinat ternormalisasi [0.0, 1.0].
class FaceBox {
  final double left;
  final double top;
  final double right;
  final double bottom;
  final Offset? leftEye;
  final Offset? rightEye;
  final Offset? mouthCenter;
  final double? leftEyeOpenProbability;
  final double? rightEyeOpenProbability;
  final double? headEulerAngleY;
  final double? headEulerAngleZ;

  const FaceBox({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.leftEye,
    this.rightEye,
    this.mouthCenter,
    this.leftEyeOpenProbability,
    this.rightEyeOpenProbability,
    this.headEulerAngleY,
    this.headEulerAngleZ,
  });

  double get width => (right - left).clamp(0.0, 1.0);
  double get height => (bottom - top).clamp(0.0, 1.0);
  double get centerX => (left + right) / 2.0;
  double get centerY => (top + bottom) / 2.0;
}

/// Hasil deteksi wajah real-time beserta instruksi dinamis untuk pengguna.
class FaceDetectionResult {
  final int faceCount;
  final FaceBox? primaryFace;
  final double averageLuminance;
  final FaceQualityStatus status;
  final OvalIndicatorState indicatorState;
  final String instruction;
  final bool isLivenessSupported;
  final bool? livenessPassed;

  const FaceDetectionResult({
    required this.faceCount,
    required this.primaryFace,
    required this.averageLuminance,
    required this.status,
    required this.indicatorState,
    required this.instruction,
    this.isLivenessSupported = false,
    this.livenessPassed,
  });

  bool get isReady => status == FaceQualityStatus.ready && primaryFace != null;

  factory FaceDetectionResult.noFace({double luminance = 128.0}) {
    return FaceDetectionResult(
      faceCount: 0,
      primaryFace: null,
      averageLuminance: luminance,
      status: FaceQualityStatus.noFace,
      indicatorState: OvalIndicatorState.neutral,
      instruction: 'Arahkan wajah Anda ke kamera.',
    );
  }
}

/// Evaluasi kualitas posisi wajah secara konsisten untuk Android & Web.
FaceDetectionResult evaluateFaceQuality({
  required int faceCount,
  required FaceBox? primaryFace,
  required double averageLuminance,
  bool isLivenessSupported = false,
  bool? livenessPassed,
}) {
  if (faceCount == 0 || primaryFace == null) {
    return FaceDetectionResult(
      faceCount: 0,
      primaryFace: null,
      averageLuminance: averageLuminance,
      status: FaceQualityStatus.noFace,
      indicatorState: OvalIndicatorState.neutral,
      instruction: 'Arahkan wajah Anda ke kamera.',
      isLivenessSupported: isLivenessSupported,
      livenessPassed: livenessPassed,
    );
  }

  if (faceCount > 1) {
    return FaceDetectionResult(
      faceCount: faceCount,
      primaryFace: primaryFace,
      averageLuminance: averageLuminance,
      status: FaceQualityStatus.multipleFaces,
      indicatorState: OvalIndicatorState.error,
      instruction: 'Pastikan hanya satu wajah yang terlihat.',
      isLivenessSupported: isLivenessSupported,
      livenessPassed: livenessPassed,
    );
  }

  if (averageLuminance < 45.0) {
    return FaceDetectionResult(
      faceCount: 1,
      primaryFace: primaryFace,
      averageLuminance: averageLuminance,
      status: FaceQualityStatus.lowLight,
      indicatorState: OvalIndicatorState.error,
      instruction: 'Pencahayaan kurang, cari tempat yang lebih terang.',
      isLivenessSupported: isLivenessSupported,
      livenessPassed: livenessPassed,
    );
  }

  if (primaryFace.width < 0.22 || primaryFace.height < 0.22) {
    return FaceDetectionResult(
      faceCount: 1,
      primaryFace: primaryFace,
      averageLuminance: averageLuminance,
      status: FaceQualityStatus.tooFar,
      indicatorState: OvalIndicatorState.error,
      instruction: 'Dekatkan wajah Anda.',
      isLivenessSupported: isLivenessSupported,
      livenessPassed: livenessPassed,
    );
  }

  if (primaryFace.width > 0.76 || primaryFace.height > 0.80) {
    return FaceDetectionResult(
      faceCount: 1,
      primaryFace: primaryFace,
      averageLuminance: averageLuminance,
      status: FaceQualityStatus.tooClose,
      indicatorState: OvalIndicatorState.error,
      instruction: 'Jauhkan sedikit wajah Anda.',
      isLivenessSupported: isLivenessSupported,
      livenessPassed: livenessPassed,
    );
  }

  final dx = (primaryFace.centerX - 0.5).abs();
  final dy = (primaryFace.centerY - 0.48).abs();
  final yaw = (primaryFace.headEulerAngleY ?? 0.0).abs();
  final roll = (primaryFace.headEulerAngleZ ?? 0.0).abs();

  if (dx > 0.17 || dy > 0.19 || yaw > 22.0 || roll > 20.0) {
    return FaceDetectionResult(
      faceCount: 1,
      primaryFace: primaryFace,
      averageLuminance: averageLuminance,
      status: FaceQualityStatus.offCenter,
      indicatorState: OvalIndicatorState.error,
      instruction: 'Posisikan wajah di tengah oval.',
      isLivenessSupported: isLivenessSupported,
      livenessPassed: livenessPassed,
    );
  }

  return FaceDetectionResult(
    faceCount: 1,
    primaryFace: primaryFace,
    averageLuminance: averageLuminance,
    status: FaceQualityStatus.ready,
    indicatorState: OvalIndicatorState.ready,
    instruction: 'Posisi wajah sudah tepat. Silakan daftarkan wajah.',
    isLivenessSupported: isLivenessSupported,
    livenessPassed: livenessPassed,
  );
}

/// Hasil proses verifikasi identitas wajah.
class FaceVerificationResult {
  final bool success;
  final double similarity;
  final double threshold;
  final String message;
  final String debugReason;
  final bool isLockedOut;
  final int remainingAttempts;
  final int lockoutRemainingSeconds;

  const FaceVerificationResult({
    required this.success,
    required this.similarity,
    required this.threshold,
    required this.message,
    required this.debugReason,
    this.isLockedOut = false,
    this.remainingAttempts = 0,
    this.lockoutRemainingSeconds = 0,
  });
}

/// Hasil proses pendaftaran template wajah.
class FaceRegistrationResult {
  final bool success;
  final int featureCount;
  final String message;
  final String debugReason;

  const FaceRegistrationResult({
    required this.success,
    required this.featureCount,
    required this.message,
    required this.debugReason,
  });
}
