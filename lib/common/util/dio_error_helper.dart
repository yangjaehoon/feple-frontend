import 'dart:async';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:feple/common/exception/banned_word_exception.dart';

bool isDioConflict(Object e) {
  return e is DioException && e.response?.statusCode == 409;
}

bool isNotFound(Object e) {
  return e is DioException && e.response?.statusCode == 404;
}

/// 네트워크 연결 자체가 안 되는 경우 (오프라인, 타임아웃 등).
/// 서버 응답 오류(4xx/5xx)는 포함하지 않음 — 응답이 있으면(`response != null`)
/// 서버에 도달한 것이므로 오프라인으로 보지 않는다 (`unknown` 타입에 응답 파싱
/// 실패가 섞여 들어오는 경우를 배제).
bool isOffline(Object e) =>
    e is DioException &&
    e.response == null &&
    (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.unknown);

/// 400 BAD_WORD 응답이면 [BannedWordException] throw, 아니면 아무것도 하지 않음.
/// 서비스 레이어의 DioException catch 블록에서 rethrow 전에 호출.
void throwIfBannedWord(DioException e, {String defaultField = 'content'}) {
  if (e.response?.statusCode == 400) {
    final data = e.response?.data;
    if (data is Map && data['code'] == 'BAD_WORD') {
      throw BannedWordException(data['field'] as String? ?? defaultField);
    }
  }
}

/// [request] 실행 중 DioException이 BAD_WORD 응답이면 [BannedWordException]으로 변환해 던짐.
/// 게시글/댓글 작성·수정 등 금칙어 검사가 필요한 서비스 메서드에서 공통으로 사용.
Future<T> withBannedWordCheck<T>(
  Future<T> Function() request, {
  String defaultField = 'content',
}) async {
  try {
    return await request();
  } on DioException catch (e) {
    throwIfBannedWord(e, defaultField: defaultField);
    rethrow;
  }
}

/// 타임아웃·연결 오류면 'connection_error', 그 외(서버 에러 포함)면 [operationErrorKey] 반환.
String networkAwareErrorKey(Object e, String operationErrorKey) {
  // S3 업로드는 Dio가 아닌 http로 보내 타임아웃이 TimeoutException으로 온다
  if (e is TimeoutException) return 'connection_error';
  if (e is DioException) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return 'connection_error';
      default:
        break;
    }
  }
  return operationErrorKey;
}

/// 조회(읽기) 실패 시 스낵바·에러 위젯에 표시할 지역화 문자열.
/// 오프라인/타임아웃이면 '연결 오류', 그 외(서버 오류 등)면 '데이터를 불러오지 못함'.
String fetchFailureText(Object e) =>
    networkAwareErrorKey(e, 'err_fetch_data').tr();
