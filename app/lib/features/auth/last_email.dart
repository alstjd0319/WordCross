import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 마지막으로 로그인한 이메일을 기기에 기억해 두었다가, 로그아웃 뒤 로그인 화면에 미리 채운다
/// (교수님 6주차 피드백). 비밀번호는 저장하지 않는다. 계정을 삭제하면 지운다.
abstract interface class LastEmailStore {
  Future<String?> read();
  Future<void> save(String email);
  Future<void> clear();
}

/// 기기 저장소([SharedPreferences]) 구현. 저장소를 못 써도(테스트 등) 로그인은 그대로 되게 오류는 삼킨다.
class PrefsLastEmailStore implements LastEmailStore {
  static const _key = 'last_login_email';

  @override
  Future<String?> read() async {
    try {
      return (await SharedPreferences.getInstance()).getString(_key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(String email) async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, email.trim());
    } catch (_) {}
  }

  @override
  Future<void> clear() async {
    try {
      await (await SharedPreferences.getInstance()).remove(_key);
    } catch (_) {}
  }
}

final lastEmailStoreProvider = Provider<LastEmailStore>((ref) => PrefsLastEmailStore());
