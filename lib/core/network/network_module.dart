import 'package:dio/dio.dart';
import 'package:injectable/injectable.dart';

@module
abstract class NetworkModule {
  @lazySingleton
  Dio get dio => createAppDio(
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      );

  /// Creates a [Dio] instance with standard timeouts and transient-error retry.
  static Dio createAppDio({
    Duration connectTimeout = const Duration(seconds: 15),
    Duration receiveTimeout = const Duration(seconds: 15),
    Duration sendTimeout = const Duration(seconds: 15),
    Map<String, dynamic>? headers,
    int maxRetries = 2,
  }) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout,
        sendTimeout: sendTimeout,
        headers: headers,
      ),
    );
    dio.interceptors.add(_TransientRetryInterceptor(dio, maxRetries: maxRetries));
    return dio;
  }
}

class _TransientRetryInterceptor extends Interceptor {
  _TransientRetryInterceptor(this._dio, {this.maxRetries = 2});

  final Dio _dio;
  final int maxRetries;

  static const _retryKey = '__retryCount';

  bool _shouldRetry(DioException err) {
    final method = err.requestOptions.method.toUpperCase();
    // Only retry idempotent requests to avoid duplicating side effects.
    if (method != 'GET' && method != 'HEAD') return false;

    switch (err.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return true;
      case DioExceptionType.badResponse:
        final status = err.response?.statusCode;
        return status == 429 || status == 502 || status == 503 || status == 504;
      default:
        return false;
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final attempt = (err.requestOptions.extra[_retryKey] as int?) ?? 0;
    if (attempt >= maxRetries || !_shouldRetry(err)) {
      return handler.next(err);
    }

    err.requestOptions.extra[_retryKey] = attempt + 1;
    final delayMs = 400 * (1 << attempt); // 400ms, 800ms
    await Future<void>.delayed(Duration(milliseconds: delayMs));

    try {
      final response = await _dio.fetch<dynamic>(err.requestOptions);
      return handler.resolve(response);
    } on DioException catch (retryErr) {
      return handler.next(retryErr);
    }
  }
}
