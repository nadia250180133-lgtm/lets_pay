import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../services/api_service.dart';
import '../services/auth_service.dart';
import 'login_page.dart';

class ShipmentPage extends StatefulWidget {
  const ShipmentPage({super.key});

  @override
  State<ShipmentPage> createState() => _ShipmentPageState();
}

class _ShipmentPageState extends State<ShipmentPage> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  List<Map<String, dynamic>> _cities = [];
  String? _originCityId;
  String? _destinationCityId;
  String _selectedCourier = 'jne';
  final TextEditingController _weightController = TextEditingController(text: '1000');

  List<Map<String, dynamic>> _rates = [];
  Map<String, dynamic>? _selectedRate;
  bool _loadingCities = true;
  bool _loadingRates = false;
  bool _submitting = false;

  final TextEditingController _recipientNameController = TextEditingController();
  final TextEditingController _recipientPhoneController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _itemController = TextEditingController(text: 'Kartu Fisik & Dokumen');
  final TextEditingController _pinController = TextEditingController();

  double _destLat = 5.1801;
  double _destLng = 97.1507;

  List<Map<String, dynamic>> _shipments = [];
  bool _loadingShipments = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadCities();
    _loadShipments();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _weightController.dispose();
    _recipientNameController.dispose();
    _recipientPhoneController.dispose();
    _addressController.dispose();
    _itemController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _loadCities() async {
    setState(() => _loadingCities = true);
    final res = await ApiService.fetchShipmentCities();
    if (!mounted) return;
    setState(() {
      _loadingCities = false;
      if (res.success && res.data['data'] is List) {
        _cities = (res.data['data'] as List).whereType<Map<String, dynamic>>().toList();
        if (_cities.length >= 2) {
          _originCityId = _cities[0]['city_id']?.toString();
          _destinationCityId = _cities[1]['city_id']?.toString();
        } else if (_cities.isNotEmpty) {
          _originCityId = _cities[0]['city_id']?.toString();
          _destinationCityId = _cities[0]['city_id']?.toString();
        }
      }
    });
  }

  Future<void> _loadShipments() async {
    setState(() => _loadingShipments = true);
    final res = await ApiService.fetchShipments();
    if (!mounted) return;
    setState(() {
      _loadingShipments = false;
      if (res.success && res.data['data'] is List) {
        _shipments = (res.data['data'] as List).whereType<Map<String, dynamic>>().toList();
      }
    });
  }

  Future<void> _checkShippingCost() async {
    if (_originCityId == null || _destinationCityId == null) return;
    final weight = int.tryParse(_weightController.text.trim()) ?? 1000;
    setState(() {
      _loadingRates = true;
      _rates = [];
      _selectedRate = null;
    });

    final res = await ApiService.calculateShippingCost(
      originCityId: _originCityId!,
      destinationCityId: _destinationCityId!,
      weightGrams: weight < 100 ? 100 : weight,
      courier: _selectedCourier,
    );
    if (!mounted) return;
    setState(() {
      _loadingRates = false;
      if (res.success && res.data['data'] is List) {
        _rates = (res.data['data'] as List).whereType<Map<String, dynamic>>().toList();
        if (_rates.isNotEmpty) _selectedRate = _rates.first;
      }
    });
  }

  Future<void> _pickLocationOnMap() async {
    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.always || perm == LocationPermission.whileInUse) {
        final pos = await Geolocator.getCurrentPosition();
        _destLat = pos.latitude;
        _destLng = pos.longitude;
      }
    } catch (_) {}

    if (!mounted) return;
    LatLng tempPos = LatLng(_destLat, _destLng);

    final picked = await showDialog<LatLng>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text('Pilih Titik Tujuan', style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 15)),
          content: SizedBox(
            width: 340,
            height: 280,
            child: GoogleMap(
              initialCameraPosition: CameraPosition(target: tempPos, zoom: 14),
              onTap: (pos) => setModalState(() => tempPos = pos),
              markers: {
                Marker(
                  markerId: const MarkerId('dest'),
                  position: tempPos,
                  infoWindow: const InfoWindow(title: 'Titik Tujuan Pengiriman'),
                ),
              },
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, tempPos),
              child: const Text('Gunakan Lokasi'),
            ),
          ],
        ),
      ),
    );

    if (picked != null) {
      setState(() {
        _destLat = picked.latitude;
        _destLng = picked.longitude;
      });
    }
  }

  String _cityNameById(String? id) {
    final match = _cities.where((c) => c['city_id']?.toString() == id).toList();
    if (match.isEmpty) return '-';
    return '${match.first['type'] ?? ''} ${match.first['city_name'] ?? ''}'.trim();
  }

  Future<void> _submitShipment() async {
    if (_selectedRate == null) {
      _showSnack('Silakan cek ongkir dan pilih layanan kurir terlebih dahulu.', isError: true);
      return;
    }
    if (_recipientNameController.text.trim().isEmpty ||
        _recipientPhoneController.text.trim().isEmpty ||
        _addressController.text.trim().isEmpty) {
      _showSnack('Nama penerima, nomor HP, dan alamat tujuan wajib diisi.', isError: true);
      return;
    }
    if (_pinController.text.trim().length < 5) {
      _showSnack('Masukkan PIN transaksi 5 digit untuk membayar ongkir.', isError: true);
      return;
    }

    setState(() => _submitting = true);
    final res = await ApiService.createShipment(
      courier: _selectedRate!['courier'].toString(),
      service: _selectedRate!['service'].toString(),
      originCity: _cityNameById(_originCityId),
      destinationCity: _cityNameById(_destinationCityId),
      destinationAddress: _addressController.text.trim(),
      destinationLat: _destLat,
      destinationLng: _destLng,
      recipientName: _recipientNameController.text.trim(),
      recipientPhone: _recipientPhoneController.text.trim(),
      itemDescription: _itemController.text.trim(),
      weightGrams: int.tryParse(_weightController.text.trim()) ?? 1000,
      shippingCost: (_selectedRate!['cost'] as num).toDouble(),
      estimatedDays: _selectedRate!['etd']?.toString(),
      pin: _pinController.text.trim(),
    );
    if (!mounted) return;
    setState(() => _submitting = false);

    if (!res.reachable || !res.success) {
      _showSnack(res.message ?? 'Gagal membuat pengiriman.', isError: true);
      return;
    }

    if (res.data['balance'] != null) {
      final newBal = (res.data['balance'] as num).toDouble();
      await AuthService.syncLocalBalance(newBal);
      UserSession.setSession(
        name: UserSession.activeUser,
        account: UserSession.accountNumber,
        balance: newBal,
      );
    }

    final resi = res.data['shipment']?['trackingNumber']?.toString() ?? '-';
    _pinController.clear();
    _showSnack('Pengiriman dibuat! No. Resi: $resi');
    await _loadShipments();
    _tabController.animateTo(1);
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
          'Layanan Ekspedisi',
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(text: 'Kirim & Cek Ongkir'),
            Tab(text: 'Riwayat & Lacak Resi'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildCreateTab(),
          _buildTrackingTab(),
        ],
      ),
    );
  }

  Widget _buildCreateTab() {
    if (_loadingCities) {
      return const Center(child: CircularProgressIndicator());
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _card(
            title: '1. Cek Ongkos Kirim',
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  value: _originCityId,
                  decoration: const InputDecoration(labelText: 'Kota Asal', border: OutlineInputBorder()),
                  items: _cities
                      .map((c) => DropdownMenuItem(
                            value: c['city_id'].toString(),
                            child: Text('${c['type']} ${c['city_name']}'),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => _originCityId = v),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _destinationCityId,
                  decoration: const InputDecoration(labelText: 'Kota Tujuan', border: OutlineInputBorder()),
                  items: _cities
                      .map((c) => DropdownMenuItem(
                            value: c['city_id'].toString(),
                            child: Text('${c['type']} ${c['city_name']}'),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => _destinationCityId = v),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _selectedCourier,
                        decoration: const InputDecoration(labelText: 'Kurir', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'jne', child: Text('JNE')),
                          DropdownMenuItem(value: 'jnt', child: Text('J&T Express')),
                          DropdownMenuItem(value: 'sicepat', child: Text('SiCepat')),
                          DropdownMenuItem(value: 'pos', child: Text('POS Indonesia')),
                          DropdownMenuItem(value: 'tiki', child: Text('TIKI')),
                        ],
                        onChanged: (v) => setState(() => _selectedCourier = v ?? 'jne'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _weightController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Berat (gram)', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _loadingRates ? null : _checkShippingCost,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1B3E9E),
                      foregroundColor: Colors.white,
                    ),
                    child: Text(_loadingRates ? 'Menghitung...' : 'Cek Ongkir'),
                  ),
                ),
                if (_rates.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ..._rates.map((r) {
                    final selected = _selectedRate == r;
                    return RadioListTile<Map<String, dynamic>>(
                      value: r,
                      groupValue: _selectedRate,
                      onChanged: (val) => setState(() => _selectedRate = val),
                      selected: selected,
                      title: Text('${r['courier']} ${r['service']} - Rp ${(r['cost'] as num).toInt()}'),
                      subtitle: Text('Estimasi: ${r['etd']}'),
                    );
                  }),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          _card(
            title: '2. Detail Penerima & Lokasi Tujuan',
            child: Column(
              children: [
                TextField(
                  controller: _recipientNameController,
                  decoration: const InputDecoration(labelText: 'Nama Penerima', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _recipientPhoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'No. HP Penerima', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _addressController,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Alamat Lengkap Tujuan', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _pickLocationOnMap,
                  icon: const Icon(Icons.map_outlined),
                  label: Text('Pin Lokasi di Google Maps (${_destLat.toStringAsFixed(4)}, ${_destLng.toStringAsFixed(4)})'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _itemController,
                  decoration: const InputDecoration(labelText: 'Deskripsi Paket', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _pinController,
                  obscureText: true,
                  maxLength: 5,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'PIN Transaksi (5 digit)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton(
                    onPressed: _submitting ? null : _submitShipment,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white,
                    ),
                    child: Text(_submitting ? 'Memproses...' : 'Bayar Ongkir & Buat Resi'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackingTab() {
    if (_loadingShipments) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_shipments.isEmpty) {
      return Center(
        child: Text('Belum ada pengiriman.', style: GoogleFonts.poppins(color: Colors.grey)),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadShipments,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _shipments.length,
        itemBuilder: (context, index) {
          final s = _shipments[index];
          final history = (s['trackingHistory'] as List?) ?? [];
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ExpansionTile(
              title: Text(
                '${s['trackingNumber']} (${s['courier']} ${s['service']})',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              subtitle: Text(
                '${s['originCity']} → ${s['destinationCity']} • Status: ${s['status'].toString().toUpperCase()}',
                style: GoogleFonts.poppins(fontSize: 11),
              ),
              children: history
                  .map((h) => ListTile(
                        dense: true,
                        leading: const Icon(Icons.local_shipping_outlined, size: 18),
                        title: Text(h['description']?.toString() ?? ''),
                        subtitle: Text('${h['location'] ?? '-'} • ${h['timestamp'] ?? ''}'),
                      ))
                  .toList(),
            ),
          );
        },
      ),
    );
  }

  Widget _card({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 14, color: const Color(0xFF0D254C))),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
