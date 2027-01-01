/// 서명 주소(presigned URL)에서 사진마다 고정인 부분만 남긴 이미지 캐시 키.
///
/// 서버는 응답할 때마다 같은 사진의 주소를 새로 서명한다. 주소 전체를 키로 쓰면 목록을
/// 새로고침할 때마다 사진이 사라졌다가 다시 내려받아진다. 서명 주소가 아니면 null을
/// 돌려주고, 이때는 주소 전체가 키로 쓰인다.
String? signedImageCacheKey(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.queryParameters.containsKey('X-Amz-Signature')) {
    return null;
  }
  return '${uri.origin}${uri.path}';
}
