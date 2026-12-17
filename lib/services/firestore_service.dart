import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../models/notification_model.dart';
import 'auth_service.dart';

class FirestoreService {
  FirestoreService._internal();
  static final FirestoreService instance = FirestoreService._internal();

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _usersRef =>
      _db.collection('users');

  /// Simpan atau perbarui profil user di `users/{uid}` sesuai aturan Firestore.
  Future<void> saveUserProfile(String uid, UserModel user) async {
    try {
      final docRef = _usersRef.doc(uid);
      final existing = await docRef.get();

      final safeName = user.name.trim().isNotEmpty ? user.name.trim() : 'Pengguna';
      final safePin = user.pin.trim().length >= 4 ? user.pin.trim() : AuthService.defaultPin;
      final safeAccount = user.accountNumber.trim().isNotEmpty
          ? user.accountNumber.trim()
          : '5678901234';
      final safeBalance = user.balance < 0 ? 0.0 : user.balance;

      if (!existing.exists) {
        await docRef.set({
          'uid': uid,
          'name': safeName,
          'nik': user.nik.trim(),
          'email': user.email.trim().toLowerCase(),
          'phone': user.phone.trim(),
          'pin': safePin,
          'accountNumber': safeAccount,
          'balance': safeBalance,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        await docRef.update({
          'name': safeName,
          'nik': user.nik.trim(),
          'phone': user.phone.trim(),
          'pin': safePin,
          'accountNumber': safeAccount,
          'balance': safeBalance,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (e) {
      debugPrint('FirestoreService.saveUserProfile error: $e');
    }
  }

  /// Ambil profil user dari `users/{uid}`.
  Future<UserModel?> getUserProfile(String uid) async {
    try {
      final snapshot = await _usersRef.doc(uid).get();
      if (!snapshot.exists) return null;
      final data = snapshot.data();
      if (data == null) return null;
      return UserModel.fromJson(data);
    } catch (e) {
      debugPrint('FirestoreService.getUserProfile error: $e');
      return null;
    }
  }

  /// Perbarui saldo user di `users/{uid}`.
  Future<void> updateUserBalance(String uid, double newBalance) async {
    try {
      await _usersRef.doc(uid).update({
        'balance': newBalance < 0 ? 0.0 : newBalance,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('FirestoreService.updateUserBalance error: $e');
    }
  }

  /// Perbarui PIN user di `users/{uid}`.
  Future<void> updateUserPin(String uid, String newPin) async {
    try {
      await _usersRef.doc(uid).update({
        'pin': newPin,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('FirestoreService.updateUserPin error: $e');
    }
  }

  /// Simpan FCM token ke `users/{uid}` jika dokumen profil sudah tersedia.
  Future<void> saveFcmToken(String uid, String token) async {
    if (token.isEmpty) return;
    try {
      final docRef = _usersRef.doc(uid);
      final snapshot = await docRef.get();
      if (snapshot.exists) {
        await docRef.update({
          'fcmToken': token,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (e) {
      debugPrint('FirestoreService.saveFcmToken error: $e');
    }
  }

  /// Catat transaksi baru dan perbarui saldo secara atomik via WriteBatch.
  Future<bool> recordTransaction({
    required String uid,
    required Map<String, dynamic> transactionData,
    required double newBalance,
  }) async {
    try {
      final userRef = _usersRef.doc(uid);
      final trxId = (transactionData['transactionNumber']?.toString().isNotEmpty ?? false)
          ? transactionData['transactionNumber'].toString()
          : userRef.collection('transactions').doc().id;
      final trxRef = userRef.collection('transactions').doc(trxId);

      String nonEmpty(dynamic val, String fallback) {
        final s = val?.toString().trim() ?? '';
        return s.isNotEmpty ? s : fallback;
      }

      double nonNegative(dynamic val) {
        final numVal = (val as num?)?.toDouble() ?? 0.0;
        return numVal < 0 ? 0.0 : numVal;
      }

      final amount = nonNegative(transactionData['amount']);
      final adminFee = nonNegative(transactionData['adminFee']);
      final totalAmount = transactionData['totalAmount'] != null
          ? nonNegative(transactionData['totalAmount'])
          : amount + adminFee;

      final payload = <String, dynamic>{
        'transactionType': nonEmpty(transactionData['transactionType'], 'Transaksi'),
        'provider': nonEmpty(transactionData['provider'], "LET'S PAY"),
        'recipientName': nonEmpty(transactionData['recipientName'], 'Penerima'),
        'accountNumber': nonEmpty(transactionData['accountNumber'], '-'),
        'sourceAccountName': nonEmpty(transactionData['sourceAccountName'], 'Pengguna'),
        'sourceBank': nonEmpty(transactionData['sourceBank'], "LET'S PAY"),
        'sourceAccountNumber': nonEmpty(transactionData['sourceAccountNumber'], '-'),
        'amount': amount,
        'adminFee': adminFee,
        'totalAmount': totalAmount,
        'receiptNumber': nonEmpty(transactionData['receiptNumber'], trxId),
        'transactionNumber': trxId,
        'terminalId': nonEmpty(transactionData['terminalId'], '*********7890'),
        'dateTime': transactionData['dateTime'] ?? DateTime.now().toIso8601String(),
        'createdAt': FieldValue.serverTimestamp(),
      };

      final batch = _db.batch();
      batch.set(trxRef, payload);
      batch.update(userRef, {
        'balance': newBalance < 0 ? 0.0 : newBalance,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();
      return true;
    } catch (e) {
      debugPrint('FirestoreService.recordTransaction error: $e');
      return false;
    }
  }

  /// Ambil daftar transaksi user dan urutkan secara lokal (menghindari kebutuhan composite index).
  Future<List<Map<String, dynamic>>> fetchTransactions(String uid) async {
    try {
      final snapshot = await _usersRef.doc(uid).collection('transactions').get();
      final list = snapshot.docs.map((doc) {
        final data = Map<String, dynamic>.from(doc.data());
        data['id'] = doc.id;
        return data;
      }).toList();

      DateTime parseDate(dynamic v) {
        if (v is Timestamp) return v.toDate();
        if (v is String) return DateTime.tryParse(v) ?? DateTime.fromMillisecondsSinceEpoch(0);
        return DateTime.fromMillisecondsSinceEpoch(0);
      }

      list.sort((a, b) => parseDate(b['dateTime']).compareTo(parseDate(a['dateTime'])));
      return list;
    } catch (e) {
      debugPrint('FirestoreService.fetchTransactions error: $e');
      return [];
    }
  }

  /// Simpan notifikasi ke `users/{uid}/notifications/{notifId}`.
  Future<void> saveNotification(String uid, NotificationItem item) async {
    try {
      await _usersRef
          .doc(uid)
          .collection('notifications')
          .doc(item.id)
          .set(item.toMap());
    } catch (e) {
      debugPrint('FirestoreService.saveNotification error: $e');
    }
  }

  /// Ambil notifikasi user dari Firestore dan urutkan secara lokal.
  Future<List<NotificationItem>> fetchNotifications(String uid) async {
    try {
      final snapshot = await _usersRef.doc(uid).collection('notifications').get();
      final items = snapshot.docs.map((doc) {
        final data = Map<String, dynamic>.from(doc.data());
        if (data['timestamp'] is Timestamp) {
          data['timestamp'] = (data['timestamp'] as Timestamp).toDate().toIso8601String();
        }
        return NotificationItem.fromMap(data);
      }).toList();

      items.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return items;
    } catch (e) {
      debugPrint('FirestoreService.fetchNotifications error: $e');
      return [];
    }
  }

  /// Tandai notifikasi sebagai sudah dibaca.
  Future<void> markNotificationRead(String uid, String notifId) async {
    try {
      await _usersRef
          .doc(uid)
          .collection('notifications')
          .doc(notifId)
          .update({'isRead': true});
    } catch (e) {
      debugPrint('FirestoreService.markNotificationRead error: $e');
    }
  }
}
