import 'package:flutter/material.dart';

/// 빈 상태/에러 상태에서도 [RefreshIndicator]의 pull-to-refresh 제스처가
/// 동작하도록 콘텐츠를 뷰포트 높이 이상으로 채우는 스크롤 가능한 래퍼.
class RefreshableCenter extends StatelessWidget {
  final Widget child;

  const RefreshableCenter({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        // 높이를 고정하면 ErrorState가 화면을 채우는 자리로 보고 자체 스크롤을 둔다.
        // 그러면 안쪽 스크롤이 제스처를 가져가 당겨서 새로고침이 되지 않는다
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(child: child),
        ),
      ),
    );
  }
}
