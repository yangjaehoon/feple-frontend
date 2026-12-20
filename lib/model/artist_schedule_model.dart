import 'date_format.dart';
import 'json_reader.dart';
import 'localized_text.dart';

enum EventType {
  festival,
  fanMeeting,
  tvShow;

  /// 알 수 없는 값이면 null. 호출부가 폴백을 정한다.
  static EventType? fromString(String? value) => switch (value) {
        'FESTIVAL' => EventType.festival,
        'FAN_MEETING' => EventType.fanMeeting,
        'TV_SHOW' => EventType.tvShow,
        _ => null,
      };
}

class ArtistScheduleModel {
  final int festivalId;
  final String title;
  final String? description;
  final String? location;
  final String? startDate;
  final String? endDate;

  /// 실제 출연일(이른 날짜순). 날짜 미정이면 비어 있고, 이때 [startDate]~[endDate]는
  /// 페스티벌 기간이다.
  final List<String> performanceDates;
  final String? posterUrl;
  final EventType eventType;
  final List<CoArtistInfo> coArtists;

  const ArtistScheduleModel({
    required this.festivalId,
    required this.title,
    this.description,
    this.location,
    this.startDate,
    this.endDate,
    this.performanceDates = const [],
    this.posterUrl,
    required this.eventType,
    required this.coArtists,
  });

  bool get isPast {
    final dateStr = endDate ?? startDate;
    if (dateStr == null) return false;
    final date = DateTime.tryParse(dateStr);
    if (date == null) return false;
    final today = DateTime.now();
    return date.isBefore(DateTime(today.year, today.month, today.day));
  }

  /// 화면에 표시할 날짜. 하루씩 떨어져 출연하면 중간 날짜에도 출연하는 것처럼 보이지
  /// 않도록 출연일을 하나씩 나열한다.
  /// 예) 이어진 날짜 '2026.08.07 ~ 2026.08.08', 떨어진 날짜 '2026.08.07 · 08.09'
  String get dateLabel =>
      _isSeparated ? formatDateList(performanceDates) : _dateRange;

  bool get _isSeparated => hasSeparatedDates(performanceDates);

  /// 기기 캘린더에 저장할 종료일. 캘린더는 한 번에 일정 하나만 추가할 수 있어, 떨어진
  /// 날짜면 출연하지 않는 날까지 덮지 않도록 첫 출연일 하루로 저장하고 전체 출연일은
  /// [calendarDescription]에 적는다.
  String? get calendarEndDate => _isSeparated ? startDate : endDate;

  String get calendarDescription => [
        if (_isSeparated) dateLabel,
        if (description != null && description!.isNotEmpty) description!,
      ].join('\n');

  String get _dateRange {
    final start = formatShortDate(startDate);
    if (start == null) return '';
    final end = formatShortDate(endDate);
    return (end != null && end != start) ? '$start ~ $end' : start;
  }

  factory ArtistScheduleModel.fromJson(Map<String, dynamic> json) {
    return ArtistScheduleModel(
      festivalId: json.integer('festivalId'),
      title: json.str('title'),
      description: json.strOrNull('description'),
      location: json.strOrNull('location'),
      startDate: json.strOrNull('startDate'),
      endDate: json.strOrNull('endDate'),
      performanceDates: json.stringList('performanceDates'),
      posterUrl: json.strOrNull('posterUrl'),
      eventType: EventType.fromString(json.strOrNull('eventType')) ??
          EventType.festival,
      coArtists:
          json.objectList('coArtists').map(CoArtistInfo.fromJson).toList(),
    );
  }
}

/// 아티스트 일정 목록에서 반복되던 지난/예정 분류를 공용화.
extension ArtistScheduleListExtension on List<ArtistScheduleModel> {
  List<ArtistScheduleModel> get upcoming => where((e) => !e.isPast).toList();
  List<ArtistScheduleModel> get past => where((e) => e.isPast).toList();
}

class CoArtistInfo {
  final int artistId;
  final String artistName;
  final String artistNameEn;
  final String? profileImageUrl;

  const CoArtistInfo({
    required this.artistId,
    required this.artistName,
    this.artistNameEn = '',
    this.profileImageUrl,
  });

  String displayName(bool isEnglish) => pickLocalized(isEnglish, artistName, artistNameEn);

  factory CoArtistInfo.fromJson(Map<String, dynamic> json) {
    return CoArtistInfo(
      artistId: json.integer('artistId'),
      artistName: json.str('artistName'),
      artistNameEn: json.str('artistNameEn'),
      profileImageUrl: json.strOrNull('profileImageUrl'),
    );
  }
}
