import 'package:feple/common/util/nickname_initial.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('nicknameInitial', () {
    test('첫 글자를 대문자로 돌려준다', () {
      expect(nicknameInitial('admin3'), 'A');
      expect(nicknameInitial('락덕후'), '락');
      expect(nicknameInitial('3번째'), '3');
    });

    test('탈퇴한 계정은 괄호를 건너뛴다', () {
      expect(nicknameInitial('(탈퇴한 사용자)'), '탈');
    });

    test('글자나 숫자가 없으면 물음표를 돌려준다', () {
      expect(nicknameInitial('🌰'), '?');
      expect(nicknameInitial(''), '?');
    });
  });
}
