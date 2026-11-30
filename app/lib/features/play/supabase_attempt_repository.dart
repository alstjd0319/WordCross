import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../core/supabase_errors.dart';
import 'attempt.dart';
import 'attempt_repository.dart';

/// `client.rpc` 모양의 함수. 테스트에서는 가짜 응답을 넣는다.
typedef RpcCall = Future<Object?> Function(String function, Map<String, dynamic> params);

/// 내 `attempts` 행 읽기. 테스트에서는 가짜 행을 넣는다.
typedef AttemptRowsQuery = Future<List<Map<String, dynamic>>> Function();

/// start_attempt · check_word · finish_attempt RPC (`supabase/README.md`).
class SupabaseAttemptRepository implements AttemptRepository {
  SupabaseAttemptRepository(this._rpc, {this.timeout = const Duration(seconds: 15), this.rows});

  final RpcCall _rpc;

  /// 내 풀이 기록 행 읽기. 없으면 퍼즐 목록에 상태를 보여 주지 않는다.
  final AttemptRowsQuery? rows;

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
  Future<AttemptResult> finish(int attemptId) =>
      _call('finish_attempt', {'p_attempt_id': attemptId}, AttemptResult.fromJson);

  /// `attempts` 표는 본인 행만 읽을 수 있다 (RLS).
  @override
  Future<Map<String, PuzzleProgress>> myProgress() async {
    final query = rows;
    if (query == null) return const {};
    final List<Map<String, dynamic>> found;
    try {
      found = await query().timeout(timeout);
    } on PostgrestException catch (e) {
      throw AttemptFailure(_errorOf(e));
    } catch (_) {
      throw AttemptFailure(AttemptError.network);
    }
    return PuzzleProgress.fromRows(found);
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
    return switch (e.message) {
      'puzzle_not_found' => AttemptError.puzzleNotFound,
      'attempt_not_found' || 'attempt_closed' => AttemptError.attemptEnded,
      'invalid_guess' => AttemptError.invalidGuess,
      'no_tries_left' => AttemptError.noTriesLeft,
      _ => AttemptError.unknown,
    };
  }
}
