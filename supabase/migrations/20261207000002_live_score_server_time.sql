-- 풀이 중 실시간 점수와 서버 시각.
--   start_attempt · check_word · reveal_letter · reveal_word 응답에 아래 값을 덧붙인다 (기존 값은 그대로).
--     total_score  지금까지 점수 (맞힌 단어 점수 합. 공개·못 푼 단어 0)
--     max_score    만점 (단어 수 × 100)
--     solved_count 맞힌 단어 수 (공개는 아님)   word_count  전체 단어 수   → 진행 게이지용
--   이름은 원래 응답의 키(solved·score·total 등)와 겹치지 않게 지었다 (겹치면 덮어씀).
--     server_now   서버 지금 시각
--     elapsed_sec  풀이 시작 후 지난 초 (서버 기준)
--   기기 시계를 바꿔도 풀이 시계가 맞도록, 앱은 server_now·elapsed_sec 로 시계를 맞춘다.
--   (이어 풀기에서도 맞출 수 있다. 전에는 새로 시작할 때만 잴 수 있었다.)
-- 채점·힌트 규칙은 바꾸지 않는다: 원래 함수는 *_core 로 이름만 바꿔 두고, 같은 이름의 바깥 함수가 결과를 덧붙인다.
-- 같은 요청을 다시 보내 저장된 결과를 받을 때도 실시간 값은 그때 새로 계산한다.

alter function public.start_attempt(text) rename to start_attempt_core;
alter function public.check_word(bigint, bigint, text, uuid) rename to check_word_core;
alter function public.reveal_letter(bigint, bigint, integer, uuid) rename to reveal_letter_core;
alter function public.reveal_word(bigint, bigint, uuid) rename to reveal_word_core;

revoke execute on function public.start_attempt_core(text) from public, anon, authenticated;
revoke execute on function public.check_word_core(bigint, bigint, text, uuid) from public, anon, authenticated;
revoke execute on function public.reveal_letter_core(bigint, bigint, integer, uuid) from public, anon, authenticated;
revoke execute on function public.reveal_word_core(bigint, bigint, uuid) from public, anon, authenticated;

-- 풀이 하나의 실시간 값. 내부 도우미 (앱에서 못 부름). 본인 기록인지는 부르는 쪽에서 이미 확인했다.
create function public.attempt_live(p_attempt_id bigint)
returns jsonb
language sql
volatile  -- stable 이면 같은 호출 안에서 방금 채점한 점수를 못 본다
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'total_score', coalesce((select sum(score) from public.attempt_words where attempt_id = a.id), 0),
    'max_score', a.total_count * 100,
    'solved_count', (select count(*) from public.attempt_words where attempt_id = a.id and solved and not revealed),
    'word_count', a.total_count,
    'server_now', now(),
    'elapsed_sec', greatest(0, extract(epoch from now() - a.started_at))::integer)
  from public.attempts a
  where a.id = p_attempt_id;
$$;
revoke execute on function public.attempt_live(bigint) from public, anon, authenticated;

create function public.start_attempt(p_puzzle_id text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_result jsonb := public.start_attempt_core(p_puzzle_id);
begin
  return v_result || public.attempt_live((v_result ->> 'attempt_id')::bigint);
end;
$$;

create function public.check_word(p_attempt_id bigint, p_clue_id bigint, p_guess text,
                                  p_request_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  return public.check_word_core(p_attempt_id, p_clue_id, p_guess, p_request_id)
         || public.attempt_live(p_attempt_id);
end;
$$;

create function public.reveal_letter(p_attempt_id bigint, p_clue_id bigint,
                                     p_index integer default null, p_request_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  return public.reveal_letter_core(p_attempt_id, p_clue_id, p_index, p_request_id)
         || public.attempt_live(p_attempt_id);
end;
$$;

create function public.reveal_word(p_attempt_id bigint, p_clue_id bigint, p_request_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  return public.reveal_word_core(p_attempt_id, p_clue_id, p_request_id)
         || public.attempt_live(p_attempt_id);
end;
$$;

revoke execute on function public.start_attempt(text) from public, anon;
revoke execute on function public.check_word(bigint, bigint, text, uuid) from public, anon;
revoke execute on function public.reveal_letter(bigint, bigint, integer, uuid) from public, anon;
revoke execute on function public.reveal_word(bigint, bigint, uuid) from public, anon;
grant execute on function public.start_attempt(text) to authenticated;
grant execute on function public.check_word(bigint, bigint, text, uuid) to authenticated;
grant execute on function public.reveal_letter(bigint, bigint, integer, uuid) to authenticated;
grant execute on function public.reveal_word(bigint, bigint, uuid) to authenticated;
