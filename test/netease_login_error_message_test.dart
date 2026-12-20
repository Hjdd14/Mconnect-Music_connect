import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/network/api_exception.dart';
import 'package:mconnect/l10n/l10n.dart';
import 'package:mconnect/platform/netease/netease_api.dart';
import 'package:mconnect/platform/netease/netease_platform.dart';

/// 一个"请求必然失败"的 Dio。
///
/// [innerError] 决定失败被包装成什么：真正的传输错误（DioException 自己就是
/// 失败源）或 [PlatformErrorInterceptor] 已经翻译好的 [ApiException]（挂在
/// `DioException.error` 上，见 `platform_http.dart`）。
Dio _failingDio({
  DioExceptionType type = DioExceptionType.connectionError,
  Object? innerError,
  int? statusCode,
  String message =
      'DioException [connection error]: SocketException: '
      'Failed host lookup: music.163.com',
}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://music.163.com'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        handler.reject(
          DioException(
            requestOptions: options,
            type: type,
            message: message,
            error: innerError,
            response: statusCode == null
                ? null
                : Response<dynamic>(
                    requestOptions: options,
                    statusCode: statusCode,
                  ),
          ),
        );
      },
    ),
  );
  return dio;
}

NeteasePlatform _platform(Dio dio) =>
    NeteasePlatform(api: NeteaseApi(dio: dio));

void main() {
  group('网易云手机号登录的失败文案', () {
    test('sendPhoneCode：传输错误不把 DioException.toString() 当文案', () async {
      final result = await _platform(_failingDio())
          .sendPhoneCode('13800000000');

      expect(result.success, isFalse);
      expect(result.error, isNotNull);
      expect(
        result.error,
        isNot(contains('DioException')),
        reason: '用户看到堆栈是上一版的回归（error: e.toString()）',
      );
      expect(result.error, zhAppLocalizations.netConnectionFailed);
    });

    test('loginByPhone：传输错误同样只显示本地化文案', () async {
      final result = await _platform(
        _failingDio(type: DioExceptionType.receiveTimeout),
      ).loginByPhone('13800000000', '1234');

      expect(result.success, isFalse);
      expect(result.error, isNotNull);
      expect(result.error, isNot(contains('DioException')));
      expect(result.error, isNot(contains('uri=')));
    });

    test('拦截器已翻译的 ApiException 原样透出（不被二次包装）', () async {
      final sentinel = zhAppLocalizations.netLoginExpired;
      final result = await _platform(
        _failingDio(
          type: DioExceptionType.badResponse,
          statusCode: 401,
          innerError: LoginExpiredException(),
        ),
      ).loginByPhone('13800000000', '1234');

      expect(result.success, isFalse);
      expect(result.error, sentinel);
      expect(result.error, isNot(contains('DioException')));
    });

    test('文案里不出现裸的 "Exception:" 前缀', () async {
      final result = await _platform(_failingDio())
          .sendPhoneCode('13800000000');

      expect(result.error, isNotNull);
      expect(result.error, isNot(startsWith('Exception')));
    });
  });
}
