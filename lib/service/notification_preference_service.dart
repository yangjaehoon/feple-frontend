import 'package:dio/dio.dart';
import 'package:feple/model/notification_preference_model.dart';
import 'package:feple/network/api_cache_store.dart';
import 'package:feple/network/dio_client.dart';

class NotificationPreferenceService {
  Future<NotificationPreferenceModel> getPreferences() async {
    // 저장할 때 모든 항목을 함께 보내므로, 옛 값을 보여주면 다른 기기에서 바꾼
    // 설정을 덮어쓴다 — 저장된 응답 대신 항상 서버 값을 받는다.
    final response = await DioClient.dio.get(
      '/users/me/notification-preferences',
      options: Options(extra: const {skipCacheExtraKey: true}),
    );
    return NotificationPreferenceModel.fromJson(response.data as Map<String, dynamic>);
  }

  Future<void> updatePreferences(NotificationPreferenceModel prefs) =>
      DioClient.dio.put(
        '/users/me/notification-preferences',
        data: {
          'certEnabled': prefs.certEnabled,
          'commentEnabled': prefs.commentEnabled,
          'festivalEnabled': prefs.festivalEnabled,
          'songRequestEnabled': prefs.songRequestEnabled,
          'quietHoursEnabled': prefs.quietHoursEnabled,
        },
      );
}
