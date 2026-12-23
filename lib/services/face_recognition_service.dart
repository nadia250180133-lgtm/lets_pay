import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import '../models/face_models.dart';

/// Layanan ekstraksi fitur & pencocokan identitas wajah yang identik untuk
/// proses pendaftaran (registerFace) dan verifikasi (verifyFace) di Android & Web.
class FaceRecognitionService {
  FaceRecognitionService._();

  /// Ambang batas Cosine Similarity yang dikalibrasi untuk DoG + LBP + HOG + Chroma.
  static const double similarityThreshold = 0.74;

  /// Jumlah dimensi vektor fitur yang diekstrak secara konsisten.
  static const int featureVectorLength = 688;

  /// Ekstrak vektor fitur wajah ternormalisasi L2 (688 dimensi) dari byte gambar + FaceBox.
  static List<double>? extractEmbedding(Uint8List imageBytes, FaceBox faceBox) {
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null || decoded.width < 16 || decoded.height < 16) {
      return null;
    }

    final crop = _cropCanonicalFace(decoded, faceBox);
    if (crop == null) return null;

    const size = 64;
    final face64 = img.copyResize(
      crop,
      width: size,
      height: size,
      interpolation: img.Interpolation.cubic,
    );

    // 1. Konversi ke luminansi & normalisasi pencahayaan (Difference-of-Gaussians + Z-score)
    final luma = List<double>.filled(size * size, 0.0);
    for (int y = 0; y < size; y++) {
      for (int x = 0; x < size; x++) {
        final p = face64.getPixel(x, y);
        luma[y * size + x] = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
      }
    }

    final g1 = _boxBlur(luma, size, size, 1);
    final g2 = _boxBlur(luma, size, size, 3);
    final dog = List<double>.filled(size * size, 0.0);
    double sum = 0.0;
    for (int i = 0; i < dog.length; i++) {
      dog[i] = g1[i] - g2[i];
      sum += dog[i];
    }
    final mean = sum / dog.length;
    double varSum = 0.0;
    for (int i = 0; i < dog.length; i++) {
      final d = dog[i] - mean;
      varSum += d * d;
    }
    final std = math.sqrt(varSum / dog.length).clamp(1e-5, double.infinity);

    final normDog = List<double>.filled(size * size, 0.0);
    for (int i = 0; i < dog.length; i++) {
      final z = ((dog[i] - mean) / std).clamp(-3.0, 3.0);
      normDog[i] = (z + 3.0) / 6.0; // [0.0, 1.0]
    }

    final features = <double>[];

    // 2. Part A: Spatial DoG Geometry 16x16 (256 dims)
    for (int by = 0; by < 16; by++) {
      for (int bx = 0; bx < 16; bx++) {
        double cellSum = 0.0;
        for (int dy = 0; dy < 4; dy++) {
          for (int dx = 0; dx < 4; dx++) {
            cellSum += normDog[(by * 4 + dy) * size + (bx * 4 + dx)];
          }
        }
        features.add((cellSum / 16.0) - 0.5);
      }
    }

    // 3. Part B: 4x4 Grid Compact LBP Histogram (16 cells * 16 bins = 256 dims)
    for (int cy = 0; cy < 4; cy++) {
      for (int cx = 0; cx < 4; cx++) {
        final hist = List<double>.filled(16, 0.0);
        final yStart = (cy * 16).clamp(1, size - 2);
        final yEnd = ((cy + 1) * 16).clamp(1, size - 1);
        final xStart = (cx * 16).clamp(1, size - 2);
        final xEnd = ((cx + 1) * 16).clamp(1, size - 1);

        for (int y = yStart; y < yEnd; y++) {
          for (int x = xStart; x < xEnd; x++) {
            final center = normDog[y * size + x];
            int code = 0;
            if (normDog[(y - 1) * size + (x - 1)] >= center) code |= 1;
            if (normDog[(y - 1) * size + x] >= center) code |= 2;
            if (normDog[(y - 1) * size + (x + 1)] >= center) code |= 4;
            if (normDog[y * size + (x + 1)] >= center) code |= 8;
            if (normDog[(y + 1) * size + (x + 1)] >= center) code |= 16;
            if (normDog[(y + 1) * size + x] >= center) code |= 32;
            if (normDog[(y + 1) * size + (x - 1)] >= center) code |= 64;
            if (normDog[y * size + (x - 1)] >= center) code |= 128;

            final bin = _mapLbpTo16Bin(code);
            hist[bin] += 1.0;
          }
        }
        _l2NormalizeInPlace(hist);
        features.addAll(hist.map((v) => v * 0.85));
      }
    }

    // 4. Part C: 4x4 Grid HOG (16 cells * 8 orientation bins = 128 dims)
    for (int cy = 0; cy < 4; cy++) {
      for (int cx = 0; cx < 4; cx++) {
        final hog = List<double>.filled(8, 0.0);
        final yStart = (cy * 16).clamp(1, size - 2);
        final yEnd = ((cy + 1) * 16).clamp(1, size - 1);
        final xStart = (cx * 16).clamp(1, size - 2);
        final xEnd = ((cx + 1) * 16).clamp(1, size - 1);

        for (int y = yStart; y < yEnd; y++) {
          for (int x = xStart; x < xEnd; x++) {
            final gx = normDog[y * size + (x + 1)] - normDog[y * size + (x - 1)];
            final gy = normDog[(y + 1) * size + x] - normDog[(y - 1) * size + x];
            final mag = math.sqrt(gx * gx + gy * gy);
            var angle = math.atan2(gy, gx) * (180.0 / math.pi);
            if (angle < 0) angle += 180.0;
            final bin = ((angle / 180.0) * 8.0).floor().clamp(0, 7);
            hog[bin] += mag;
          }
        }
        _l2NormalizeInPlace(hog);
        features.addAll(hog.map((v) => v * 0.85));
      }
    }

    // 5. Part D: 3-Band Normalized Chroma Cb/Cr (48 dims) untuk membedakan rona kulit/bibir
    for (int band = 0; band < 3; band++) {
      final chromaHist = List<double>.filled(16, 0.0);
      final yStart = (band * 21).clamp(0, size - 1);
      final yEnd = ((band + 1) * 21).clamp(1, size);
      for (int y = yStart; y < yEnd; y++) {
        for (int x = 8; x < size - 8; x++) {
          final p = face64.getPixel(x, y);
          final r = p.r.toDouble();
          final g = p.g.toDouble();
          final b = p.b.toDouble();
          final cb = (128.0 - 0.168736 * r - 0.331264 * g + 0.5 * b).clamp(70.0, 140.0);
          final cr = (128.0 + 0.5 * r - 0.418688 * g - 0.081312 * b).clamp(120.0, 190.0);
          final cbBin = (((cb - 70.0) / 70.0) * 7.99).floor().clamp(0, 7);
          final crBin = (((cr - 120.0) / 70.0) * 7.99).floor().clamp(0, 7);
          chromaHist[cbBin] += 1.0;
          chromaHist[8 + crBin] += 1.0;
        }
      }
      _l2NormalizeInPlace(chromaHist);
      features.addAll(chromaHist.map((v) => v * 0.35));
    }

    _l2NormalizeInPlace(features);
    return features;
  }

  /// Gabungkan beberapa sampel embedding wajah menjadi satu template rata-rata ternormalisasi L2.
  static List<double>? buildAveragedTemplate(List<List<double>> samples) {
    if (samples.isEmpty) return null;
    final len = samples.first.length;
    if (len != featureVectorLength) return null;

    final avg = List<double>.filled(len, 0.0);
    for (final s in samples) {
      if (s.length != len) return null;
      for (int i = 0; i < len; i++) {
        avg[i] += s[i];
      }
    }
    _l2NormalizeInPlace(avg);
    return avg;
  }

  /// Hitung Cosine Similarity antara dua embedding ternormalisasi L2.
  static double cosineSimilarity(List<double> a, List<double> b) {
    if (a.length != b.length || a.isEmpty) return 0.0;
    double dot = 0.0;
    double normA = 0.0;
    double normB = 0.0;
    for (int i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    final denom = math.sqrt(normA) * math.sqrt(normB);
    if (denom <= 1e-9) return 0.0;
    return (dot / denom).clamp(-1.0, 1.0);
  }

  /// Cek perbedaan antar-frame (Mean Absolute Difference) untuk mendeteksi gambar statis/beku.
  static double computeFrameDifference(Uint8List frameA, Uint8List frameB) {
    final imgA = img.decodeImage(frameA);
    final imgB = img.decodeImage(frameB);
    if (imgA == null || imgB == null) return 0.0;

    final smallA = img.copyResize(imgA, width: 48, height: 48);
    final smallB = img.copyResize(imgB, width: 48, height: 48);
    double diffSum = 0.0;
    int count = 0;
    for (int y = 8; y < 40; y++) {
      for (int x = 8; x < 40; x++) {
        final pa = smallA.getPixel(x, y);
        final pb = smallB.getPixel(x, y);
        final la = 0.299 * pa.r + 0.587 * pa.g + 0.114 * pa.b;
        final lb = 0.299 * pb.r + 0.587 * pb.g + 0.114 * pb.b;
        diffSum += (la - lb).abs();
        count++;
      }
    }
    return count > 0 ? diffSum / count : 0.0;
  }

  static img.Image? _cropCanonicalFace(img.Image source, FaceBox box) {
    final w = source.width;
    final h = source.height;

    // Fokus ke area dalam wajah (mengurangi rambut, telinga, dan latar belakang)
    final boxW = (box.right - box.left) * w;
    final boxH = (box.bottom - box.top) * h;
    if (boxW < 16 || boxH < 16) return null;

    double cx = box.centerX * w;
    double cy = box.centerY * h;

    // Jika landmark mata tersedia (Android ML Kit), sejajarkan pusat horizontal ke titik tengah mata
    if (box.leftEye != null && box.rightEye != null) {
      cx = ((box.leftEye!.dx + box.rightEye!.dx) / 2.0) * w;
    }

    final cropW = (boxW * 0.74).round().clamp(16, w);
    final cropH = (boxH * 0.80).round().clamp(16, h);
    final left = (cx - cropW / 2.0).round().clamp(0, w - cropW);
    final top = (cy - cropH * 0.48).round().clamp(0, h - cropH);

    return img.copyCrop(
      source,
      x: left,
      y: top,
      width: cropW,
      height: cropH,
    );
  }

  static List<double> _boxBlur(List<double> src, int w, int h, int radius) {
    final out = List<double>.filled(w * h, 0.0);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        double sum = 0.0;
        int count = 0;
        final y0 = math.max(0, y - radius);
        final y1 = math.min(h - 1, y + radius);
        final x0 = math.max(0, x - radius);
        final x1 = math.min(w - 1, x + radius);
        for (int yy = y0; yy <= y1; yy++) {
          for (int xx = x0; xx <= x1; xx++) {
            sum += src[yy * w + xx];
            count++;
          }
        }
        out[y * w + x] = sum / count;
      }
    }
    return out;
  }

  static int _mapLbpTo16Bin(int code) {
    // Hitung jumlah bit aktif (0..8) dan transisi bit untuk pengelompokan kompak
    int ones = 0;
    int transitions = 0;
    for (int i = 0; i < 8; i++) {
      final b1 = (code >> i) & 1;
      final b2 = (code >> ((i + 1) % 8)) & 1;
      ones += b1;
      if (b1 != b2) transitions++;
    }
    if (transitions <= 2) {
      return ones.clamp(0, 8);
    }
    return 9 + ((code % 7));
  }

  static void _l2NormalizeInPlace(List<double> vec) {
    double sumSq = 0.0;
    for (final v in vec) {
      sumSq += v * v;
    }
    final norm = math.sqrt(sumSq);
    if (norm <= 1e-9) return;
    for (int i = 0; i < vec.length; i++) {
      vec[i] /= norm;
    }
  }
}
