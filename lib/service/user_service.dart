import 'package:dio/dio.dart';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/util/image_upload_helper.dart';
import 'package:feple/common/util/response_parsing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:feple/model/festival_model.dart';
import 'package:feple/model/followed_artist.dart';
import 'package:feple/model/nickname_check_result.dart';
import 'package:feple/model/user_model.dart';
import 'package:feple/model/withdrawal_reason.dart';
import 'package:feple/network/api_cache_store.dart';
import 'package:feple/network/dio_client.dart';

class UserService {
  Future<AppUser> fetchUser(int userId) async {
    final response = await DioClient.dio.get('/users/$userId');
    return AppUser.fromJson(extractJsonMap(response.data));
  }

  /// 로그인한 사용자 자신의 프로필. 이 결과는 화면의 최신 프로필을 덮어쓰므로 캐시를
  /// 쓰지 않는다 — 며칠 지난 캐시가 방금 받은 프로필을 되돌려 놓는다. 서버에 닿지
  /// 못하면 예외를 던지고, 호출부는 이미 가진 프로필을 유지한다.
  Future<AppUser> fetchMyProfile(int userId) async {
    final response = await DioClient.dio.get(
      '/users/$userId',
      options: Options(extra: const {skipCacheExtraKey: true}),
    );
    return AppUser.fromJson(extractJsonMap(response.data));
  }

  /// 토큰의 주인을 서버에 확인한다. 캐시로 먼저 답하면 옛 프로필이 되살아나고 죽은
  /// 토큰도 걸러지지 않으므로 항상 서버에 묻는다. 오프라인일 때의 캐시 폴백은 남긴다 —
  /// 기기에 저장된 유저 정보가 없을 때 세션을 복구할 유일한 수단이다.
  Future<AppUser> fetchUserFromToken(String token) async {
    final response = await DioClient.dio.get(
      '/users/me',
      options: Options(
        headers: {'Authorization': 'Bearer $token'},
        extra: const {'refresh': true},
      ),
    );
    return AppUser.fromJson(extractJsonMap(response.data));
  }

  Future<void> deleteUser(int userId, WithdrawalReason reason, {String? detail}) async {
    await DioClient.dio.delete('/users/$userId', data: {
      'reason': reason.apiValue,
      if (detail != null && detail.isNotEmpty) 'detail': detail,
    });
  }

  Future<List<FollowedArtist>> fetchFollowingArtists(int userId) async {
    final response = await DioClient.dio.get('/users/$userId/following');
    return response.toModelList(FollowedArtist.fromJson);
  }

  Future<List<FestivalModel>> fetchLikedFestivals(int userId) async {
    final response = await DioClient.dio.get('/users/$userId/liked-festivals');
    return response.toModelList(FestivalModel.fromJson);
  }

  /// 새 사진의 주소를 돌려준다 — 서버가 옛 사진 파일을 지우므로 바로 바꿔 보여줘야 한다.
  Future<String?> updateProfileImage(int userId, XFile image) async {
    // 원본(최대 12MP)을 그대로 멀티파트로 올리면 현장 저신호에서 자주 실패 →
    // JPEG로 압축 후 전송. 경로 기반 압축이라 원본을 힙에 통째로 올리지 않음
    final compressed = await ImageUploadHelper.compressFileToJpeg(image.path);
    final formData = FormData.fromMap({
      'file': MultipartFile.fromBytes(
        compressed,
        filename: 'profile.jpg',
        contentType: DioMediaType('image', 'jpeg'),
      ),
    });
    final response =
        await DioClient.dio.post('/users/$userId/profile-image', data: formData);
    return AppUser.fromJson(extractJsonMap(response.data)).profileImageUrl;
  }

  Future<void> updateNickname(int userId, String nickname) =>
      DioClient.dio.put('/users/$userId', data: {'nickname': nickname});

  Future<void> updateBio(int userId, String bio) => withBannedWordCheck(
        () => DioClient.dio.patch('/users/$userId/bio', data: {'bio': bio}),
        defaultField: 'bio',
      );

  Future<NicknameCheckResult> checkNicknameAvailability(
    String nickname, {
    int? excludeUserId,
  }) async {
    final response = await DioClient.dio.get(
      '/users/check-nickname',
      queryParameters: {
        'nickname': nickname,
        'excludeUserId': ?excludeUserId,
      },
      // 그 사이 다른 사람이 가져갔을 수 있어 매번 서버에 묻는다
      options: Options(extra: const {skipCacheExtraKey: true}),
    );
    return NicknameCheckResult.fromJson(response.data as Map<String, dynamic>);
  }
}
