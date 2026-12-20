/// 서버가 준 ISO 8601 문자열을 [DateTime]으로 파싱한다. 값이 없거나 형식이
/// 잘못되면 epoch(1970-01-01 UTC)로 폴백한다 — 잘못된 한 건 때문에 목록 전체
/// 파싱이 예외로 실패하지 않도록.
DateTime parseServerDateTime(String? iso) =>
    DateTime.tryParse(iso ?? '') ??
    DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

/// ISO 8601 문자열을 'yyyy.MM.dd' 형식으로 변환. 파싱 실패 시 원본 문자열, null이면 null 반환.
String? formatShortDate(String? iso) {
  if (iso == null) return null;
  try {
    final dt = DateTime.parse(iso);
    return '${dt.year}.${dt.month.toString().padLeft(2, '0')}.${dt.day.toString().padLeft(2, '0')}';
  } catch (_) {
    return iso;
  }
}

/// ISO 날짜 목록(이른 날짜순)에 하루 넘게 벌어진 구간이 있는지. 파싱할 수 없는 값은 무시한다.
bool hasSeparatedDates(List<String> isoDates) {
  final dates = isoDates.map(DateTime.tryParse).nonNulls.toList();
  for (var i = 1; i < dates.length; i++) {
    final previous = dates[i - 1];
    final nextDay = DateTime(previous.year, previous.month, previous.day + 1);
    if (dates[i].isAfter(nextDay)) return true;
  }
  return false;
}

/// ISO 날짜 목록을 '2026.08.07 · 08.09'처럼 나열한다. 연도는 바뀔 때만 표시한다.
String formatDateList(List<String> isoDates) {
  String? previousYear;
  return isoDates.map(formatShortDate).nonNulls.map((date) {
    final year = date.split('.').first;
    final label = year == previousYear ? date.substring(year.length + 1) : date;
    previousYear = year;
    return label;
  }).join(' · ');
}
