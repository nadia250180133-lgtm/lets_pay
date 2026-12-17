import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/notification_model.dart';
import 'api_service.dart';

class NotificationService {
  NotificationService._internal();
  static final NotificationService instance = NotificationService._internal();

  static const String _storageKey = 'lets_pay_notifications_v1';
  final ValueNotifier<List<NotificationItem>> notificationsNotifier =
      ValueNotifier<List<NotificationItem>>([]);

  final Set<String> _processedTransactionIds = <String>{};

  List<NotificationItem> get notifications => notificationsNotifier.value;

  /// Helper format Rupiah tanpa memerlukan package intl
  static String formatRupiah(num amount) {
    final int intVal = amount.toInt();
    final String str = intVal.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]}.',
    );
    return 'Rp $str';
  }

  /// Inisialisasi service saat aplikasi dibuka
  Future<void> init() async {
    await loadNotifications();
  }

  /// Bersihkan cache notifikasi & riwayat saat logout / ganti akun agar data antar user tidak tercampur
  Future<void> resetForAccountSwitch() async {
    _processedTransactionIds.clear();
    notificationsNotifier.value = [];
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }

  static TransactionType _mapCategoryToType(String? category) {
    switch (category) {
      case 'ewallet':
        return TransactionType.ewallet;
      case 'pln':
        return TransactionType.pln;
      case 'qris':
        return TransactionType.qris;
      case 'pulsa':
        return TransactionType.pulsa;
      case 'paketData':
        return TransactionType.paketData;
      case 'transferBca':
        return TransactionType.transferBca;
      case 'transferBank':
      case 'transferMasuk':
        return TransactionType.transferBank;
      case 'virtualAccount':
        return TransactionType.virtualAccount;
      default:
        return TransactionType.lainnya;
    }
  }

  /// Memuat notifikasi & riwayat transaksi akun yang sedang login dari server Laravel
  Future<void> loadNotifications() async {
    try {
      final token = await ApiService.getToken();

      // Jika sudah login ke backend Laravel, gunakan data asli dari database website
      if (token != null && token.isNotEmpty) {
        final Map<String, NotificationItem> merged = {};

        final notifRes = await ApiService.fetchNotifications();
        if (notifRes.reachable && notifRes.success && notifRes.data['data'] is List) {
          for (final raw in (notifRes.data['data'] as List)) {
            if (raw is Map<String, dynamic>) {
              final item = NotificationItem.fromMap(raw);
              merged[item.id] = item;
            }
          }
        }

        // Pastikan seluruh transaksi dari tabel transactions milik user juga tersinkronisasi
        final trxRes = await ApiService.fetchTransactions(limit: 100);
        if (trxRes.reachable && trxRes.success && trxRes.data['data'] is List) {
          for (final raw in (trxRes.data['data'] as List)) {
            if (raw is Map<String, dynamic>) {
              final trxNo = raw['transactionNumber']?.toString() ??
                  'trx_${raw['id']}';
              if (!merged.containsKey(trxNo)) {
                final typeLabel = raw['transactionType']?.toString() ?? 'Transaksi';
                final provider = raw['provider']?.toString() ?? '';
                final recipient = raw['recipientName']?.toString() ?? '';
                final account = raw['accountNumber']?.toString() ?? '';
                final total = (raw['totalAmount'] as num?)?.toDouble() ??
                    (raw['amount'] as num?)?.toDouble() ??
                    0.0;
                final direction = raw['direction']?.toString() ?? 'debit';
                final notes = raw['notes']?.toString();
                final formattedTotal = formatRupiah(total);

                final desc = (notes != null && notes.isNotEmpty)
                    ? '$notes ($formattedTotal)'
                    : (direction == 'credit'
                        ? 'Dana masuk melalui $provider sebesar $formattedTotal.'
                        : 'Pembayaran $provider ke $recipient ($account) sebesar $formattedTotal berhasil diproses.');

                merged[trxNo] = NotificationItem(
                  id: trxNo,
                  title: '$typeLabel Berhasil',
                  description: desc,
                  category: NotificationCategory.transaksi,
                  transactionType: _mapCategoryToType(raw['category']?.toString()),
                  amount: total,
                  recipient: recipient,
                  timestamp: DateTime.tryParse(raw['dateTime']?.toString() ?? '') ??
                      DateTime.now(),
                  isRead: false,
                );
              }
            }
          }
        }

        if (notifRes.reachable || trxRes.reachable) {
          final items = merged.values.toList()
            ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
          notificationsNotifier.value = items;
          await _saveToStorage();
          return;
        }
      }

      // Jika server sedang tidak terjangkau, muat cache terakhir milik sesi aktif
      final prefs = await SharedPreferences.getInstance();
      final List<String>? jsonList = prefs.getStringList(_storageKey);
      if (jsonList != null && jsonList.isNotEmpty) {
        final items = jsonList.map((str) => NotificationItem.fromJson(str)).toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
        notificationsNotifier.value = items;
      }
    } catch (e) {
      debugPrint('Error loading notifications: $e');
    }
  }

  /// Simpan perubahan ke local storage
  Future<void> _saveToStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final List<String> jsonList =
          notificationsNotifier.value.map((item) => item.toJson()).toList();
      await prefs.setStringList(_storageKey, jsonList);
    } catch (e) {
      debugPrint('Error saving notifications: $e');
    }
  }

  /// Tambah notifikasi transaksi berhasil (setelah terkonfirmasi backend)
  Future<void> addTransactionNotification({
    required String transactionId,
    required String title,
    required String description,
    required TransactionType type,
    double? amount,
    String? recipient,
  }) async {
    if (_processedTransactionIds.contains(transactionId)) {
      return;
    }
    _processedTransactionIds.add(transactionId);

    final newItem = NotificationItem(
      id: transactionId,
      title: title,
      description: description,
      category: NotificationCategory.transaksi,
      transactionType: type,
      amount: amount,
      recipient: recipient,
      timestamp: DateTime.now(),
    );

    final currentList = List<NotificationItem>.from(notificationsNotifier.value);
    currentList.removeWhere((item) => item.id == transactionId);
    currentList.insert(0, newItem);
    notificationsNotifier.value = currentList;

    await _saveToStorage();
  }

  /// Tambah notifikasi promo
  Future<void> addPromoNotification({
    required String id,
    required String title,
    required String description,
  }) async {
    if (notificationsNotifier.value.any((item) => item.id == id)) {
      return;
    }

    final newItem = NotificationItem(
      id: id,
      title: title,
      description: description,
      category: NotificationCategory.promo,
      timestamp: DateTime.now(),
    );

    final currentList = List<NotificationItem>.from(notificationsNotifier.value);
    currentList.insert(0, newItem);
    notificationsNotifier.value = currentList;

    await _saveToStorage();
  }

  /// Tambah notifikasi waktu sholat (disinkronkan ke Laravel bila login)
  Future<void> addPrayerNotification({
    required String prayerName,
    DateTime? prayerTime,
  }) async {
    final now = prayerTime ?? DateTime.now();
    final todayStr = "${now.year}-${now.month}-${now.day}";
    final prayerId = "sholat_${prayerName.toLowerCase()}_$todayStr";

    if (notificationsNotifier.value.any((item) => item.id == prayerId)) {
      return;
    }

    final newItem = NotificationItem(
      id: prayerId,
      title: "Waktu Sholat $prayerName Telah Tiba",
      description: "Saatnya menunaikan ibadah sholat $prayerName.",
      category: NotificationCategory.sholat,
      timestamp: now,
    );

    final currentList = List<NotificationItem>.from(notificationsNotifier.value);
    currentList.insert(0, newItem);
    notificationsNotifier.value = currentList;

    await _saveToStorage();

    final token = await ApiService.getToken();
    if (token != null && token.isNotEmpty) {
      await ApiService.pushNotification(
        id: prayerId,
        title: newItem.title,
        description: newItem.description,
        category: 'sholat',
      );
    }
  }

  List<NotificationItem> getAll() {
    final list = List<NotificationItem>.from(notificationsNotifier.value);
    list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return list;
  }

  List<NotificationItem> getTransactions() {
    final list = notificationsNotifier.value
        .where((item) => item.category == NotificationCategory.transaksi)
        .toList();
    list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return list;
  }

  List<NotificationItem> getPromos() {
    final list = notificationsNotifier.value
        .where((item) => item.category == NotificationCategory.promo)
        .toList();
    list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return list;
  }
}
