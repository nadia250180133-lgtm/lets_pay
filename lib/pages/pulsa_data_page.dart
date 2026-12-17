import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/mobile_provider_data.dart';
import 'login_page.dart';
import 'pin_confirmation_page.dart';

class PulsaDataPage extends StatefulWidget {
  final String? senderName;
  final String? senderAccount;
  final double? currentBalance;

  const PulsaDataPage({
    super.key,
    this.senderName,
    this.senderAccount,
    this.currentBalance,
  });

  @override
  State<PulsaDataPage> createState() => _PulsaDataPageState();
}

class _PulsaDataPageState extends State<PulsaDataPage> {
  bool _isPulsaSelected = true; // true = Pulsa, false = Paket Data
  late final TextEditingController _phoneController;
  PhoneDetectionResult _detectionResult = const PhoneDetectionResult(
    status: PhoneValidationStatus.empty,
    normalizedNumber: '',
  );

  // State pilihan item
  PulsaItem? _selectedPulsa;
  PaketDataItem? _selectedPaketData;

  String get _effectiveSenderName => (widget.senderName != null && widget.senderName!.isNotEmpty)
      ? widget.senderName!
      : UserSession.activeUser;
  String get _effectiveSenderAccount => (widget.senderAccount != null && widget.senderAccount!.isNotEmpty)
      ? widget.senderAccount!
      : UserSession.accountNumber;
  double get _effectiveCurrentBalance => widget.currentBalance ?? UserSession.balanceAmount;

  @override
  void initState() {
    super.initState();
    _phoneController = TextEditingController();
  }

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  void _onPhoneChanged(String val) {
    final previousProviderId = _detectionResult.provider?.id;
    final nextResult = MobileProviderDetector.detect(val);
    final nextProviderId = nextResult.provider?.id;

    setState(() {
      _detectionResult = nextResult;
      // Reset pilihan produk jika provider berubah atau nomor belum valid/terdeteksi
      if (previousProviderId != nextProviderId || !nextResult.isValid) {
        _selectedPulsa = null;
        _selectedPaketData = null;
      }
    });
  }

  String _formatRupiah(int amount) {
    String str = amount.toString();
    return str.replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]}.',
    );
  }

  void _showMessage(String message, Color backgroundColor) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: backgroundColor,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _proceedToConfirmation() {
    FocusScope.of(context).unfocus();

    if (!_detectionResult.isValid) {
      switch (_detectionResult.status) {
        case PhoneValidationStatus.empty:
        case PhoneValidationStatus.incomplete:
          _showMessage(
            'Nomor handphone belum lengkap (minimal 10 digit). Silakan periksa kembali nomor HP Anda.',
            Colors.redAccent,
          );
          return;
        case PhoneValidationStatus.invalidFormat:
          _showMessage(
            _detectionResult.message ?? 'Nomor handphone tidak valid. Silakan periksa kembali nomor HP Anda.',
            Colors.redAccent,
          );
          return;
        case PhoneValidationStatus.unknownProvider:
          _showMessage(
            _detectionResult.message ?? 'Provider tidak dapat dideteksi. Silakan periksa kembali nomor HP Anda.',
            Colors.redAccent,
          );
          return;
        case PhoneValidationStatus.valid:
          break;
      }
    }

    final MobileProviderInfo detectedProvider = _detectionResult.provider!;

    if (_isPulsaSelected && _selectedPulsa == null) {
      _showMessage('Silakan pilih nominal pulsa terlebih dahulu!', Colors.orangeAccent);
      return;
    }

    if (!_isPulsaSelected && _selectedPaketData == null) {
      _showMessage('Silakan pilih paket kuota terlebih dahulu!', Colors.orangeAccent);
      return;
    }

    // Pastikan produk yang dipilih sesuai dengan provider yang terdeteksi
    if (_isPulsaSelected && _selectedPulsa!.providerId != detectedProvider.id) {
      setState(() => _selectedPulsa = null);
      _showMessage('Produk tidak sesuai dengan provider nomor tujuan. Silakan pilih ulang.', Colors.redAccent);
      return;
    }
    if (!_isPulsaSelected && _selectedPaketData!.providerId != detectedProvider.id) {
      setState(() => _selectedPaketData = null);
      _showMessage('Paket data tidak sesuai dengan provider nomor tujuan. Silakan pilih ulang.', Colors.redAccent);
      return;
    }

    final int total = _isPulsaSelected ? _selectedPulsa!.harga : _selectedPaketData!.harga;
    final String operatorName = detectedProvider.name;
    final String phoneNumber = _detectionResult.normalizedNumber;
    final String serviceName = _isPulsaSelected ? 'Pulsa Reguler' : 'Paket Data';
    final String itemDetail = _isPulsaSelected
        ? 'Rp ${_formatRupiah(_selectedPulsa!.nominal)}'
        : _selectedPaketData!.label;

    final transactionData = TransactionModel(
      transactionType: serviceName,
      recipientName: _isPulsaSelected
          ? '$operatorName ${_formatRupiah(_selectedPulsa!.nominal)}'
          : '$operatorName - ${_selectedPaketData!.label}',
      provider: operatorName,
      accountNumber: phoneNumber,
      sourceAccountName: _effectiveSenderName,
      sourceBank: "LET'S PAY",
      sourceAccountNumber: _effectiveSenderAccount,
      amount: total.toDouble(),
      adminFee: 0.0,
      dateTime: DateTime.now(),
    );

    // Buka Bottom Sheet Konfirmasi Terintegrasi Sesuai Gambar 3
    showPaymentConfirmationBottomSheet(
      context: context,
      transaction: transactionData,
      currentBalance: _effectiveCurrentBalance,
      customItemLabel: _isPulsaSelected ? 'Nominal' : 'Pilihan Paket',
      customItemValue: itemDetail,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1B3D8B),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Pulsa & Paket data',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
        ),
      ),
      body: Column(
        children: [
          const SizedBox(height: 8),

          // Konten Utama
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Color(0xFFE5E9F8),
                borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
              ),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 1. Tab Toggle (Pulsa vs Paket Data)
                            Row(
                              children: [
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () {
                                      setState(() {
                                        _isPulsaSelected = true;
                                      });
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      decoration: BoxDecoration(
                                        color: _isPulsaSelected ? const Color(0xFF132F65) : Colors.white70,
                                        borderRadius: BorderRadius.circular(24),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        'Pulsa',
                                        style: TextStyle(
                                          color: _isPulsaSelected ? Colors.white : Colors.black87,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () {
                                      setState(() {
                                        _isPulsaSelected = false;
                                      });
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      decoration: BoxDecoration(
                                        color: !_isPulsaSelected ? const Color(0xFF132F65) : Colors.white70,
                                        borderRadius: BorderRadius.circular(24),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        'Paket Data',
                                        style: TextStyle(
                                          color: !_isPulsaSelected ? Colors.white : Colors.black87,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 24),

                            // 2. Input Nomor Handphone (Menggunakan Keyboard Bawaan Perangkat / Laptop)
                            const Text(
                              'No Handphone',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.black),
                            ),
                            const SizedBox(height: 8),

                            Container(
                              height: 50,
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDCDCE2),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.call_rounded, size: 20, color: Colors.black54),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: _phoneController,
                                      keyboardType: TextInputType.phone,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                        LengthLimitingTextInputFormatter(14),
                                      ],
                                      style: const TextStyle(
                                        color: Colors.black,
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      decoration: const InputDecoration(
                                        hintText: 'Masukkan Handphone',
                                        hintStyle: TextStyle(
                                          color: Colors.black45,
                                          fontSize: 14,
                                          fontWeight: FontWeight.normal,
                                        ),
                                        border: InputBorder.none,
                                        isDense: true,
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                      onChanged: _onPhoneChanged,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            _buildProviderStatusWidget(),

                            const SizedBox(height: 22),

                            // 3. Pilihan Nominal (Dinamis: Pulsa atau Paket Data sesuai Provider)
                            Text(
                              _isPulsaSelected ? 'Pilih Nominal' : 'Pilih Nominal Kuota',
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.black),
                            ),
                            const SizedBox(height: 10),

                            if (!_detectionResult.isValid)
                              _buildProductPlaceholder()
                            else if (_isPulsaSelected)
                              // Tab Pulsa
                              _buildPulsaGrid(_detectionResult.provider!.id)
                            else
                              // Tab Paket Data
                              _buildPaketDataGrid(_detectionResult.provider!.id),

                            const SizedBox(height: 28),

                            // 4. Tombol Lanjutkan
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF132F65),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  elevation: 0,
                                ),
                                onPressed: _proceedToConfirmation,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: const [
                                    Text(
                                      'Lanjutkan',
                                      style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                                    ),
                                    SizedBox(width: 8),
                                    Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 20),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProviderStatusWidget() {
    if (_detectionResult.isValid) {
      final provider = _detectionResult.provider!;
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.black12, width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.black12),
              ),
              child: Image.asset(
                provider.logoAsset,
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    provider.name,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF132F65),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _detectionResult.normalizedNumber,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade700,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.check_circle_rounded,
              color: Colors.green.shade600,
              size: 20,
            ),
          ],
        ),
      );
    }

    if (_detectionResult.status == PhoneValidationStatus.invalidFormat ||
        _detectionResult.status == PhoneValidationStatus.unknownProvider) {
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.red.shade50,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.red.shade200),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: Colors.red.shade700, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _detectionResult.message ?? 'Nomor handphone tidak valid.',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.red.shade800,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildProductPlaceholder() {
    final String serviceLabel = _isPulsaSelected ? 'nominal pulsa' : 'paket data';
    final String message = (_detectionResult.status == PhoneValidationStatus.invalidFormat ||
            _detectionResult.status == PhoneValidationStatus.unknownProvider)
        ? 'Periksa kembali nomor handphone Anda untuk melihat pilihan $serviceLabel.'
        : 'Masukkan nomor handphone yang valid (10–13 digit) untuk menampilkan pilihan $serviceLabel sesuai provider.';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      decoration: BoxDecoration(
        color: Colors.white70,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.black12, width: 1.2),
      ),
      child: Row(
        children: [
          Icon(Icons.sim_card_outlined, color: Colors.grey.shade600, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPulsaGrid(MobileProviderId providerId) {
    final pulsaList = MobileProviderCatalog.getPulsaForProvider(providerId);
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 2.2,
      ),
      itemCount: pulsaList.length,
      itemBuilder: (context, index) {
        final item = pulsaList[index];
        final isSelected = _selectedPulsa?.nominal == item.nominal &&
            _selectedPulsa?.providerId == item.providerId;

        return GestureDetector(
          onTap: () {
            setState(() {
              _selectedPulsa = item;
            });
          },
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isSelected ? const Color(0xFF1E5BB8) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected ? const Color(0xFF132F65) : Colors.black12,
                width: 1.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Rp ${_formatRupiah(item.nominal)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isSelected ? Colors.white : Colors.black87,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Harga: Rp ${_formatRupiah(item.harga)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: isSelected ? Colors.white70 : Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPaketDataGrid(MobileProviderId providerId) {
    final paketDataList = MobileProviderCatalog.getPaketDataForProvider(providerId);
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.85,
      ),
      itemCount: paketDataList.length,
      itemBuilder: (context, index) {
        final item = paketDataList[index];
        final isSelected = _selectedPaketData?.label == item.label &&
            _selectedPaketData?.providerId == item.providerId;

        return GestureDetector(
          onTap: () {
            setState(() {
              _selectedPaketData = item;
            });
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isSelected ? const Color(0xFF1E5BB8) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected ? const Color(0xFF132F65) : Colors.black12,
                width: 1.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  item.kuota,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isSelected ? Colors.white : const Color(0xFF132F65),
                  ),
                ),
                Text(
                  'Masa aktif ${item.masaAktif}',
                  style: TextStyle(
                    fontSize: 11,
                    color: isSelected ? Colors.white70 : Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Rp ${_formatRupiah(item.harga)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isSelected ? Colors.white : Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
