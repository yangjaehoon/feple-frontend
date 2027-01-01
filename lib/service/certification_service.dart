import 'dart:typed_data';
import 'package:feple/common/util/dio_error_helper.dart';
import 'package:feple/common/util/image_upload_helper.dart';
import 'package:feple/model/my_certification_status.dart';
import 'package:feple/model/certification_model.dart';
import 'package:feple/model/festival_rating_summary.dart';
import 'package:feple/model/festival_review_page.dart';
import 'package:feple/common/util/response_parsing.dart';
import 'package:feple/network/dio_client.dart';

class CertificationService {
  /// 인증 사진 업로드 → 서버에 인증 신청
  Future<void> submit({
    required int festivalId,
    required Uint8List imageData,
  }) async {
    final presign = await ImageUploadHelper.compressAndUpload(
      presignEndpoint: '/certifications/presign',
      imageData: imageData,
    );
    await DioClient.dio.post(
      '/certifications',
      data: {
        'festivalId': festivalId,
        'photoKey': presign.objectKey,
      },
    );
  }

  /// 타 유저의 승인된 인증 뱃지 목록 조회 (공개, 최근 신청순)
  Future<List<CertificationModel>> getPublicCertifications(int userId) =>
      _fetchNewestFirst('/users/$userId/certifications');

  /// 내 인증 목록 조회 (최근 신청순)
  Future<List<CertificationModel>> getMyCertifications() =>
      _fetchNewestFirst('/certifications');

  /// 서버는 순서를 보장하지 않는다. 신청할 때마다 새 id가 붙으므로 id로 정렬한다.
  Future<List<CertificationModel>> _fetchNewestFirst(String path) async {
    final response = await DioClient.dio.get(path);
    return response.toModelList(CertificationModel.fromJson)
      ..sort((a, b) => b.id.compareTo(a.id));
  }

  /// 특정 페스티벌의 인증 상태 및 내 별점 정보 단건 조회
  Future<MyCertificationStatus> getMyCertificationStatus(int festivalId) async {
    final response = await DioClient.dio.get(
      '/certifications/cert-state',
      queryParameters: {'festivalId': festivalId},
    );
    return MyCertificationStatus.fromJson(extractJsonMap(response.data));
  }

  /// 인증된 페스티벌에 별점 및 한줄 후기 제출
  Future<void> submitRating(int certId, int rating, String? review) async {
    await withBannedWordCheck(
      () => DioClient.dio.put(
        '/certifications/$certId/rating',
        data: {'rating': rating, 'review': review},
      ),
      defaultField: 'review',
    );
  }

  /// 페스티벌 리뷰 목록 + 별점 통계 조회 (별점 시트용)
  Future<FestivalReviewPage> getFestivalReviews(int festivalId, {int page = 0}) async {
    final response = await DioClient.dio.get(
      '/certifications/festival/$festivalId/reviews',
      queryParameters: {'page': page},
    );
    return FestivalReviewPage.fromJson(extractJsonMap(response.data));
  }

  /// 리뷰 추천 토글 (command only — CQS. 호출자에서 낙관적 업데이트 사용)
  Future<void> toggleReviewLike(int reviewId) =>
      DioClient.dio.post('/certifications/$reviewId/review-like');

  /// 페스티벌의 평균 별점 및 평가 수 조회
  Future<FestivalRatingSummary> getFestivalRating(int festivalId) async {
    final response = await DioClient.dio.get('/certifications/festival/$festivalId/rating');
    return FestivalRatingSummary.fromJson(extractJsonMap(response.data));
  }
}
