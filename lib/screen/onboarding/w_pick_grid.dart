import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:flutter/material.dart';

const _gridPadding = EdgeInsets.fromLTRB(20, 4, 20, 12);

/// 선택 화면의 칸 배치. 목록과 로딩 중 뼈대가 같은 값을 써야 로딩이 끝날 때 화면이
/// 흔들리지 않는다.
class PickGridLayout {
  final int columns;

  /// 카드 전체(사진 + 이름)의 가로÷세로 비율.
  final double cardAspectRatio;

  /// 카드 사진의 가로÷세로 비율.
  final double imageAspectRatio;

  const PickGridLayout({
    required this.columns,
    required this.cardAspectRatio,
    required this.imageAspectRatio,
  });

  SliverGridDelegate get _delegate => SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: 16,
        crossAxisSpacing: 12,
        childAspectRatio: cardAspectRatio,
      );
}

class PickGrid extends StatelessWidget {
  final PickGridLayout layout;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  const PickGrid({
    super.key,
    required this.layout,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: _gridPadding,
      gridDelegate: layout._delegate,
      itemCount: itemCount,
      itemBuilder: itemBuilder,
    );
  }
}

class PickGridSkeleton extends StatelessWidget {
  static const _rows = 3;

  final PickGridLayout layout;

  const PickGridSkeleton({super.key, required this.layout});

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: _gridPadding,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: layout._delegate,
      itemCount: layout.columns * _rows,
      itemBuilder: (_, _) => Column(
        children: [
          AspectRatio(
            aspectRatio: layout.imageAspectRatio,
            child: const SkeletonBox(
              height: double.infinity,
              borderRadius: BorderRadius.all(Radius.circular(12)),
            ),
          ),
          const SizedBox(height: AppDimens.space8),
          const SkeletonBox(width: 56, height: 13),
        ],
      ),
    );
  }
}
