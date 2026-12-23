import 'dart:typed_data';
import '../../models/face_models.dart';
import 'face_detector_stub.dart'
    if (dart.library.io) 'face_detector_mobile.dart'
    if (dart.library.js_interop) 'face_detector_web.dart';

abstract class FaceDetectorService {
  factory FaceDetectorService() => createPlatformFaceDetector();

  Future<FaceDetectionResult> detectFromImageBytes(
    Uint8List bytes, {
    bool isFrontCamera = true,
  });

  void dispose();
}
