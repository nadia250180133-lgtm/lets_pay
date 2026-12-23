import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import '../../models/face_models.dart';
import 'face_detector_service.dart';

FaceDetectorService createPlatformFaceDetector() => WebFaceDetectorService();

/// Detektor wajah berbasis analisis citra YCbCr + struktur wajah (simetri & kontras area mata)
/// untuk Flutter Web tanpa bergantung pada package native Android/iOS.
class WebFaceDetectorService implements FaceDetectorService {
  static const int _gridW = 120;
  static const int _gridH = 90;

  @override
  Future<FaceDetectionResult> detectFromImageBytes(
    Uint8List bytes, {
    bool isFrontCamera = true,
  }) async {
    final decoded = img.decodeImage(bytes);
    if (decoded == null || decoded.width == 0 || decoded.height == 0) {
      return FaceDetectionResult.noFace();
    }

    final resized = img.copyResize(
      decoded,
      width: _gridW,
      height: _gridH,
      interpolation: img.Interpolation.linear,
    );

    final luma = List<double>.filled(_gridW * _gridH, 0.0);
    final skinMask = List<bool>.filled(_gridW * _gridH, false);

    double sumLuma = 0;
    for (int y = 0; y < _gridH; y++) {
      for (int x = 0; x < _gridW; x++) {
        final p = resized.getPixel(x, y);
        final r = p.r.toDouble();
        final g = p.g.toDouble();
        final b = p.b.toDouble();

        final yVal = 0.299 * r + 0.587 * g + 0.114 * b;
        final cb = 128.0 - 0.168736 * r - 0.331264 * g + 0.5 * b;
        final cr = 128.0 + 0.5 * r - 0.418688 * g - 0.081312 * b;

        final idx = y * _gridW + x;
        luma[idx] = yVal;
        sumLuma += yVal;

        // Rentang warna kulit YCbCr + aturan RGB agar dinding/latar netral tidak terdeteksi
        final isSkin = yVal > 35 &&
            cb >= 77 &&
            cb <= 129 &&
            cr >= 132 &&
            cr <= 176 &&
            r > g &&
            r > b &&
            (r - math.min(g, b)) > 12;
        skinMask[idx] = isSkin;
      }
    }

    final avgLuminance = sumLuma / (_gridW * _gridH);
    final candidates = _findFaceCandidates(skinMask, luma);

    if (candidates.isEmpty) {
      return evaluateFaceQuality(
        faceCount: 0,
        primaryFace: null,
        averageLuminance: avgLuminance,
        isLivenessSupported: false,
      );
    }

    // Urutkan dari kandidat wajah terbesar
    candidates.sort((a, b) => (b.width * b.height).compareTo(a.width * a.height));

    return evaluateFaceQuality(
      faceCount: candidates.length,
      primaryFace: candidates.first,
      averageLuminance: avgLuminance,
      isLivenessSupported: false,
    );
  }

  List<FaceBox> _findFaceCandidates(List<bool> skinMask, List<double> luma) {
    final visited = List<bool>.filled(_gridW * _gridH, false);
    final blobs = <FaceBox>[];
    final queue = <int>[];

    for (int y = 0; y < _gridH; y++) {
      for (int x = 0; x < _gridW; x++) {
        final startIdx = y * _gridW + x;
        if (!skinMask[startIdx] || visited[startIdx]) continue;

        int minX = x, maxX = x, minY = y, maxY = y;
        int pixelCount = 0;
        queue.clear();
        queue.add(startIdx);
        visited[startIdx] = true;

        int head = 0;
        while (head < queue.length) {
          final curr = queue[head++];
          final cx = curr % _gridW;
          final cy = curr ~/ _gridW;
          pixelCount++;

          if (cx < minX) minX = cx;
          if (cx > maxX) maxX = cx;
          if (cy < minY) minY = cy;
          if (cy > maxY) maxY = cy;

          const dirs = [-1, 1, -_gridW, _gridW];
          for (final d in dirs) {
            final nx = d == -1
                ? cx - 1
                : d == 1
                    ? cx + 1
                    : cx;
            final ny = d == -_gridW
                ? cy - 1
                : d == _gridW
                    ? cy + 1
                    : cy;
            if (nx < 0 || nx >= _gridW || ny < 0 || ny >= _gridH) continue;
            final nIdx = ny * _gridW + nx;
            if (skinMask[nIdx] && !visited[nIdx]) {
              visited[nIdx] = true;
              queue.add(nIdx);
            }
          }
        }

        final boxW = maxX - minX + 1;
        final boxH = maxY - minY + 1;
        final areaNorm = pixelCount / (_gridW * _gridH);
        final fillRatio = pixelCount / (boxW * boxH);
        final aspect = boxW / boxH;

        // Filter ukuran minimal, rasio aspek wajah, dan kepadatan blob
        if (areaNorm < 0.025 || fillRatio < 0.35 || aspect < 0.50 || aspect > 1.45) {
          continue;
        }

        // Validasi struktur internal wajah (varians fitur & kontras mata-pipi + simetri kiri-kanan)
        if (_hasFacialStructure(luma, minX, minY, maxX, maxY)) {
          blobs.add(FaceBox(
            left: (minX / _gridW).clamp(0.0, 1.0),
            top: (minY / _gridH).clamp(0.0, 1.0),
            right: ((maxX + 1) / _gridW).clamp(0.0, 1.0),
            bottom: ((maxY + 1) / _gridH).clamp(0.0, 1.0),
          ));
        }
      }
    }

    return blobs;
  }

  bool _hasFacialStructure(
    List<double> luma,
    int minX,
    int minY,
    int maxX,
    int maxY,
  ) {
    final w = maxX - minX + 1;
    final h = maxY - minY + 1;
    if (w < 12 || h < 14) return false;

    double sum = 0;
    double sumSq = 0;
    int count = 0;

    // Cek varians intensitas di dalam area wajah (menolak permukaan polos)
    for (int y = minY + (h * 0.15).round(); y <= minY + (h * 0.85).round(); y++) {
      for (int x = minX + (w * 0.15).round(); x <= minX + (w * 0.85).round(); x++) {
        final v = luma[y * _gridW + x];
        sum += v;
        sumSq += v * v;
        count++;
      }
    }
    if (count < 16) return false;
    final mean = sum / count;
    final variance = (sumSq / count) - (mean * mean);
    if (variance < 85.0) return false;

    // Cek simetri kiri-kanan pada area tengah wajah
    double symDiff = 0;
    int symCount = 0;
    final midX = minX + w ~/ 2;
    for (int y = minY + (h * 0.22).round(); y <= minY + (h * 0.75).round(); y++) {
      for (int dx = 1; dx < (w * 0.35).round(); dx++) {
        final lx = midX - dx;
        final rx = midX + dx;
        if (lx >= minX && rx <= maxX) {
          symDiff += (luma[y * _gridW + lx] - luma[y * _gridW + rx]).abs();
          symCount++;
        }
      }
    }
    final avgSymDiff = symCount > 0 ? symDiff / symCount : 999.0;
    return avgSymDiff < 42.0;
  }

  @override
  void dispose() {}
}
