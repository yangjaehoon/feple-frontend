import 'package:feple/common/constant/app_dimensions.dart';
import 'package:feple/common/widget/w_skeleton_box.dart';
import 'package:feple/screen/main/tab/search/w_artist_card.dart';
import 'package:flutter/material.dart';

/// 아티스트 탐색 목록을 기다리는 동안의 뼈대.
class ArtistDiscoverySkeleton extends StatelessWidget {
  const ArtistDiscoverySkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: SkeletonBox(width: 72, height: 20),
          ),
          const SizedBox(height: AppDimens.space10),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: List.generate(
                4,
                (_) => const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: SkeletonBox(
                    width: 60,
                    height: 36,
                    borderRadius: BorderRadius.all(Radius.circular(20)),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppDimens.space12),
          _buildSkeletonGrid(),
        ],
      ),
    );
  }

  Widget _buildSkeletonGrid() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final colWidth = gridColumnWidth(constraints.maxWidth);
          return Wrap(
            spacing: 12,
            runSpacing: 16,
            children: List.generate(
              6,
              (_) => SizedBox(
                width: colWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: const [
                    AspectRatio(
                      aspectRatio: 1.0,
                      child: SkeletonBox(
                        height: double.infinity,
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                    ),
                    SizedBox(height: AppDimens.space8),
                    SkeletonBox(width: 60, height: 13),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
