import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/face_models.dart';

/// Widget bingkai oval kamera depan yang responsif untuk Android, Desktop Browser, dan Flutter Web.
class FaceCameraOval extends StatefulWidget {
  final CameraController? controller;
  final bool isInitializing;
  final String? cameraError;
  final OvalIndicatorState indicatorState;
  final bool isScanning;
  final VoidCallback? onRetryCamera;

  const FaceCameraOval({
    super.key,
    required this.controller,
    required this.isInitializing,
    required this.cameraError,
    required this.indicatorState,
    this.isScanning = false,
    this.onRetryCamera,
  });

  @override
  State<FaceCameraOval> createState() => _FaceCameraOvalState();
}

class _FaceCameraOvalState extends State<FaceCameraOval>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scanController;

  @override
  void initState() {
    super.initState();
    _scanController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _scanController.dispose();
    super.dispose();
  }

  Color _borderColorForState(OvalIndicatorState state) {
    switch (state) {
      case OvalIndicatorState.neutral:
        return const Color(0xFF60A5FA); // Biru / abu-abu netral
      case OvalIndicatorState.error:
        return const Color(0xFFEF4444); // Merah
      case OvalIndicatorState.ready:
        return const Color(0xFF22C55E); // Hijau
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.of(context).size.width;
        final ovalWidth = (maxW * 0.72).clamp(210.0, 300.0);
        final ovalHeight = ovalWidth * 1.28;
        final borderColor = _borderColorForState(widget.indicatorState);

        return Center(
          child: SizedBox(
            width: ovalWidth,
            height: ovalHeight,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Glow halus di luar oval
                AnimatedContainer(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeInOut,
                  width: ovalWidth,
                  height: ovalHeight,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.all(
                      Radius.elliptical(ovalWidth / 2, ovalHeight / 2),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: borderColor.withValues(alpha: 0.35),
                        blurRadius: 24,
                        spreadRadius: 3,
                      ),
                    ],
                  ),
                ),

                // Preview kamera di dalam oval
                ClipOval(
                  child: Container(
                    width: ovalWidth - 8,
                    height: ovalHeight - 8,
                    color: const Color(0xFF0A1026),
                    child: _buildCameraContent(ovalWidth, ovalHeight),
                  ),
                ),

                // Animasi garis pemindaian saat proses verifikasi/pendaftaran
                if (widget.isScanning)
                  ClipOval(
                    child: SizedBox(
                      width: ovalWidth - 10,
                      height: ovalHeight - 10,
                      child: AnimatedBuilder(
                        animation: _scanController,
                        builder: (context, _) {
                          final top = _scanController.value * (ovalHeight - 24);
                          return Stack(
                            children: [
                              Positioned(
                                top: top,
                                left: 0,
                                right: 0,
                                child: Container(
                                  height: 3,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        Colors.transparent,
                                        borderColor.withValues(alpha: 0.95),
                                        Colors.transparent,
                                      ],
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: borderColor.withValues(alpha: 0.7),
                                        blurRadius: 10,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),

                // Garis tepi oval dengan animasi transisi warna halus
                IgnorePointer(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeInOut,
                    width: ovalWidth,
                    height: ovalHeight,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.all(
                        Radius.elliptical(ovalWidth / 2, ovalHeight / 2),
                      ),
                      border: Border.all(
                        color: borderColor,
                        width: 4.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCameraContent(double ovalWidth, double ovalHeight) {
    if (widget.cameraError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.videocam_off_rounded,
              color: Colors.white70,
              size: 42,
            ),
            const SizedBox(height: 12),
            Text(
              widget.cameraError!,
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontSize: 12,
                height: 1.4,
              ),
            ),
            if (widget.onRetryCamera != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: widget.onRetryCamera,
                icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 18),
                label: Text(
                  'Coba Lagi',
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: TextButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    final controller = widget.controller;
    if (widget.isInitializing || controller == null || !controller.value.isInitialized) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(color: Colors.white),
          const SizedBox(height: 12),
          Text(
            'Menyiapkan kamera...',
            style: GoogleFonts.poppins(color: Colors.white70, fontSize: 12),
          ),
        ],
      );
    }

    final previewSize = controller.value.previewSize;
    final aspect = (previewSize != null && previewSize.height > 0)
        ? previewSize.width / previewSize.height
        : 4 / 3;

    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: ovalWidth,
        height: ovalWidth * aspect,
        child: CameraPreview(controller),
      ),
    );
  }
}
