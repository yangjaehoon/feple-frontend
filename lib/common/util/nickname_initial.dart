final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// 사진이 없는 프로필에 표시할 닉네임 머리글자. 기호와 이모지는 건너뛴다 —
/// 탈퇴한 계정의 닉네임 "(탈퇴한 사용자)"에서 "("가 나오지 않게 한다.
String nicknameInitial(String nickname) =>
    _letterOrDigit.firstMatch(nickname)?.group(0)?.toUpperCase() ?? '?';
