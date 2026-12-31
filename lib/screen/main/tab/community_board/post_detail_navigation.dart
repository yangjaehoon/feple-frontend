import 'package:feple/common/util/app_route.dart';
import 'package:feple/model/post_model.dart';
import 'package:feple/screen/main/tab/community_board/w_post_detail_card.dart';
import 'package:flutter/widgets.dart';

/// 게시글 상세 화면을 하단 탭 위에 연다. 화면이 닫히면 완료된다.
Future<void> openPostDetail(
  BuildContext context, {
  required String boardName,
  required Post post,
}) => Navigator.of(context, rootNavigator: true).push<void>(
  SlideRoute(builder: (_) => PostDetailCard(boardName: boardName, post: post)),
);
