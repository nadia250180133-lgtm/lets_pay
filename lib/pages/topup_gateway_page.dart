import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_service.dart';
import '../services/auth_service.dart';
import 'login_page.dart';

/// Halaman Top Up Saldo LET'S PAY Otomatis via Payment Gateway (Midtrans Snap)
class TopupGatewayPage extends StatefulWidget {
  const TopupGatewayPage({super.key});

  @override
  State<TopupGatewayPage> createState() => _TopupGatewayPageState();
}

class _TopupGatewayPageState extends State<TopupGatewayPage> {
  final TextEditingController _amountController = TextEditingController(text: '50000');
  bool _isLoading = false;
  bool _isChecking = false;

  String? _activeOrderId;
  String? _redirectUrl;
  String _paymentStatus = 'pending';

  final List<int> _quickAmounts = [20000, 50000, 100000, 250000, 500000, 1000000];

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _createGatewayInvoice() async {
    final amount = double.tryParse(_amountController.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    if (amount < 10000) {
      _showSnack('Minimal Top Up otomatis adalah Rp 10.000', isError: true);
      return;
    }

    setState(() => _isLoading = true);
    final res = await ApiService.createTopupGateway(amount: amount);
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (!res.reachable || !res.success) {
      _showSnack(res.message ?? 'Gagal membuat tagihan Midtrans.', isError: true);
      return;
    }

    setState(() {
      _activeOrderId = res.data['orderId']?.toString();
      _redirectUrl = res.data['redirectUrl']?.toString();
      _paymentStatus = 'pending';
    });

    if (_redirectUrl != null && _redirectUrl!.isNotEmpty) {
      final uri = Uri.parse(_redirectUrl!);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _checkPaymentStatus() async {
    if (_activeOrderId == null || _isChecking) return;
    setState(() => _isChecking = true);

    final res = await ApiService.checkPaymentStatus(_activeOrderId!);
    if (!mounted) return;
    setState(() => _isChecking = false);

    if (!res.reachable || !res.success) {
      _showSnack(res.message ?? 'Gagal memeriksa status pembayaran.', isError: true);
      return;
    }

    final status = res.data['status']?.toString() ?? 'pending';
    setState(() => _paymentStatus = status);

    if (status == 'success') {
      final balance = (res.data['balance'] as num?)?.toDouble();
      if (balance != null) {
        await AuthService.syncLocalBalance(balance);
        UserSession.setSession(
          name: UserSession.activeUser,
          account: UserSession.accountNumber,
          balance: balance,
        );
      }
      _showSnack('Pembayaran berhasil! Saldo LET\'S PAY Anda sudah bertambah.');
    } else if (status == 'failed') {
      _showSnack('Pembayaran dibatalkan atau kedaluwarsa.', isError: true);
    } else {
      _showSnack('Pembayaran masih menunggu (pending). Selesaikan pembayaran di halaman Midtrans.');
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: isError ? Colors.redAccent : const Color(0xFF1B3E9E),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D254C),
        foregroundColor: Colors.white,
        title: Text(
          'Top Up Otomatis (Midtrans)',
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Nominal Top Up Saldo',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0D254C),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _amountController,
                    keyboardType: TextInputType.number,
                    style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700),
                    decoration: InputDecoration(
                      prefixText: 'Rp ',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                      hintText: 'Minimal 10.000',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _quickAmounts.map((amt) {
                      return ActionChip(
                        label: Text(
                          'Rp ${amt ~/ 1000}rb',
                          style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        onPressed: () {
                          _amountController.text = amt.toString();
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: _isLoading ? null : _createGatewayInvoice,
                      icon: _isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : const Icon(Icons.payment_rounded),
                      label: Text(
                        _isLoading ? 'Membuat Tagihan...' : 'Bayar via Midtrans Gateway',
                        style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1B3E9E),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_activeOrderId != null) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFF1B3E9E).withValues(alpha: 0.2)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tagihan Pembayaran Aktif',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF0D254C),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('Order ID: $_activeOrderId', style: GoogleFonts.poppins(fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(
                      'Status: ${_paymentStatus.toUpperCase()}',
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _paymentStatus == 'success'
                            ? Colors.green
                            : (_paymentStatus == 'failed' ? Colors.red : Colors.orange),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        if (_redirectUrl != null && _redirectUrl!.isNotEmpty)
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => launchUrl(
                                Uri.parse(_redirectUrl!),
                                mode: LaunchMode.externalApplication,
                              ),
                              child: Text('Buka Halaman Bayar', style: GoogleFonts.poppins(fontSize: 12)),
                            ),
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: _isChecking ? null : _checkPaymentStatus,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green.shade700,
                              foregroundColor: Colors.white,
                            ),
                            child: Text(
                              _isChecking ? 'Memeriksa...' : 'Cek Status Bayar',
                              style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
