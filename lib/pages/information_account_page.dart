import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/auth_service.dart';
import 'login_page.dart';

class InformationAccountPage extends StatefulWidget {
  const InformationAccountPage({super.key});

  @override
  State<InformationAccountPage> createState() => _InformationAccountPageState();
}

class _InformationAccountPageState extends State<InformationAccountPage> {
  String _userName = '';
  String _phoneNumber = '';
  String _nik = '';
  String _email = '';
  final String _statusEmail = 'Terverifikasi';
  bool _hasPassword = false;
  bool _isPasswordHidden = true;
  bool _isSecurityPasswordHidden = true;
  String? _identityImagePath;
  final ImagePicker _identityPicker = ImagePicker();
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    // Ambil data akun yang sedang login langsung dari database website
    final currentUser = await AuthService.getCurrentUser();

    if (mounted) {
      setState(() {
        if (currentUser != null && currentUser.name.isNotEmpty) {
          _userName = currentUser.name;
          _phoneNumber = currentUser.phone.isNotEmpty ? currentUser.phone : '-';
          _nik = currentUser.nik.isNotEmpty ? currentUser.nik : '-';
          _email = currentUser.email.isNotEmpty ? currentUser.email : '-';
          _hasPassword = currentUser.hasPassword;
        } else {
          // Fallback awal jika belum ada sesi spesifik
          _userName = UserSession.activeUser;
          _phoneNumber = UserSession.accountNumber;
          _nik = '-';
          _email = '-';
          _hasPassword = false;
        }
        _isLoading = false;
      });
    }
  }

  Future<void> _showEditProfileDialog() async {
    final nameCtrl = TextEditingController(text: _userName == '-' ? '' : _userName);
    final nikCtrl = TextEditingController(text: _nik == '-' ? '' : _nik);
    final emailCtrl = TextEditingController(text: _email == '-' ? '' : _email);
    final phoneCtrl = TextEditingController(text: _phoneNumber == '-' ? '' : _phoneNumber);
    bool isSaving = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Perbarui Profil Akun',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F1E36),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nama Lengkap',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nikCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 20,
                      decoration: const InputDecoration(
                        labelText: 'NIK',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Nomor HP',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF132F65),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: isSaving
                            ? null
                            : () async {
                                setSheetState(() => isSaving = true);
                                final updated = await AuthService.updateProfile(
                                  name: nameCtrl.text.trim(),
                                  nik: nikCtrl.text.trim(),
                                  email: emailCtrl.text.trim(),
                                  phone: phoneCtrl.text.trim(),
                                );
                                if (!ctx.mounted) return;
                                setSheetState(() => isSaving = false);

                                if (updated != null) {
                                  UserSession.setSession(
                                    name: updated.name,
                                    account: updated.accountNumber,
                                    balance: updated.balance,
                                  );
                                  if (sheetContext.mounted) {
                                    Navigator.pop(sheetContext);
                                  }
                                  await _loadUserData();
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Profil berhasil diperbarui ke database.'),
                                      backgroundColor: Color(0xFF1B41A8),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                } else {
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        AuthService.lastErrorMessage ??
                                            'Gagal memperbarui profil.',
                                      ),
                                      backgroundColor: Colors.redAccent,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                        child: isSaving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Simpan Perubahan',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    nameCtrl.dispose();
    nikCtrl.dispose();
    emailCtrl.dispose();
    phoneCtrl.dispose();
  }

  Future<void> _pickIdentityImage() async {
    try {
      final XFile? image = await _identityPicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        imageQuality: 85,
      );
      if (image != null && mounted) {
        setState(() {
          _identityImagePath = image.path;
        });
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tidak dapat memilih foto identitas saat ini.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final String initialLetter =
        _userName.isNotEmpty ? _userName[0].toUpperCase() : 'U';

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [
              Color(0xFFDEC8F5),
              Color(0xFFB1B6F0),
              Color(0xFF5073E5),
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Top Bar
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        icon: const Icon(Icons.arrow_back_rounded,
                            color: Colors.white, size: 28),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    const Text(
                      'Informasi Akun',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        tooltip: 'Edit Profil',
                        icon: const Icon(Icons.edit_outlined,
                            color: Colors.white, size: 24),
                        onPressed: _isLoading ? null : _showEditProfileDialog,
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 20.0),
                        child: Column(
                          children: [
                            const SizedBox(height: 12),

                            // Avatar Inisial Sesuai Nama Pengguna
                            Center(
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    width: 96,
                                    height: 96,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color:
                                          Colors.white.withValues(alpha: 0.55),
                                    ),
                                    child: Center(
                                      child: Text(
                                        initialLetter,
                                        style: const TextStyle(
                                          fontSize: 44,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    bottom: 2,
                                    right: -4,
                                    child: Container(
                                      width: 34,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF8652D7),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(
                                        Icons.camera_alt_rounded,
                                        color: Colors.white,
                                        size: 19,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 30),

                            // Card Info Kontak (Nama & Nomor HP Akun Aktif)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF2F0F9),
                                borderRadius: BorderRadius.circular(22),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Info Kontak',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0F1E36),
                                    ),
                                  ),
                                  const Divider(
                                      color: Color(0xFFD4D2E2), height: 24),
                                  const Text(
                                    'Nama',
                                    style: TextStyle(
                                        fontSize: 13, color: Color(0xFF7A7E8D)),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _userName,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0F1E36),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  const Text(
                                    'Nomor HP',
                                    style: TextStyle(
                                        fontSize: 13, color: Color(0xFF7A7E8D)),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _phoneNumber,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0F1E36),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  const Text(
                                    'NIK',
                                    style: TextStyle(
                                        fontSize: 13, color: Color(0xFF7A7E8D)),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _nik,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0F1E36),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  const Text(
                                    'Kata Sandi',
                                    style: TextStyle(
                                        fontSize: 13, color: Color(0xFF7A7E8D)),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        _hasPassword
                                            ? (_isPasswordHidden
                                                ? '••••••••'
                                                : 'Tersimpan (terlindungi)')
                                            : '-',
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0F1E36),
                                        ),
                                      ),
                                      if (_hasPassword)
                                        IconButton(
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          icon: Icon(
                                            _isPasswordHidden
                                                ? Icons.visibility_off_outlined
                                                : Icons.visibility_outlined,
                                            size: 20,
                                            color: const Color(0xFF7A7E8D),
                                          ),
                                          onPressed: () {
                                            setState(() {
                                              _isPasswordHidden =
                                                  !_isPasswordHidden;
                                            });
                                          },
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 20),

                            // Card Email (Email & Status Verifikasi Akun Aktif)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF2F0F9),
                                borderRadius: BorderRadius.circular(22),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Email',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0F1E36),
                                    ),
                                  ),
                                  const Divider(
                                      color: Color(0xFFD4D2E2), height: 24),
                                  const Text(
                                    'Email',
                                    style: TextStyle(
                                        fontSize: 13, color: Color(0xFF7A7E8D)),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _email,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0F1E36),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  const Text(
                                    'Status Email',
                                    style: TextStyle(
                                        fontSize: 13, color: Color(0xFF7A7E8D)),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _statusEmail,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0F1E36),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 20),

                            // Card Identitas & Keamanan (NIK, Password, Foto Identitas)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF2F0F9),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Identitas & Keamanan',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0F1E36),
                                    ),
                                  ),
                                  const Divider(
                                      color: Color(0xFFD4D2E2), height: 24),
                                  const Text(
                                    'NIK',
                                    style: TextStyle(
                                        fontSize: 13, color: Color(0xFF7A7E8D)),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _nik,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0F1E36),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  const Text(
                                    'Password',
                                    style: TextStyle(
                                        fontSize: 13, color: Color(0xFF7A7E8D)),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        _isSecurityPasswordHidden
                                            ? '••••••••'
                                            : 'Tersimpan (terlindungi)',
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0F1E36),
                                        ),
                                      ),
                                      IconButton(
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        icon: Icon(
                                          _isSecurityPasswordHidden
                                              ? Icons.visibility_off_outlined
                                              : Icons.visibility_outlined,
                                          size: 20,
                                          color: const Color(0xFF7A7E8D),
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _isSecurityPasswordHidden =
                                                !_isSecurityPasswordHidden;
                                          });
                                        },
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  const Text(
                                    'Foto Identitas',
                                    style: TextStyle(
                                        fontSize: 13, color: Color(0xFF7A7E8D)),
                                  ),
                                  const SizedBox(height: 8),
                                  GestureDetector(
                                    onTap: _pickIdentityImage,
                                    child: AspectRatio(
                                      aspectRatio: 16 / 9,
                                      child: CustomPaint(
                                        painter: _DashedBorderPainter(
                                          color: const Color(0xFFB8BBC8),
                                          borderRadius: 14,
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          child: _identityImagePath != null &&
                                                  !kIsWeb &&
                                                  File(_identityImagePath!)
                                                      .existsSync()
                                              ? Stack(
                                                  fit: StackFit.expand,
                                                  children: [
                                                    Image.file(
                                                      File(_identityImagePath!),
                                                      fit: BoxFit.cover,
                                                    ),
                                                    Positioned(
                                                      right: 10,
                                                      bottom: 10,
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 10,
                                                          vertical: 6,
                                                        ),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: Colors.black
                                                              .withValues(
                                                                  alpha: 0.55),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(10),
                                                        ),
                                                        child: const Row(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          children: [
                                                            Icon(
                                                              Icons
                                                                  .camera_alt_outlined,
                                                              color:
                                                                  Colors.white,
                                                              size: 16,
                                                            ),
                                                            SizedBox(width: 4),
                                                            Text(
                                                              'Ganti',
                                                              style: TextStyle(
                                                                color: Colors
                                                                    .white,
                                                                fontSize: 12,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                )
                                              : Container(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.65),
                                                  child: const Column(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .center,
                                                    children: [
                                                      Icon(
                                                        Icons
                                                            .camera_alt_outlined,
                                                        size: 32,
                                                        color:
                                                            Color(0xFF7A7E8D),
                                                      ),
                                                      SizedBox(height: 6),
                                                      Text(
                                                        'Ketuk untuk unggah foto identitas',
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          color:
                                                              Color(0xFF7A7E8D),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 30),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double borderRadius;

  const _DashedBorderPainter({
    required this.color,
    this.borderRadius = 14,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(borderRadius),
    );
    final path = Path()..addRRect(rrect);

    const dashWidth = 6.0;
    const dashSpace = 4.0;
    for (final metric in path.computeMetrics()) {
      double distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dashWidth).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.borderRadius != borderRadius;
}