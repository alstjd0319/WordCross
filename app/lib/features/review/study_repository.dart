import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../core/supabase_errors.dart';
import '../play/attempt_repository.dart';
import '../play/supabase_attempt_repository.dart' show RpcCall;
import 'study.dart';

/// 5주차 학습 기능: 복습 카드, 통계, 복습 알림 설정. 모든 함수는 실패하면 [AttemptFailure]를 던진다.
abstract interface class StudyRepository {
  /// 오늘 복습할 카드 (`get_review_cards`).
  Future<ReviewDeck> reviewCards({int limit = 20});

  /// 복습 카드 알았음/몰랐음 → Leitner 상자 이동 (`review_word`). [requestId]가 같으면 서버가 한 번만 처리한다.
  Future<ReviewOutcome> reviewWord({required int wordId, required bool known, required String requestId});

  /// 마이페이지 통계 (`get_my_stats`).
  Future<MyStats> myStats();

  /// 복습 알림 설정 (`profiles` 본인 행).
  Future<NotifySettings> notifySettings();
  Future<void> saveNotifySettings(NotifySettings settings);
}

/// `profiles` 본인 행 읽기·고치기. 테스트에서는 가짜를 넣는다.
typedef ProfileRead = Future<Map<String, dynamic>?> Function();
typedef ProfileUpdate = Future<void> Function(Map<String, dynamic> values);

/// 실제 서버용 (`supabase/README.md`).
class SupabaseStudyRepository implements StudyRepository {
  SupabaseStudyRepository(this._rpc, {this.readProfile, this.updateProfile, this.timeout = const Duration(seconds: 15)});

  final RpcCall _rpc;
  final ProfileRead? readProfile;
  final ProfileUpdate? updateProfile;
  final Duration timeout;

  @override
  Future<ReviewDeck> reviewCards({int limit = 20}) => _call('get_review_cards', {'p_limit': limit}, ReviewDeck.fromJson);

  @override
  Future<ReviewOutcome> reviewWord({required int wordId, required bool known, required String requestId}) => _call(
        'review_word',
        {'p_word_id': wordId, 'p_known': known, 'p_request_id': requestId},
        ReviewOutcome.fromJson,
      );

  @override
  Future<MyStats> myStats() => _call('get_my_stats', const {}, MyStats.fromJson);

  @override
  Future<NotifySettings> notifySettings() async {
    final read = readProfile;
    if (read == null) return const NotifySettings();
    final row = await _guard(() => read());
    return row == null ? const NotifySettings() : NotifySettings.fromRow(row);
  }

  @override
  Future<void> saveNotifySettings(NotifySettings settings) async {
    final update = updateProfile;
    if (update == null) throw AttemptFailure(AttemptError.notReady);
    await _guard(() => update({'notify_enabled': settings.enabled, 'notify_time': settings.timeValue}));
  }

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run().timeout(timeout);
    } on PostgrestException catch (e) {
      throw AttemptFailure(_errorOf(e));
    } on AttemptFailure {
      rethrow;
    } catch (_) {
      throw AttemptFailure(AttemptError.network);
    }
  }

  Future<T> _call<T>(String function, Map<String, dynamic> params, T Function(Map<String, dynamic>) parse) async {
    final res = await _guard(() => _rpc(function, params));
    try {
      return parse((res as Map).cast<String, dynamic>());
    } catch (_) {
      throw AttemptFailure(AttemptError.unknown);
    }
  }

  static AttemptError _errorOf(PostgrestException e) {
    if (isLoginExpired(e)) return AttemptError.notAuthenticated;
    if (e.code == 'PGRST202') return AttemptError.notReady;
    return switch (e.message) {
      // 오답 노트에서 뺐거나(다른 기기) 이미 숙달한 단어: 그 카드는 넘긴다.
      'not_in_wrong_notes' || 'already_mastered' => AttemptError.cardGone,
      _ => AttemptError.unknown,
    };
  }
}
