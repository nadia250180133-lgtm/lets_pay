import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/face_models.dart';
import '../services/auth_service.dart';
import '../services/face_detector/face_detector_service.dart';
import '../services/face_kyc_service.dart';
import '../services/face_storage_service.dart';
import '../widgets/face_camera_oval.dart';

class FaceRegistrationPage extends StatefulWidget {
  final UserModel user;
  final bool isFromLoginFlow;

  const FaceRegistrationPage({
    super.key,
    required this.user,
    this.isFromLoginFlow = false,
  });

  @override
  State<FaceRegistrationPage> createState() => _FaceRegistrationPageState();
}

class _FaceRegistrationPageState extends State<FaceRegistrationPage> {
  final FaceDetectorService _faceDetector = FaceDetectorService();

  CameraController? _cameraController;
  Timer? _detectionTimer;
  bool _isInitializingCamera = true;
  bool _isDetectingFrame = false;
  bool _isSubmitting = false;
  bool _hasExistingFace = false;
  String? _cameraError;
  String? _statusMessage;
  bool _statusIsError = false;

  FaceDetectionResult _detection = FaceDetectionResult.noFace();

  @override
  void initState() {
    super.initState();
    _checkExistingRegistration();
    _initCamera();
  }

  @override
  void dispose() {
    _detectionTimer?.cancel();
    _cameraController?.dispose();
    _faceDetector.dispose();
    super.dispose();
  }

  Future<void> _checkExistingRegistration() async {
    final exists = await FaceStorageService.hasRegisteredFace(widget.user);
    if (mounted) {
      setState(() => _hasExistingFace = exists);
    }
  }

  Future<void> _initCamera() async {
    _detectionTimer?.cancel();
    await _cameraController?.dispose();
    _cameraController = null;

    if (!mounted) return;
    setState(() {
      _isInitializingCamera = true;
      _cameraError = null;
      _detection = FaceDetectionResult.noFace();
    });

    final result = await FaceKycService.initializeFrontCamera();
    if (!mounted) {
      await result.controller?.dispose();
      return;
    }

    if (result.controller != null) {
      debugPrint(
        '[KYC-Register] Kamera depan berhasil diinisialisasi untuk ${FaceStorageService.normalizeAccountKey(widget.user)}',
      );
      setState(() {
        _cameraController = result.controller;
        _isInitializingCamera = false;
      });
      _startRealtimeDetection();
    } else {
      setState(() {
        _isInitializingCamera = false;
        _cameraError = result.errorMessage ?? 'Kamera tidak tersedia.';
      });
    }
  }

  void _startRealtimeDetection() {
    _detectionTimer?.cancel();
    _detectionTimer = Timer.periodic(const Duration(milliseconds: 480), (_) {
      _detectCurrentFrame();
    });
  }

  Future<void> _detectCurrentFrame() async {
    final controller = _cameraController;
    if (!mounted ||
        _isDetectingFrame ||
        _isSubmitting ||
        controller == null ||
        !controller.value.isInitialized ||
        controller.value.isTakingPicture) {
      return;
    }

    _isDetectingFrame = true;
    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      final result = await _faceDetector.detectFromImageBytes(bytes);

      if (mounted && !_isSubmitting) {
        setState(() => _detection = result);
      }
    } catch (e) {
      debugPrint('[KYC-Register] Error deteksi frame real-time: $e');
    } finally {
      _isDetectingFrame = false;
    }
  }

  Future<void> _handleRegisterFace() async {
    final controller = _cameraController;
    if (_isSubmitting ||
        controller == null ||
        !controller.value.isInitialized ||
        !_detection.isReady) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _statusMessage = 'Sedang memproses wajah Anda...';
      _statusIsError = false;
    });

    try {
      // Tunggu jika takePicture dari deteksi real-time sedang berjalan
      while (controller.value.isTakingPicture) {
        await Future.delayed(const Duration(milliseconds: 40));
      }

      final file1 = await controller.takePicture();
      final bytes1 = await file1.readAsBytes();

      await Future.delayed(const Duration(milliseconds: 220));

      Uint8List? bytes2;
      if (controller.value.isInitialized && !controller.value.isTakingPicture) {
        final file2 = await controller.takePicture();
        bytes2 = await file2.readAsBytes();
      }

      final result = await FaceKycService.registerFace(
        user: widget.user,
        primaryFrame: bytes1,
        secondaryFrame: bytes2,
        detector: _faceDetector,
      );

      if (!mounted) return;

      if (result.success) {
        setState(() {
          _isSubmitting = false;
          _hasExistingFace = true;
          _statusMessage = result.message;
          _statusIsError = false;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.message,
              style: GoogleFonts.poppins(color: Colors.white, fontSize: 13),
            ),
            backgroundColor: const Color(0xFF16A34A),
            behavior: SnackBarBehavior.floating,
          ),
        );

        await Future.delayed(const Duration(milliseconds: 900));
        if (mounted) {
          Navigator.of(context).pop(true);
        }
      } else {
        setState(() {
          _isSubmitting = false;
          _statusMessage = result.message;
          _statusIsError = true;
        });
      }
    } catch (e) {
      debugPrint('[KYC-Register] Gagal proses pendaftaran: $e');
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _statusMessage = 'Pendaftaran wajah gagal. Silakan coba kembali.';
          _statusIsError = true;
        });
      }
    }
  }

  Future<void> _confirmDeleteFaceData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Hapus Data Wajah?',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 17),
        ),
        content: Text(
          'Template wajah untuk akun ini akan dihapus. Anda perlu mendaftarkan wajah kembali sebelum login berikutnya.',
          style: GoogleFonts.poppins(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Batal', style: GoogleFonts.poppins()),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            child: Text('Hapus', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await FaceStorageService.deleteFaceTemplate(widget.user);
      if (!mounted) return;
      setState(() {
        _hasExistingFace = false;
        _statusMessage = 'Data wajah berhasil dihapus.';
        _statusIsError = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit = !_isSubmitting &&
        _cameraError == null &&
        _cameraController != null &&
        _cameraController!.value.isInitialized &&
        _detection.isReady;

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF0E153A),
              Color(0xFF1A2B6D),
              Color(0xFF28429B),
            ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight - 32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        children: [
                          // Header
                          Row(
                            children: [
                              IconButton(
                                onPressed: _isSubmitting
                                    ? null
                                    : () => Navigator.of(context).pop(false),
                                icon: const Icon(Icons.arrow_back, color: Colors.white),
                                tooltip: 'Kembali',
                              ),
                              Expanded(
                                child: Column(
                                  children: [
                                    Text(
                                      "LET'S PAY",
                                      style: GoogleFonts.poppins(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                        letterSpacing: 1.5,
                                      ),
                                    ),
                                    Text(
                                      _hasExistingFace
                                          ? 'Daftar Ulang Wajah'
                                          : 'Pendaftaran Wajah',
                                      style: GoogleFonts.poppins(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white.withValues(alpha: 0.9),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 48),
                            ],
                          ),

                          const SizedBox(height: 16),

                          // Indikator instruksi dinamis (1 instruksi sesuai kondisi saat ini)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _detection.indicatorState == OvalIndicatorState.ready
                                    ? const Color(0xFF22C55E).withValues(alpha: 0.7)
                                    : _detection.indicatorState == OvalIndicatorState.error
                                        ? const Color(0xFFEF4444).withValues(alpha: 0.7)
                                        : Colors.white24,
                              ),
                            ),
                            child: Text(
                              _statusMessage ?? _detection.instruction,
                              textAlign: TextAlign.center,
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: _statusIsError
                                    ? const Color(0xFFFCA5A5)
                                    : Colors.white,
                              ),
                            ),
                          ),

                          const SizedBox(height: 22),

                          // Kamera dengan bingkai oval
                          FaceCameraOval(
                            controller: _cameraController,
                            isInitializing: _isInitializingCamera,
                            cameraError: _cameraError,
                            indicatorState: _detection.indicatorState,
                            isScanning: _isSubmitting,
                            onRetryCamera: _initCamera,
                          ),

                          const SizedBox(height: 24),

                          // Tombol Daftarkan Wajah
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: ElevatedButton(
                              onPressed: canSubmit ? _handleRegisterFace : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF3B82F6),
                                disabledBackgroundColor:
                                    Colors.white.withValues(alpha: 0.18),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(26),
                                ),
                                elevation: canSubmit ? 6 : 0,
                              ),
                              child: _isSubmitting
                                  ? Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            color: Colors.white,
                                            strokeWidth: 2.4,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Text(
                                          'Sedang memproses...',
                                          style: GoogleFonts.poppins(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    )
                                  : Text(
                                      _hasExistingFace
                                          ? 'Daftar Ulang Wajah'
                                          : 'Daftarkan Wajah',
                                      style: GoogleFonts.poppins(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                          ),

                          if (_hasExistingFace && !widget.isFromLoginFlow) ...[
                            const SizedBox(height: 12),
                            TextButton.icon(
                              onPressed: _isSubmitting ? null : _confirmDeleteFaceData,
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: Color(0xFFFCA5A5),
                                size: 20,
                              ),
                              label: Text(
                                'Hapus Data Wajah',
                                style: GoogleFonts.poppins(
                                  color: const Color(0xFFFCA5A5),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),

                      // Informasi privasi di bagian bawah
                      Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.verified_user_outlined,
                              color: Colors.white60,
                              size: 16,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Data fitur wajah Anda dienkripsi dan tidak disimpan sebagai foto mentah.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
