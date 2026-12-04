import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import '../network/dio_client.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  debugPrint('FCM background message: ${message.messageId} - ${message.notification?.title}');
}

class FcmNotificationService {
  final DioClient dioClient;
  static bool _firebaseInitialized = false;

  FcmNotificationService({required this.dioClient});

  /// Khởi tạo Firebase Core 1 lần duy nhất khi mở app
  static Future<void> initializeFirebase() async {
    if (_firebaseInitialized) return;
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
      _firebaseInitialized = true;
      debugPrint('Firebase Core initialized successfully');
    } catch (e) {
      debugPrint('Firebase initializeApp error: $e');
    }
  }

  /// Thiết lập quyền thông báo & lấy Token thiết bị gửi lên Backend
  Future<String?> setupFcm() async {
    try {
      final messaging = FirebaseMessaging.instance;

      // 1. Xin quyền hiển thị thông báo
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );

      if (settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional) {
        // 2. Lấy FCM Token thiết bị
        final token = await messaging.getToken();
        if (token != null && token.isNotEmpty) {
          debugPrint('FCM Device Token: $token');
          await updateTokenToServer(token);
        }

        // 3. Lắng nghe nếu Token thay đổi
        messaging.onTokenRefresh.listen((newToken) {
          debugPrint('FCM Token refreshed: $newToken');
          updateTokenToServer(newToken);
        });

        // 4. Lắng nghe thông báo khi app đang mở (Foreground)
        FirebaseMessaging.onMessage.listen((RemoteMessage message) {
          debugPrint('Foreground notification: ${message.notification?.title} - ${message.notification?.body}');
        });

        return token;
      } else {
        debugPrint('User declined notification permission');
      }
    } catch (e) {
      debugPrint('FCM setup error: $e');
    }
    return null;
  }

  /// Lưu FCM Token của máy người dùng lên server
  Future<void> updateTokenToServer(String token) async {
    try {
      await dioClient.dio.post(
        '/users/fcm-token',
        data: {'fcmToken': token},
      );
      debugPrint('FCM token synced to server successfully');
    } catch (e) {
      debugPrint('Error syncing FCM token to server: $e');
    }
  }
}
