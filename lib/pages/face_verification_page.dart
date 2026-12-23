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
import 'dashboard_page.dart';
import 'face_registration_page.dart';
import 'login_page.dart';

class FaceVerificationPage extends StatefulWidget {
  final UserModel user;
  final bool rememberMe;

  const FaceVerificationPage({
    super.key,
    required this.user,
    this.rememberMe = false,
  });

  @override
  State<FaceVerificationPage> createState() => _FaceVerificationPageState();
}

class _FaceVerificationPageState extends State<FaceVerificationPage> {
  final FaceDetectorService _faceDetector = FaceDetectorService();

  CameraController? _cameraController;
  Timer? _detectionTimer;
  Timer? _lockoutTimer;

  bool _isCheckingTemplate = true;
  bool _hasRegisteredFace = false;
  bool _isInitializingCamera = false;
  bool _isDetectingFrame = false;
  bool _isVerifying = false;
  bool _isSuccess = false;
  bool _isLockedOut = false;
  int _lockoutRemaining = 0;

  String? _cameraError;
  String? _feedbackMessage;
  bool _feedbackIsError = false;
  FaceDetectionResult _detection = FaceDetectionResult.noFace();

  @override
  void initState() {
    super.initState();
    _loadFaceStatusAndInit();
  }

  @override
  void dispose() {
    _detectionTimer?.cancel();
    _lockoutTimer?.cancel();
    _cameraController?.dispose();
    _faceDetector.dispose();
    super.dispose();
  }

  Future<void> _loadFaceStatusAndInit() async {
    setState(() {
      _isCheckingTemplate = true;
      _feedbackMessage = null;
    });

    final account = FaceStorageService.normalizeAccountKey(widget.user);
    final hasFace = await FaceStorageService.hasRegisteredFace(widget.user);
    final lockStatus = await FaceStorageService.getLockoutStatus(widget.user);

    debugPrint(
      '[KYC-VerifyPage] Status wajah akun=$account | terdaftar=$hasFace | lockout=${lockStatus.isLockedOut}',
    );

    if (!mounted) return;
    setState(() {
      _isCheckingTemplate = false;
      _hasRegisteredFace = hasFace;
      _isLockedOut = lockStatus.isLockedOut;
      _lockoutRemaining = lockStatus.lockoutRemainingSeconds;
    });

    if (lockStatus.isLockedOut) {
      _startLockoutCountdown(lockStatus.lockoutRemainingSeconds);
    }

    if (hasFace) {
      await _initCamera();
    }
  }

  void _startLockoutCountdown(int seconds) {
    _lockoutTimer?.cancel();
    setState(() {
      _isLockedOut = true;
      _lockoutRemaining = seconds;
    });

    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_lockoutRemaining <= 1) {
        timer.cancel();
        setState(() {
          _isLockedOut = false;
          _lockoutRemaining = 0;
          _feedbackMessage = null;
        });
      } else {
        setState(() => _lockoutRemaining--);
      }
    });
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
        '[KYC-VerifyPage] Kamera depan diinisialisasi untuk ${FaceStorageService.normalizeAccountKey(widget.user)}',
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
    _detectionTimer = Timer.periodic(const Duration(milliseconds: 520), (_) {
      _detectCurrentFrame();
    });
  }

  Future<void> _detectCurrentFrame() async {
    final controller = _cameraController;
    if (!mounted ||
        _isDetectingFrame ||
        _isVerifying ||
        _isSuccess ||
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

      if (mounted && !_isVerifying && !_isSuccess) {
        setState(() => _detection = result);
      }
    } catch (e) {
      debugPrint('[KYC-VerifyPage] Error deteksi real-time: $e');
    } finally {
      _isDetectingFrame = false;
    }
  }

  Future<void> _handleVerify() async {
    final controller = _cameraController;
    if (_isVerifying ||
        _isLockedOut ||
        _isSuccess ||
        controller == null ||
        !controller.value.isInitialized) {
      return;
    }

    setState(() {
      _isVerifying = true;
      _feedbackMessage = 'Memindai dan mencocokkan wajah...';
      _feedbackIsError = false;
    });

    try {
      while (controller.value.isTakingPicture) {
        await Future.delayed(const Duration(milliseconds: 40));
      }

      final file1 = await controller.takePicture();
      final bytes1 = await file1.readAsBytes();

      await Future.delayed(const Duration(milliseconds: 280));

      Uint8List? bytes2;
      if (controller.value.isInitialized && !controller.value.isTakingPicture) {
        final file2 = await controller.takePicture();
        bytes2 = await file2.readAsBytes();
      }

      final result = await FaceKycService.verifyFace(
        user: widget.user,
        primaryFrame: bytes1,
        secondFrame: bytes2,
        detector: _faceDetector,
      );

      if (!mounted) return;

      if (result.success) {
        setState(() {
          _isVerifying = false;
          _isSuccess = true;
          _feedbackMessage = result.message;
          _feedbackIsError = false;
        });

        UserSession.setSession(
          name: widget.user.name,
          account: widget.user.accountNumber,
          balance: widget.user.balance,
        );
        UserSession.rememberMe = widget.rememberMe;

        await Future.delayed(const Duration(milliseconds: 900));
        if (!mounted) return;

        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (context) => DashboardPage(
              userName: widget.user.name,
              accountNumber: widget.user.accountNumber,
              balance: UserSession.formatRupiah(widget.user.balance),
            ),
          ),
          (route) => false,
        );
      } else {
        setState(() {
          _isVerifying = false;
          _feedbackMessage = result.message;
          _feedbackIsError = true;
        });

        if (result.isLockedOut) {
          _startLockoutCountdown(result.lockoutRemainingSeconds);
        }
      }
    } catch (e) {
      debugPrint('[KYC-VerifyPage] Exception verifikasi: $e');
      if (mounted) {
        setState(() {
          _isVerifying = false;
          _feedbackMessage = 'Proses verifikasi gagal. Silakan coba kembali.';
          _feedbackIsError = true;
        });
      }
    }
  }

  Future<void> _goToFaceRegistration() async {
    _detectionTimer?.cancel();
    await _cameraController?.dispose();
    _cameraController = null;

    if (!mounted) return;
    final registered = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => FaceRegistrationPage(
          user: widget.user,
          isFromLoginFlow: true,
        ),
      ),
    );

    if (mounted && registered == true) {
      await _loadFaceStatusAndInit();
    } else if (mounted && _hasRegisteredFace) {
      await _initCamera();
    }
  }

  Future<void> _handleBackCancel() async {
    // Batalkan sesi login sementara agar pengguna tidak dapat melewati tahap 2FA
    await AuthService.logout();
    if (mounted && Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  Future<void> _showPinFallbackDialog() async {
    final pinController = TextEditingController();
    bool checking = false;
    String? pinError;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            'Verifikasi PIN Alternatif',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Kamera tidak tersedia. Masukkan PIN 5 digit akun Anda untuk melanjutkan.',
                style: GoogleFonts.poppins(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pinController,
                obscureText: true,
                maxLength: 5,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'PIN (5 digit)',
                  errorText: pinError,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: checking ? null : () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: checking
                  ? null
                  : () async {
                      final pin = pinController.text.trim();
                      if (pin.length < 5) {
                        setDialogState(() => pinError = 'Masukkan 5 digit PIN.');
                        return;
                      }
                      setDialogState(() {
                        checking = true;
                        pinError = null;
                      });
                      final valid = await AuthService.verifyPin(pin);
                      if (!ctx.mounted) return;
                      if (valid) {
                        Navigator.pop(ctx);
                        UserSession.setSession(
                          name: widget.user.name,
                          account: widget.user.accountNumber,
                          balance: widget.user.balance,
                        );
                        UserSession.rememberMe = widget.rememberMe;
                        if (!mounted) return;
                        Navigator.pushAndRemoveUntil(
                          context,
                          MaterialPageRoute(
                            builder: (context) => DashboardPage(
                              userName: widget.user.name,
                              accountNumber: widget.user.accountNumber,
                              balance: UserSession.formatRupiah(widget.user.balance),
                            ),
                          ),
                          (route) => false,
                        );
                      } else {
                        setDialogState(() {
                          checking = false;
                          pinError = AuthService.lastErrorMessage ?? 'PIN salah.';
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1B3E9E),
                foregroundColor: Colors.white,
              ),
              child: Text(checking ? 'Memeriksa...' : 'Verifikasi'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBackCancel();
        }
      },
      child: Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF162252),
                Color(0xFF2B49A8),
                Color(0xFF6B5CE7),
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
                            // Top bar: Back + Brand LET'S PAY
                            Row(
                              children: [
                                IconButton(
                                  onPressed: _isVerifying ? null : _handleBackCancel,
                                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                                  tooltip: 'Kembali',
                                ),
                                Expanded(
                                  child: Center(
                                    child: Text(
                                      "LET'S PAY",
                                      style: GoogleFonts.poppins(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                        letterSpacing: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 48),
                              ],
                            ),

                            const SizedBox(height: 10),

                            Text(
                              'Verifikasi Wajah',
                              style: GoogleFonts.poppins(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Pastikan wajah Anda berada di dalam area pemindaian untuk melanjutkan.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                color: Colors.white.withValues(alpha: 0.85),
                                height: 1.4,
                              ),
                            ),

                            const SizedBox(height: 20),

                            if (_isCheckingTemplate)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 64),
                                child: CircularProgressIndicator(color: Colors.white),
                              )
                            else if (!_hasRegisteredFace)
                              _buildUnregisteredCard()
                            else
                              _buildVerificationSection(),
                          ],
                        ),

                        // Informasi keamanan di bagian bawah
                        Padding(
                          padding: const EdgeInsets.only(top: 20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.shield_outlined,
                                  color: Colors.white70,
                                  size: 18,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Verifikasi wajah digunakan untuk melindungi akun LET’S PAY Anda dari akses tidak sah.',
                                    style: GoogleFonts.poppins(
                                      fontSize: 11,
                                      color: Colors.white.withValues(alpha: 0.85),
                                    ),
                                  ),
                                ),
                              ],
                            ),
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
      ),
    );
  }

  Widget _buildUnregisteredCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.16),
            ),
            child: const Icon(
              Icons.face_retouching_natural_rounded,
              color: Colors.white,
              size: 38,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Wajah Belum Terdaftar',
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Untuk menyelesaikan proses masuk dua tahap, Anda harus melakukan pendaftaran wajah terlebih dahulu.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 13,
              color: Colors.white.withValues(alpha: 0.85),
              height: 1.5,
            ),
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _goToFaceRegistration,
              icon: const Icon(Icons.camera_front_rounded),
              label: Text(
                'Daftarkan Wajah Sekarang',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF1A2B6D),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerificationSection() {
    final indicator = _isSuccess
        ? OvalIndicatorState.ready
        : (_feedbackIsError ? OvalIndicatorState.error : _detection.indicatorState);

    final statusText = _feedbackMessage ??
        (_detection.isReady
            ? 'Wajah terdeteksi. Tekan "Mulai Verifikasi".'
            : _detection.instruction);

    final canVerify = !_isVerifying &&
        !_isLockedOut &&
        !_isSuccess &&
        _cameraError == null &&
        _cameraController != null &&
        _cameraController!.value.isInitialized;

    return Column(
      children: [
        // Feedback / Status banner
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: _isSuccess
                ? const Color(0xFF16A34A).withValues(alpha: 0.25)
                : _feedbackIsError
                    ? const Color(0xFFEF4444).withValues(alpha: 0.25)
                    : Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _isSuccess
                  ? const Color(0xFF22C55E)
                  : _feedbackIsError
                      ? const Color(0xFFF87171)
                      : Colors.white24,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_isSuccess)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Icon(Icons.check_circle_rounded, color: Color(0xFF4ADE80), size: 20),
                )
              else if (_feedbackIsError)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Icon(Icons.error_outline_rounded, color: Color(0xFFFCA5A5), size: 20),
                ),
              Flexible(
                child: Text(
                  _isLockedOut
                      ? 'Terlalu banyak percobaan gagal. Coba lagi dalam $_lockoutRemaining detik.'
                      : statusText,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),

        // Kamera depan dalam frame oval
        FaceCameraOval(
          controller: _cameraController,
          isInitializing: _isInitializingCamera,
          cameraError: _cameraError,
          indicatorState: indicator,
          isScanning: _isVerifying,
          onRetryCamera: _initCamera,
        ),

        const SizedBox(height: 22),

        // Tombol Mulai Verifikasi
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: canVerify ? _handleVerify : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF3B82F6),
              disabledBackgroundColor: Colors.white.withValues(alpha: 0.2),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
              ),
              elevation: canVerify ? 6 : 0,
            ),
            child: _isVerifying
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
                        'Memverifikasi...',
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  )
                : Text(
                    _isLockedOut
                        ? 'Tunggu $_lockoutRemaining detik'
                        : 'Mulai Verifikasi',
                    style: GoogleFonts.poppins(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ),
        if (_cameraError != null && !_isLockedOut) ...[
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: _showPinFallbackDialog,
            icon: const Icon(Icons.lock_outline, color: Colors.white, size: 18),
            label: Text(
              'Kamera bermasalah? Verifikasi dengan PIN',
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.underline,
                decorationColor: Colors.white,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
