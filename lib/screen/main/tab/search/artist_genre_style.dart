import 'package:feple/common/common.dart';
import 'package:feple/model/artist_model.dart';

/// 아티스트 장르 원문(예: 'Hip-hop', '댄스')을 i18n 라벨로 변환.
/// 매핑에 없는 장르는 원문 그대로 표시.
String artistGenreLabel(String genre) => switch (genre) {
  'Band'    => 'genre_band'.tr(),
  'Hip-hop' => 'genre_hip_hop'.tr(),
  'Indie'   => 'genre_indie'.tr(),
  'Ballad'  => 'genre_ballad'.tr(),
  'R&B'     => 'genre_rnb'.tr(),
  '댄스'     => 'genre_dance'.tr(),
  '아이돌'   => 'genre_idol'.tr(),
  '국악'     => 'genre_gugak'.tr(),
  '트로트'   => 'genre_trot'.tr(),
  _         => genre,
};

/// 아티스트 목록에서 중복 없는 장르 목록을 정렬해 추출.
List<String> extractArtistGenres(List<Artist> artists) =>
    artists.expand((a) => a.genres).toSet().toList()..sort();

// "전체" 다음에 노출할 우선순위 — 나머지 장르는 그 뒤에 기존 정렬 순서대로 붙는다.
const List<String> _genrePriorityOrder = ['Band', 'Indie', 'Hip-hop', 'R&B', 'Ballad'];

/// 자주 찾는 장르를 앞에 두고 나머지는 원래 순서대로 잇는다.
List<String> sortGenresByPriority(List<String> genres) {
  final prioritized = _genrePriorityOrder.where(genres.contains);
  final rest = genres.where((g) => !_genrePriorityOrder.contains(g));
  return [...prioritized, ...rest];
}
