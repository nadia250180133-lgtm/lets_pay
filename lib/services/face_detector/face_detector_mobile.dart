import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import '../../models/face_models.dart';
import 'face_detector_service.dart';

FaceDetectorService createPlatformFaceDetector() => MobileFaceDetectorService();

class MobileFaceDetectorService implements FaceDetectorService {
  final FaceDetector _detector = FaceDetector(
    options: FaceDetectorOptions(
      enableLandmarks: true,
      enableClassification: true,
      enableTracking: false,
      minFaceSize: 0.15,
      performanceMode: FaceDetectorMode.accurate,
    ),
  );

  @override
  Future<FaceDetectionResult> detectFromImageBytes(
    Uint8List bytes, {
    bool isFrontCamera = true,
  }) async {
    final decoded = img.decodeImage(bytes);
    if (decoded == null || decoded.width == 0 || decoded.height == 0) {
      return FaceDetectionResult.noFace();
    }

    final avgLuminance = _computeAverageLuminance(decoded);
    final tempFile = File(
      '${Directory.systemTemp.path}/lets_pay_face_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );

    try {
      await tempFile.writeAsBytes(bytes, flush: true);
      final inputImage = InputImage.fromFilePath(tempFile.path);
      final faces = await _detector.processImage(inputImage);

      if (faces.isEmpty) {
        return evaluateFaceQuality(
          faceCount: 0,
          primaryFace: null,
          averageLuminance: avgLuminance,
          isLivenessSupported: true,
        );
      }

      // Sort by largest bounding box area
      faces.sort((a, b) {
        final areaA = a.boundingBox.width * a.boundingBox.height;
        final areaB = b.boundingBox.width * b.boundingBox.height;
        return areaB.compareTo(areaA);
      });

      final primary = faces.first;
      final w = decoded.width.toDouble();
      final h = decoded.height.toDouble();
      final box = primary.boundingBox;

      Offset? normalizeLandmark(FaceLandmarkType type) {
        final lm = primary.landmarks[type];
        if (lm == null) return null;
        return Offset(
          (lm.position.x / w).clamp(0.0, 1.0),
          (lm.position.y / h).clamp(0.0, 1.0),
        );
      }

      final faceBox = FaceBox(
        left: (box.left / w).clamp(0.0, 1.0),
        top: (box.top / h).clamp(0.0, 1.0),
        right: (box.right / w).clamp(0.0, 1.0),
        bottom: (box.bottom / h).clamp(0.0, 1.0),
        leftEye: normalizeLandmark(FaceLandmarkType.leftEye),
        rightEye: normalizeLandmark(FaceLandmarkType.rightEye),
        mouthCenter: normalizeLandmark(FaceLandmarkType.bottomMouth),
        leftEyeOpenProbability: primary.leftEyeOpenProbability,
        rightEyeOpenProbability: primary.rightEyeOpenProbability,
        headEulerAngleY: primary.headEulerAngleY,
        headEulerAngleZ: primary.headEulerAngleZ,
      );

      final eyeOpenOk = (primary.leftEyeOpenProbability ?? 1.0) > 0.15 ||
          (primary.rightEyeOpenProbability ?? 1.0) > 0.15;

      return evaluateFaceQuality(
        faceCount: faces.length,
        primaryFace: faceBox,
        averageLuminance: avgLuminance,
        isLivenessSupported: true,
        livenessPassed: eyeOpenOk,
      );
    } finally {
      if (await tempFile.exists()) {
        await tempFile.delete().catchError((_) => tempFile);
      }
    }
  }

  double _computeAverageLuminance(img.Image image) {
    final thumb = img.copyResize(image, width: 48, height: 48);
    double sum = 0;
    int count = 0;
    for (int y = 8; y < 40; y++) {
      for (int x = 8; x < 40; x++) {
        final p = thumb.getPixel(x, y);
        sum += 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
        count++;
      }
    }
    return count > 0 ? sum / count : 128.0;
  }

  @override
  void dispose() {
    _detector.close();
  }
}
