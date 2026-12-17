// File generated manually from Firebase CLI sdkconfig for project letspay-e61f0.
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for ios - '
          'register an iOS app in Firebase project letspay-e61f0 if needed.',
        );
      case TargetPlatform.macOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for macos.',
        );
      case TargetPlatform.windows:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for windows.',
        );
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for linux.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCOCjA_94-SRbWB5A2zqx-75uvWdjnpB5Y',
    appId: '1:499994768776:web:2a9805451d75099538363d',
    messagingSenderId: '499994768776',
    projectId: 'letspay-e61f0',
    authDomain: 'letspay-e61f0.firebaseapp.com',
    storageBucket: 'letspay-e61f0.firebasestorage.app',
    measurementId: 'G-2SC9JPDNH5',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAMrNrJ8ZtwgnhVbqCnJx6b7SQYYek9LX4',
    appId: '1:499994768776:android:c834e3656cafef9438363d',
    messagingSenderId: '499994768776',
    projectId: 'letspay-e61f0',
    storageBucket: 'letspay-e61f0.firebasestorage.app',
  );
}
