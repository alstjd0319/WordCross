import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../core/supabase_errors.dart';
import '../wrong_notes/wrong_word.dart';
import 'attempt.dart';
import 'attempt_repository.dart';

/// `client.rpc` 모양의 함수. 테스트에서는 가짜 응답을 넣는다.
typedef RpcCall = Future<Object?> Function(String function, Map<String, dynamic> params);

/// 내 `attempts` 행 읽기. 테스트에서는 가짜 행을 넣는다.
typedef AttemptRowsQuery = Future<List<Map<String, dynamic>>> Function();

/// 내 `wrong_words` 행 하나 지우기 (`delete().eq('word_id', id)`).
typedef WrongWordDelete = Future<void> Function(int wordId);

/// start_attempt · check_word · finish_attempt RPC (`supabase/README.md`).
class SupabaseAttemptRepository implements AttemptRepository {
  SupabaseAttemptRepository(this._rpc, {this.timeout = const Duration(seconds: 15), this.rows, this.deleteWrong});

  final RpcCall _rpc;

  /// 내 풀이 기록 행 읽기. 없으면 퍼즐 목록에 상태를 보여 주지 않는다.
  final AttemptRowsQuery? rows;

  /// 오답 노트 단어 지우기. 없으면 지울 수 없다고 알린다.
  final WrongWordDelete? deleteWrong;

  /// 이 시간 안에 응답이 없으면 연결 실패로 본다. 요청 번호가 있어 다시 보내도 안전하다.
  final Duration timeout;

  @override
  Future<AttemptStart> start(String puzzleId) =>
      _call('start_attempt', {'p_puzzle_id': puzzleId}, AttemptStart.fromJson);

  @override
  Future<CheckResult> check({
    required int attemptId,
    required int clueId,
    required String guess,
    required String requestId,
  }) =>
      _call(
        'check_word',
        {'p_attempt_id': attemptId, 'p_clue_id': clueId, 'p_guess': guess, 'p_request_id': requestId},
        CheckResult.fromJson,
      );

  @override
  Future<LetterHint> revealLetter({required int attemptId, required int clueId, required String requestId, int? index}) =>
      _call(
        'reveal_letter',
        {'p_attempt_id': attemptId, 'p_clue_id': clueId, 'p_request_id': requestId, 'p_index': ?index},
        LetterHint.fromJson,
      );

  @override
  Future<String> revealWord({required int attemptId, required int clueId, required String requestId}) => _call(
        'reveal_word',
        {'p_attempt_id': attemptId, 'p_clue_id': clueId, 'p_request_id': requestId},
        (j) => j['answer'] as String,
      );

  /// get_wrong_words(): 단어 철자·뜻·예문은 `words` 표를 앱이 직접 못 읽어서 RPC로 받는다.
  @override
  Future<List<WrongWord>> wrongWords() async {
    final Object? res;
    try {
      res = await _rpc('get_wrong_words', const {}).timeout(timeout);
    } on PostgrestException catch (e) {
      throw AttemptFailure(_errorOf(e));
    } catch (_) {
      throw AttemptFailure(AttemptError.network);
    }
    try {
      return [for (final r in (res as List).cast<Map>()) WrongWord.fromJson(r.cast<String, dynamic>())];
    } catch (_) {
      throw AttemptFailure(AttemptError.unknown);
    }
  }

  @override
  Future<AttemptResult> finish(int attemptId) =>
      _call('finish_attempt', {'p_attempt_id': attemptId}, AttemptResult.fromJson);

  @override
  Future<void> deleteWrongWord(int wordId) async {
    final delete = deleteWrong;
    if (delete == null) throw AttemptFailure(AttemptError.notReady);
    try {
      await delete(wordId).timeout(timeout);
    } on PostgrestException catch (e) {
      throw AttemptFailure(_errorOf(e));
    } catch (_) {
      throw AttemptFailure(AttemptError.network);
    }
  }

  @override
  Future<TodayPuzzle> todayPuzzle() => _call('get_today_puzzle', const {}, TodayPuzzle.fromJson);

  @override
  Future<MyRecords> myRecords() => _call('get_my_records', const {}, MyRecords.fromJson);

  /// `attempts` 표는 본인 행만 읽을 수 있다 (RLS).
  @override
  Future<List<AttemptRecord>> myAttempts() async {
    final query = rows;
    if (query == null) return const [];
    final List<Map<String, dynamic>> found;
    try {
      found = await query().timeout(timeout);
    } on PostgrestException catch (e) {
      throw AttemptFailure(_errorOf(e));
    } catch (_) {
      throw AttemptFailure(AttemptError.network);
    }
    return [for (final r in found) if (r['puzzle_id'] != null) AttemptRecord.fromRow(r)];
  }

  Future<T> _call<T>(String function, Map<String, dynamic> params, T Function(Map<String, dynamic>) parse) async {
    final Object? res;
    try {
      res = await _rpc(function, params).timeout(timeout);
    } on PostgrestException catch (e) {
      throw AttemptFailure(_errorOf(e));
    } catch (_) {
      throw AttemptFailure(AttemptError.network);
    }
    try {
      return parse((res as Map).cast<String, dynamic>());
    } catch (_) {
      throw AttemptFailure(AttemptError.unknown);
    }
  }

  static AttemptError _errorOf(PostgrestException e) {
    if (isLoginExpired(e)) return AttemptError.notAuthenticated;
    // PostgREST: 그런 함수가 없음
    if (e.code == 'PGRST202') return AttemptError.notReady;
    return switch (e.message) {
      'puzzle_not_found' => AttemptError.puzzleNotFound,
      'attempt_not_found' || 'attempt_closed' => AttemptError.attemptEnded,
      'invalid_guess' => AttemptError.invalidGuess,
      'no_tries_left' => AttemptError.noTriesLeft,
      // 글자 힌트 (reveal_letter, supabase/README.md). 서버 이름은 hint_limit·no_hidden_letters·word_done.
      'hint_limit' || 'no_hints_left' => AttemptError.noHintsLeft,
      'no_hidden_letters' || 'word_done' || 'letter_known' || 'nothing_to_reveal' => AttemptError.nothingToReveal,
      _ => AttemptError.unknown,
    };
  }
}
