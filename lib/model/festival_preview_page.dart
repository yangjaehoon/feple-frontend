import 'package:feple/model/festival_preview.dart';

class FestivalPreviewPage {
  final List<FestivalPreview> items;
  final bool hasMore;

  /// 서버에서 방금 받은 것이 아니라 기기에 저장돼 있던 목록인지.
  final bool isFromCache;

  const FestivalPreviewPage({
    required this.items,
    required this.hasMore,
    this.isFromCache = false,
  });
}
