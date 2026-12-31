import 'json_reader.dart';

class FestivalReview {
  final int reviewId;
  final String nickname;
  final int rating;
  final String? userReview;
  final String? ratedAt;
  final int likeCount;
  final bool likedByMe;

  /// 내 후기면 신고 버튼을 숨긴다 (서버도 자기 후기 신고를 거부).
  final bool mine;

  const FestivalReview({
    required this.reviewId,
    required this.nickname,
    required this.rating,
    this.userReview,
    this.ratedAt,
    this.likeCount = 0,
    this.likedByMe = false,
    this.mine = false,
  });

  factory FestivalReview.fromJson(Map<String, dynamic> json) => FestivalReview(
        reviewId: json.integer('reviewId'),
        nickname: json.str('nickname'),
        rating: json.integer('rating'),
        userReview: json.strOrNull('userReview'),
        ratedAt: json.strOrNull('ratedAt'),
        likeCount: json.integer('likeCount'),
        likedByMe: json.boolean('likedByMe'),
        mine: json.boolean('mine'),
      );
}
