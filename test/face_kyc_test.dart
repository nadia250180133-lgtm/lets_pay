import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:lets_pay/models/face_models.dart';
import 'package:lets_pay/services/auth_service.dart';
import 'package:lets_pay/services/face_recognition_service.dart';
import 'package:lets_pay/services/face_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _buildSyntheticFacePng({
  required int seedOffset,
  double brightnessScale = 1.0,
}) {
  final image = img.Image(width: 160, height: 160);
  for (int y = 0; y < 160; y++) {
    for (int x = 0; x < 160; x++) {
      // Latar belakang
      int r = 180, g = 185, b = 195;
      // Area wajah oval
      final dx = (x - 80) / 42.0;
      final dy = (y - 80) / 52.0;
      if (dx * dx + dy * dy <= 1.0) {
        r = 215;
        g = 175;
        b = 148;
        // Mata kiri & kanan (posisi berbeda tergantung seedOffset)
        final eyeY = 66 + (seedOffset % 3) * 4;
        final eyeSpan = 16 + (seedOffset % 2) * 5;
        if (((x - (80 - eyeSpan)).abs() < 6 && (y - eyeY).abs() < 4) ||
            ((x - (80 + eyeSpan)).abs() < 6 && (y - eyeY).abs() < 4)) {
          r = 40;
          g = 35;
          b = 30;
        }
        // Hidung
        if ((x - 80).abs() < (3 + seedOffset % 3) && y > 72 && y < 98) {
          r = 185;
          g = 140;
          b = 115;
        }
        // Mulut
        final mouthY = 108 + (seedOffset % 2) * 5;
        final mouthW = 12 + (seedOffset % 3) * 4;
        if ((x - 80).abs() < mouthW && (y - mouthY).abs() < 3) {
          r = 145;
          g = 75;
          b = 75;
        }
      }
      final cr = (r * brightnessScale).round().clamp(0, 255);
      final cg = (g * brightnessScale).round().clamp(0, 255);
      final cb = (b * brightnessScale).round().clamp(0, 255);
      image.setPixelRgba(x, y, cr, cg, cb, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Face Quality Evaluation', () {
    test('returns expected instructions and oval states', () {
      final noFace = evaluateFaceQuality(
        faceCount: 0,
        primaryFace: null,
        averageLuminance: 120,
      );
      expect(noFace.status, FaceQualityStatus.noFace);
      expect(noFace.indicatorState, OvalIndicatorState.neutral);
      expect(noFace.instruction, 'Arahkan wajah Anda ke kamera.');

      final multi = evaluateFaceQuality(
        faceCount: 2,
        primaryFace: const FaceBox(left: 0.3, top: 0.25, right: 0.7, bottom: 0.75),
        averageLuminance: 120,
      );
      expect(multi.status, FaceQualityStatus.multipleFaces);
      expect(multi.indicatorState, OvalIndicatorState.error);
      expect(multi.instruction, 'Pastikan hanya satu wajah yang terlihat.');

      final lowLight = evaluateFaceQuality(
        faceCount: 1,
        primaryFace: const FaceBox(left: 0.3, top: 0.25, right: 0.7, bottom: 0.75),
        averageLuminance: 25,
      );
      expect(lowLight.status, FaceQualityStatus.lowLight);
      expect(lowLight.indicatorState, OvalIndicatorState.error);

      final tooFar = evaluateFaceQuality(
        faceCount: 1,
        primaryFace: const FaceBox(left: 0.45, top: 0.42, right: 0.55, bottom: 0.55),
        averageLuminance: 120,
      );
      expect(tooFar.status, FaceQualityStatus.tooFar);
      expect(tooFar.instruction, 'Dekatkan wajah Anda.');

      final tooClose = evaluateFaceQuality(
        faceCount: 1,
        primaryFace: const FaceBox(left: 0.05, top: 0.05, right: 0.95, bottom: 0.95),
        averageLuminance: 120,
      );
      expect(tooClose.status, FaceQualityStatus.tooClose);
      expect(tooClose.instruction, 'Jauhkan sedikit wajah Anda.');

      final offCenter = evaluateFaceQuality(
        faceCount: 1,
        primaryFace: const FaceBox(left: 0.05, top: 0.25, right: 0.45, bottom: 0.72),
        averageLuminance: 120,
      );
      expect(offCenter.status, FaceQualityStatus.offCenter);
      expect(offCenter.instruction, 'Posisikan wajah di tengah oval.');

      final ready = evaluateFaceQuality(
        faceCount: 1,
        primaryFace: const FaceBox(left: 0.28, top: 0.20, right: 0.72, bottom: 0.76),
        averageLuminance: 135,
      );
      expect(ready.status, FaceQualityStatus.ready);
      expect(ready.indicatorState, OvalIndicatorState.ready);
      expect(ready.instruction, 'Posisi wajah sudah tepat. Silakan daftarkan wajah.');
    });
  });

  group('Face Recognition & Encrypted Storage', () {
    test('extracts 688-dim embedding and distinguishes same vs different face', () {
      const box = FaceBox(left: 0.24, top: 0.18, right: 0.76, bottom: 0.82);
      final personA1 = _buildSyntheticFacePng(seedOffset: 0, brightnessScale: 1.0);
      final personA2 = _buildSyntheticFacePng(seedOffset: 0, brightnessScale: 0.75);
      final personB = _buildSyntheticFacePng(seedOffset: 5, brightnessScale: 1.0);

      final embA1 = FaceRecognitionService.extractEmbedding(personA1, box)!;
      final embA2 = FaceRecognitionService.extractEmbedding(personA2, box)!;
      final embB = FaceRecognitionService.extractEmbedding(personB, box)!;

      expect(embA1.length, FaceRecognitionService.featureVectorLength);
      final simSame = FaceRecognitionService.cosineSimilarity(embA1, embA2);
      final simDiff = FaceRecognitionService.cosineSimilarity(embA1, embB);

      expect(simSame, greaterThanOrEqualTo(FaceRecognitionService.similarityThreshold));
      expect(simSame, greaterThan(simDiff));
    });

    test('persists encrypted template per normalized account across logout and enforces lockout', () async {
      SharedPreferences.setMockInitialValues({});
      final userA = UserModel(name: 'Nadia', email: 'Nadia@Example.com ', phone: '081234567890');
      final userALower = UserModel(name: 'Nadia', email: 'nadia@example.com', phone: '081234567890');
      final userB = UserModel(name: 'Budi', email: 'budi@example.com', phone: '089876543210');

      final embedding = List<double>.filled(
        FaceRecognitionService.featureVectorLength,
        0.038,
      );

      final saved = await FaceStorageService.saveFaceTemplate(user: userA, embedding: embedding);
      expect(saved, isTrue);

      // Simulasi logout (hanya hapus sesi, bukan template wajah)
      await AuthService.logout();

      // Login kembali dengan email kapitalisasi berbeda tetap terbaca
      final loaded = await FaceStorageService.getFaceTemplate(userALower);
      expect(loaded, isNotNull);
      expect(loaded!.featureCount, FaceRecognitionService.featureVectorLength);

      // Akun lain tidak boleh memiliki template milik userA
      expect(await FaceStorageService.hasRegisteredFace(userB), isFalse);

      // Uji lockout setelah 5 percobaan gagal
      for (int i = 0; i < 4; i++) {
        final res = await FaceStorageService.recordFailedAttempt(userALower);
        expect(res.isLockedOut, isFalse);
      }
      final fifth = await FaceStorageService.recordFailedAttempt(userALower);
      expect(fifth.isLockedOut, isTrue);
      expect(fifth.lockoutRemainingSeconds, greaterThan(0));

      // Hapus data wajah
      await FaceStorageService.deleteFaceTemplate(userALower);
      expect(await FaceStorageService.hasRegisteredFace(userALower), isFalse);
    });
  });
}
