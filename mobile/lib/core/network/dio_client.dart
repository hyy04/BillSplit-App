import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Client Dio quản lý gọi RESTful API đến Backend ASP.NET Core
/// Tự động đính kèm JWT Bearer Token vào Header và xử lý lỗi mạng tập trung
class DioClient {
  static const String _defaultProdApiUrl = 'https://rachael-solutional-hank.ngrok-free.dev/api';
  static const String _emulatorApiUrl = 'http://10.0.2.2:5206/api';

  // Tự động nhận diện host:
  // - Cho phép ghi đè qua --dart-define=API_URL=...
  // - Trên Web: dùng chính origin truy cập (https://domain/api)
  // - Trên Android Studio máy ảo (Debug mode): dùng http://10.0.2.2:5206/api trực tiếp vào máy chủ PC tránh lỗi SSL/DNS
  // - Trên thiết bị thật hoặc Release APK: dùng ngrok HTTPS
  static String get defaultBaseUrl {
    const definedApi = String.fromEnvironment('API_URL');
    if (definedApi.isNotEmpty) return definedApi;

    if (kIsWeb) {
      final origin = Uri.base.origin.isNotEmpty ? Uri.base.origin : _defaultProdApiUrl;
      return '$origin/api';
    }

    if (kDebugMode && defaultTargetPlatform == TargetPlatform.android) {
      return _emulatorApiUrl;
    }

    return _defaultProdApiUrl;
  }

  final Dio dio;
  final FlutterSecureStorage secureStorage;

  DioClient({
    String? baseUrl,
    FlutterSecureStorage? storage,
  })  : secureStorage = storage ?? const FlutterSecureStorage(),
        dio = Dio(
          BaseOptions(
            baseUrl: baseUrl ?? defaultBaseUrl,
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 15),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'ngrok-skip-browser-warning': 'true',
            },
          ),
        ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await secureStorage.read(key: 'jwt_token');
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          return handler.next(options);
        },
        onError: (DioException error, handler) async {
          // Tự động chuyển đổi giữa 10.0.2.2 và ngrok nếu gặp lỗi bắt tay SSL hoặc ngắt kết nối mạng
          final isConnectionError = error.type == DioExceptionType.connectionError ||
              error.type == DioExceptionType.connectionTimeout ||
              error.error is HandshakeException ||
              error.error is SocketException;

          final retried = error.requestOptions.extra['retried_fallback'] == true;

          if (isConnectionError && !retried && !kIsWeb) {
            final currentBase = error.requestOptions.baseUrl;
            final altBase = currentBase.contains('10.0.2.2') ? _defaultProdApiUrl : _emulatorApiUrl;

            try {
              final newOptions = error.requestOptions;
              newOptions.baseUrl = altBase;
              newOptions.extra['retried_fallback'] = true;
              dio.options.baseUrl = altBase;

              final response = await dio.fetch(newOptions);
              return handler.resolve(response);
            } catch (_) {
              // Tiếp tục ném lỗi ban đầu nếu fallback cũng không thành công
            }
          }
          return handler.next(error);
        },
      ),
    );
  }
}
