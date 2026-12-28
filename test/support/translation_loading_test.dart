import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';

// flutter_test_config.dart가 번역을 전역에 미리 넣는지 지키는 가드 —
// 깨지면 모든 위젯 테스트가 다시 키 문자열로 렌더되면서도 조용히 통과하게 된다.
void main() {
  test('테스트에서도 .tr()이 키가 아니라 ko 번역 문구를 돌려준다', () {
    expect('tab_concert'.tr(), '페스티벌');
    expect('attending_count_short'.tr(args: ['3']), '3명');
  });
}
