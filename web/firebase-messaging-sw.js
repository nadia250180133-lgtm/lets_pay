// Firebase Cloud Messaging Service Worker for Flutter Web (project: letspay-e61f0)
importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyCOCjA_94-SRbWB5A2zqx-75uvWdjnpB5Y',
  authDomain: 'letspay-e61f0.firebaseapp.com',
  projectId: 'letspay-e61f0',
  storageBucket: 'letspay-e61f0.firebasestorage.app',
  messagingSenderId: '499994768776',
  appId: '1:499994768776:web:2a9805451d75099538363d',
  measurementId: 'G-2SC9JPDNH5',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  const notification = payload.notification || {};
  const title = notification.title || "LET'S PAY";
  const options = {
    body: notification.body || '',
    icon: '/icons/Icon-192.png',
    data: payload.data || {},
  };
  return self.registration.showNotification(title, options);
});
