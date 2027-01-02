import 'package:feple/model/festival_preview.dart';

class FestivalPreviewPage {
  final List<FestivalPreview> items;
  final bool hasMore;

  /// 서버에서 받지 못해 기기에 저장된 목록으로 대신했는지.
  final bool isStaleFallback;

  const FestivalPreviewPage({
    required this.items,
    required this.hasMore,
    this.isStaleFallback = false,
  });
}
