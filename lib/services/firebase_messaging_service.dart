import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import '../firebase_options.dart';
import '../models/notification_model.dart';
import 'api_service.dart';
import 'firestore_service.dart';
import 'notification_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    debugPrint('FCM background message received: ${message.messageId}');
  } catch (e) {
    debugPrint('FCM background handler error: $e');
  }
}

class FirebaseMessagingService {
  FirebaseMessagingService._internal();
  static final FirebaseMessagingService instance =
      FirebaseMessagingService._internal();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  bool _initialized = false;
  String? _cachedToken;

  String? get currentToken => _cachedToken;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    try {
      if (!kIsWeb) {
        FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      }

      await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      await _fetchAndSyncToken();

      _messaging.onTokenRefresh.listen((newToken) async {
        _cachedToken = newToken;
        final user = FirebaseAuth.instance.currentUser;
        if (user != null) {
          await FirestoreService.instance.saveFcmToken(user.uid, newToken);
        }
      });

      FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
        await _handleForegroundMessage(message);
      });
    } catch (e) {
      debugPrint('FirebaseMessagingService.init error: $e');
    }
  }

  Future<void> _fetchAndSyncToken() async {
    try {
      // Pada Web tanpa VAPID key publik, getToken bisa gagal bila belum diset; tangani dengan aman.
      final token = await _messaging.getToken();
      if (token != null && token.isNotEmpty) {
        _cachedToken = token;
        debugPrint('FCM Token obtained (${kIsWeb ? 'web' : 'mobile'}): $token');
        final user = FirebaseAuth.instance.currentUser;
        if (user != null) {
          await FirestoreService.instance.saveFcmToken(user.uid, token);
        }
      }
    } catch (e) {
      debugPrint('FirebaseMessagingService.getToken skipped/error: $e');
    }
  }

  Future<void> syncTokenForCurrentUser() async {
    final user = FirebaseAuth.instance.currentUser;

    if (_cachedToken == null || _cachedToken!.isEmpty) {
      await _fetchAndSyncToken();
    }

    if (_cachedToken != null && _cachedToken!.isNotEmpty) {
      if (user != null) {
        await FirestoreService.instance.saveFcmToken(user.uid, _cachedToken!);
      }
      final apiToken = await ApiService.getToken();
      if (apiToken != null && apiToken.isNotEmpty) {
        await ApiService.syncFcmToken(
          fcmToken: _cachedToken!,
          firebaseUid: user?.uid,
        );
      }
    }
  }

  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    final title = message.notification?.title ??
        message.data['title']?.toString() ??
        "Info LET'S PAY";
    final body = message.notification?.body ??
        message.data['body']?.toString() ??
        '';
    final category = message.data['category']?.toString().toLowerCase() ?? 'promo';
    final msgId = message.messageId ??
        'fcm_${DateTime.now().millisecondsSinceEpoch}';

    if (category == 'transaksi') {
      final amount = double.tryParse(message.data['amount']?.toString() ?? '');
      await NotificationService.instance.addTransactionNotification(
        transactionId: msgId,
        title: title,
        description: body.isNotEmpty ? body : title,
        type: TransactionType.lainnya,
        amount: amount,
        recipient: message.data['recipient']?.toString(),
      );
    } else {
      await NotificationService.instance.addPromoNotification(
        id: msgId,
        title: title,
        description: body.isNotEmpty ? body : title,
      );
    }
  }
}
