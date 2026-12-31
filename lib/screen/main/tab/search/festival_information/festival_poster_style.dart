import 'package:feple/common/theme/color/abs_theme_colors.dart';
import 'package:feple/model/poster_cert_state.dart';
import 'package:flutter/material.dart';

/// 페스티벌 장르 코드(백엔드 enum 문자열)를 i18n 키로 변환. 매핑에 없는 코드는 null.
String? genreI18nKey(String genre) => switch (genre) {
      'BAND'    => 'genre_band',
      'HIP_HOP' => 'genre_hip_hop',
      'INDIE'   => 'genre_indie',
      'BALLAD'  => 'genre_ballad',
      'RNB'     => 'genre_rnb',
      'DANCE'   => 'genre_dance',
      'IDOL'    => 'genre_idol',
      'GUGAK'   => 'genre_gugak',
      'ETC'     => 'genre_etc',
      _         => null,
    };

String? ageI18nKey(String age) => switch (age) {
      'ALL_AGES' => 'age_all',
      'AGE_7'    => 'age_7',
      'AGE_8'    => 'age_8',
      'AGE_12'   => 'age_12',
      'AGE_14'   => 'age_14',
      'AGE_15'   => 'age_15',
      'AGE_19'   => 'age_19',
      _          => null,
    };

Color ageDisplayColor(String age) => switch (age) {
      'ALL_AGES' => AppColors.ageRatingBlue,
      'AGE_7'    => AppColors.ageRatingTeal,
      'AGE_8'    => AppColors.ageRatingLightGreen,
      'AGE_12'   => AppColors.ageRatingGreen,
      'AGE_14'   => AppColors.ageRatingAmber,
      'AGE_15'   => AppColors.ageRatingOrange,
      'AGE_19'   => AppColors.ageRatingRed,
      _          => Colors.white,
    };

extension CertStateStyle on PosterCertState {
  /// 인증을 새로 제출할 수 없을 때 보여줄 안내의 i18n 키. 제출할 수 있으면 null.
  String? get noticeKey => switch (this) {
        PosterCertState.certified => 'cert_already_approved',
        PosterCertState.pending   => 'cert_pending_notice',
        PosterCertState.none      => null,
      };

  IconData get icon => this == PosterCertState.pending
      ? Icons.hourglass_top_rounded
      : Icons.verified_rounded;

  Color color(AbstractThemeColors colors) => switch (this) {
        PosterCertState.certified => colors.activate.withValues(alpha: 0.7),
        PosterCertState.pending   => AppColors.statusPending,
        PosterCertState.none      => Colors.white,
      };

  Color? bgColor(AbstractThemeColors colors) => switch (this) {
        PosterCertState.certified => colors.activate.withValues(alpha: 0.35),
        PosterCertState.pending   => AppColors.statusPending.withValues(alpha: 0.25),
        PosterCertState.none      => null,
      };
}
