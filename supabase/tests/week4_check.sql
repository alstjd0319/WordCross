-- 4주차 검사: 글자 힌트·정답 공개, 제출 때 오답 노트 자동 기록, 오늘의 퍼즐, 내 기록.
-- run_rls_check.sh 가 score_check.sql 다음에 실행한다. 하나라도 틀리면 ERROR 로 멈춘다.
\set ON_ERROR_STOP 1
\set QUIET 1

create or replace function public.t_ok(p_cond boolean, p_label text) returns void language plpgsql as $$
begin
  if p_cond is distinct from true then raise exception 'FAIL: %', p_label; end if;
  raise notice 'ok  %', p_label;
end; $$;
create or replace function public.t_raises(p_sql text, p_msg text, p_label text) returns void language plpgsql as $$
declare v_ok boolean := false;
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm like p_msg || '%' then v_ok := true;
    else raise exception 'FAIL: % — expected "%", got "%"', p_label, p_msg, sqlerrm; end if;
  end;
  if not v_ok then raise exception 'FAIL: % — expected "%", but it succeeded', p_label, p_msg; end if;
  raise notice 'ok  %', p_label;
end; $$;
grant execute on function public.t_ok(boolean, text), public.t_raises(text, text, text) to authenticated, anon;

-- 데이터: 오늘의 퍼즐 검사를 위해 이 파일의 퍼즐만 공개한다.
--   w-001 (초급):  1가로 BRANCH (0,0)   1세로 BAGGAGE (0,0)   3가로 GYM (2,0)   5가로 CHIEF   7가로 TAKE
--                  BRANCH·BAGGAGE 는 (0,0) B, BAGGAGE·GYM 은 (2,0) G 에서 만난다.
--   w-002 (중급), w-003 (고급): 오늘의 퍼즐 후보 확인용
update public.puzzles set published = false;
insert into auth.users (id) values ('cccccccc-0000-0000-0000-000000000003'), ('dddddddd-0000-0000-0000-000000000004');
insert into public.words (word, type, level, meaning_ko, definition_en, example, example_blank, source) values
  ('BRANCH', 'learn', 'beginner', '지점', 'a local office', 'Our branch opens at nine.', 'Our _____ opens at nine.', 'TSL'),
  ('BAGGAGE', 'learn', 'beginner', '수하물', 'bags for a trip', null, null, 'TSL'),
  ('GYM', 'fill', 'beginner', '체육관', null, null, null, 'NGSL'),
  ('CHIEF', 'learn', 'beginner', '최고의', null, null, null, 'TSL'),
  ('TAKE', 'fill', 'beginner', '가져가다', null, null, null, 'NGSL'),
  ('MALL', 'fill', 'beginner', '쇼핑몰', null, null, null, 'NGSL'),
  ('ART', 'fill', 'beginner', '미술', null, null, null, 'NGSL');
insert into public.puzzles (id, level, rows, cols, template, word_count, published) values
  ('w-001', 'beginner', 9, 9, 'uk-9-01', 5, true), ('w-002', 'intermediate', 13, 13, 'uk-13-01', 1, true),
  ('w-003', 'advanced', 15, 15, 'uk-15-01', 1, true);
insert into public.puzzle_words (puzzle_id, no, dir, row, col, length, word_id)
select v.p, v.no, v.dir::public.direction, v.r, v.c, length(v.w), (select id from public.words where word = v.w)
  from (values ('w-001', 1, 'across', 0, 0, 'BRANCH'), ('w-001', 1, 'down', 0, 0, 'BAGGAGE'),
               ('w-001', 3, 'across', 2, 0, 'GYM'), ('w-001', 5, 'across', 4, 2, 'CHIEF'),
               ('w-001', 7, 'across', 6, 2, 'TAKE'),
               ('w-002', 1, 'across', 0, 0, 'MALL'), ('w-003', 1, 'across', 0, 0, 'ART')) as v(p, no, dir, r, c, w);
select (select id from public.puzzle_words where puzzle_id = 'w-001' and no = 1 and dir = 'across') as branch,
       (select id from public.puzzle_words where puzzle_id = 'w-001' and no = 1 and dir = 'down') as baggage,
       (select id from public.puzzle_words where puzzle_id = 'w-001' and no = 3) as gym,
       (select id from public.puzzle_words where puzzle_id = 'w-001' and no = 5) as chief,
       (select id from public.puzzle_words where puzzle_id = 'w-001' and no = 7) as take,
       (select id from public.words where word = 'CHIEF') as chief_word \gset
-- CHIEF 는 예전에 틀려서 숙달까지 한 단어로 둔다 (다시 틀리면 1번 상자로 돌아가는지 본다).
insert into public.wrong_words (user_id, word_id, wrong_count, box, mastered, next_review_at)
values ('cccccccc-0000-0000-0000-000000000003', :chief_word, 2, 2, true, now() + interval '30 days');

-- ---------------------------------------------------------------- 사용자 C: 글자 힌트
set role authenticated;
select set_config('request.jwt.claim.sub', 'cccccccc-0000-0000-0000-000000000003', false) \gset x_
select (public.start_attempt('w-001') ->> 'attempt_id')::bigint as aid \gset

select public.reveal_letter(:aid, :branch) as r \gset
select public.t_ok((:'r'::jsonb ->> 'index')::int = 0 and :'r'::jsonb ->> 'letter' = 'B'
                   and (:'r'::jsonb ->> 'row')::int = 0 and (:'r'::jsonb ->> 'col')::int = 0
                   and (:'r'::jsonb ->> 'hints_left')::int = 1, '글자 힌트: 모르는 첫 칸 B, 남은 힌트 1');
select public.reveal_letter(:aid, :baggage) as r \gset
select public.t_ok((:'r'::jsonb ->> 'index')::int = 1 and :'r'::jsonb ->> 'letter' = 'A'
                   and (:'r'::jsonb ->> 'row')::int = 1 and (:'r'::jsonb ->> 'col')::int = 0,
                   '교차 단어의 글자 힌트로 본 칸(B)은 건너뛰고 다음 칸 A');
select public.t_raises($q$select public.reveal_letter($q$ || :aid || ', ' || :baggage || $q$, 0)$q$,
                       'letter_known', '이미 아는 칸을 고르면 거부 (힌트 안 씀)');
select public.t_raises($q$select public.reveal_letter($q$ || :aid || ', ' || :branch || $q$, 6)$q$,
                       'invalid_index', '단어 밖 칸은 거부');
select public.reveal_letter(:aid, :branch, 4) as r \gset
select public.t_ok(:'r'::jsonb ->> 'letter' = 'C' and (:'r'::jsonb ->> 'col')::int = 4
                   and (:'r'::jsonb ->> 'hints_left')::int = 0, '칸을 골라 받기: 5번째 칸 C');
select public.t_raises($q$select public.reveal_letter($q$ || :aid || ', ' || :branch || $q$)$q$,
                       'hint_limit', '글자 힌트는 단어당 2회');

select public.reveal_letter(:aid, :gym, null, 'aaaaaaaa-1111-2222-3333-444444444444') as r \gset
select public.reveal_letter(:aid, :gym, null, 'aaaaaaaa-1111-2222-3333-444444444444') as r2 \gset
select public.t_ok((:'r'::jsonb - 'server_now' - 'elapsed_sec') = (:'r2'::jsonb - 'server_now' - 'elapsed_sec') and (:'r2'::jsonb ->> 'letter_hints')::int = 1,
                   '같은 요청을 다시 보내면 한 번만 씀');
select public.t_ok((:'r'::jsonb ->> 'index')::int = 0 and :'r'::jsonb ->> 'letter' = 'G',
                   'GYM 첫 칸 G: 교차하는 BAGGAGE 에서 그 칸(G)은 아직 모르는 칸');

-- 맞히면 글자 힌트만큼 깎인다: BRANCH 한 번에 맞힘, 힌트 2회 → 100 - 40 = 60
select public.check_word(:aid, :branch, 'BRANCH') as r \gset
select public.t_ok((:'r'::jsonb ->> 'score')::int = 60, '힌트 2회 쓰고 맞히면 60점');
select public.t_raises($q$select public.reveal_letter($q$ || :aid || ', ' || :branch || $q$)$q$,
                       'word_done', '맞힌 단어에는 글자 힌트 불가');

-- 이어 풀기: 받은 글자 힌트가 다시 온다
select public.start_attempt('w-001') as s \gset
select public.t_ok((select w -> 'hint_letters' from jsonb_array_elements(:'s'::jsonb -> 'words') w
                     where (w ->> 'clue_id')::bigint = :baggage) = '[{"index": 1, "letter": "A"}]'::jsonb,
                   '이어 풀기: BAGGAGE 의 글자 힌트 A(1번 칸)를 다시 받음');
select public.t_ok(not (:'s'::jsonb::text ~ 'BAGGAGE'), '이어 풀기: 안 푼 단어 철자는 여전히 없음');

-- ---------------------------------------------------------------- 정답 공개
select public.check_word(:aid, :baggage, 'BAGGAGX') \g /dev/null
select public.reveal_word(:aid, :baggage) as r \gset
select public.t_ok((:'r'::jsonb ->> 'revealed')::boolean and :'r'::jsonb ->> 'answer' = 'BAGGAGE'
                   and (:'r'::jsonb ->> 'score')::int = 0 and (:'r'::jsonb ->> 'counted')::boolean, '정답 공개: 철자, 0점');
select public.t_ok(not (public.reveal_word(:aid, :baggage) ->> 'counted')::boolean, '다시 공개해도 세지 않음');
select public.t_ok((public.check_word(:aid, :baggage, 'BAGGAGE') ->> 'solved')::boolean = false, '공개한 단어는 확인해도 맞힘이 되지 않음');

-- GYM: 5번 다 틀리면 글자 힌트는 안 되고 정답 공개만
select public.check_word(:aid, :gym, w) from unnest(array['AAA','BBB','CCC','DDD','EEE']) w \g /dev/null
select public.t_raises($q$select public.reveal_letter($q$ || :aid || ', ' || :gym || $q$)$q$,
                       'no_tries_left', '5번 다 틀리면 글자 힌트 불가');
select public.t_ok((public.reveal_word(:aid, :gym) ->> 'answer') = 'GYM', '5번 다 틀려도 정답 공개는 됨');

-- TAKE: 한 번 틀리고 맞힘 (90점, 오답 노트 대상). CHIEF: 손대지 않음 (오답 노트 대상)
select public.check_word(:aid, :take, 'TAKX') \g /dev/null
select public.check_word(:aid, :take, 'TAKE') \g /dev/null

select public.t_raises($q$insert into public.wrong_words (word_id) values (1)$q$, 'new row violates', '앱이 오답 노트에 직접 넣을 수 없음');
reset role;
select public.t_ok((select count(*) from public.wrong_words where user_id = 'cccccccc-0000-0000-0000-000000000003') = 1,
                   '제출 전에는 오답 노트에 새로 안 들어감 (예전 CHIEF 하나)');
set role authenticated;
select set_config('request.jwt.claim.sub', 'cccccccc-0000-0000-0000-000000000003', false) \gset x_

-- ---------------------------------------------------------------- 제출 → 오답 노트
select public.finish_attempt(:aid) as f \gset
select public.t_ok((:'f'::jsonb ->> 'score')::int = 150 and (:'f'::jsonb ->> 'correct')::int = 2,
                   '제출: 60 + 90 = 150점, 맞힘 2 (공개는 맞힘 아님)');
select public.t_ok((:'f'::jsonb ->> 'wrong_added')::int = 4, '오답 노트에 4단어 (틀림·공개·못 푼 단어)');
select public.t_ok((select bool_and((w ->> 'to_wrong_note')::boolean = (w ->> 'word' <> 'BRANCH'))
                      from jsonb_array_elements(:'f'::jsonb -> 'words') w),
                   '한 번에 맞힌 BRANCH 만 오답 노트에서 빠짐 (힌트를 썼어도)');
select public.get_wrong_words() as g \gset
select public.t_ok(jsonb_array_length(:'g'::jsonb) = 4, '오답 노트 목록 4개');
select public.t_ok((select bool_and((w ->> 'box')::int = 1 and not (w ->> 'mastered')::boolean
                                    and not (w ->> 'due')::boolean)
                      from jsonb_array_elements(:'g'::jsonb) w), '모두 1번 상자, 숙달 아님, 내일 복습');
select public.t_ok((select (w ->> 'wrong_count')::int from jsonb_array_elements(:'g'::jsonb) w
                     where w ->> 'word' = 'CHIEF') = 3, '숙달했던 CHIEF: 오답 횟수 2→3, 숙달 해제');
select public.t_ok((select w ->> 'meaning_ko' from jsonb_array_elements(:'g'::jsonb) w
                     where w ->> 'word' = 'BAGGAGE') = '수하물', '오답 노트에 철자·뜻이 들어 있음');
select public.finish_attempt(:aid) \g /dev/null
select public.t_ok((select (w ->> 'wrong_count')::int from jsonb_array_elements(public.get_wrong_words()) w
                     where w ->> 'word' = 'CHIEF') = 3, '다시 제출해도 두 번 세지 않음');
select public.t_raises($q$select public.reveal_word($q$ || :aid || ', ' || :chief || $q$)$q$,
                       'attempt_closed', '제출 뒤에는 정답 공개 불가');

-- 복습할 날이 된 단어는 due 이고 맨 앞에 온다
reset role;
update public.wrong_words set next_review_at = now() - interval '1 hour'
 where user_id = 'cccccccc-0000-0000-0000-000000000003'
   and word_id = (select id from public.words where word = 'TAKE');
set role authenticated;
select set_config('request.jwt.claim.sub', 'cccccccc-0000-0000-0000-000000000003', false) \gset x_
select public.t_ok((public.get_wrong_words() -> 0 ->> 'word') = 'TAKE'
                   and (public.get_wrong_words() -> 0 ->> 'due')::boolean, '복습할 날이 된 단어가 맨 앞 (due)');
select public.t_ok((select count(*) from public.wrong_words) = 4, '본인 오답 노트는 직접 읽을 수 있음');

-- ---------------------------------------------------------------- 오늘의 퍼즐·내 기록
select public.get_today_puzzle() as t \gset
select (((now() at time zone 'Asia/Seoul')::date - date '2026-01-01') % 2) as k \gset
select public.t_ok((:'t'::jsonb -> 'puzzle' ->> 'id') = (array['w-001', 'w-002'])[:k + 1],
                   '오늘의 퍼즐: 공개된 초급·중급을 번갈아, 날짜로 고름 (고급 제외)');
select public.t_ok((:'t'::jsonb ->> 'status') = case when :k = 0 then 'finished' else 'new' end
                   and ((:'t'::jsonb ->> 'best_score') is null) = (:k = 1), '오늘의 퍼즐: 내 상태·최고 점수');

select public.get_my_records() as m \gset
select public.t_ok((:'m'::jsonb ->> 'streak_days')::int = 1 and (:'m'::jsonb ->> 'played_today')::boolean,
                   '연속 학습 1일, 오늘 풂');
select public.t_ok((:'m'::jsonb -> 'puzzles' -> 0 ->> 'best_score')::int = 150
                   and (:'m'::jsonb -> 'puzzles' -> 0 ->> 'plays')::int = 1
                   and not (:'m'::jsonb -> 'puzzles' -> 0 ->> 'in_progress')::boolean, '퍼즐별 최고 점수 150, 1번 풂');
select public.t_ok(jsonb_array_length(:'m'::jsonb -> 'recent') = 1
                   and (:'m'::jsonb -> 'recent' -> 0 ->> 'level') = 'beginner', '최근 기록 1개');

reset role;
insert into public.attempts (user_id, puzzle_id, status, started_at, finished_at, score, total_count) values
  ('cccccccc-0000-0000-0000-000000000003', 'w-002', 'finished', now() - interval '1 day', now() - interval '1 day', 100, 1),
  ('cccccccc-0000-0000-0000-000000000003', 'w-002', 'finished', now() - interval '3 days', now() - interval '3 days', 70, 1);
set role authenticated;
select set_config('request.jwt.claim.sub', 'cccccccc-0000-0000-0000-000000000003', false) \gset x_
select public.get_my_records() as m \gset
select public.t_ok((:'m'::jsonb ->> 'streak_days')::int = 2, '어제도 풀었으면 2일 (사흘 전은 끊김)');
select public.t_ok((select (p ->> 'best_score')::int = 100 and (p ->> 'plays')::int = 2
                      from jsonb_array_elements(:'m'::jsonb -> 'puzzles') p where p ->> 'puzzle_id' = 'w-002'),
                   '같은 퍼즐 두 번: 최고 점수 100, 2번');

-- ---------------------------------------------------------------- 사용자 D
select set_config('request.jwt.claim.sub', 'dddddddd-0000-0000-0000-000000000004', false) \gset x_
select public.t_raises($q$select public.reveal_letter($q$ || :aid || ', ' || :chief || $q$)$q$,
                       'attempt_not_found', '남의 기록에 글자 힌트 불가');
select public.t_ok(public.get_wrong_words() = '[]'::jsonb, '남의 오답 노트는 안 보임');
select public.t_ok((public.get_my_records() ->> 'streak_days')::int = 0
                   and public.get_my_records() -> 'recent' = '[]'::jsonb, '기록 없음: 연속 0일');

-- 24시간 방치해 포기된 기록은 오답 노트에 넣지 않는다
select (public.start_attempt('w-001') ->> 'attempt_id')::bigint as aid_d \gset
select public.check_word(:aid_d, :branch, 'BRANCX') \g /dev/null
reset role;
update public.attempts set started_at = now() - interval '25 hours' where id = :aid_d;
set role authenticated;
select set_config('request.jwt.claim.sub', 'dddddddd-0000-0000-0000-000000000004', false) \gset x_
select public.t_ok((public.get_my_records() -> 'puzzles' -> 0 ->> 'in_progress')::boolean = false,
                   '24시간 지난 기록은 진행 중으로 안 보임');
select public.t_raises($q$select public.reveal_word($q$ || :aid_d || ', ' || :branch || $q$)$q$,
                       'attempt_closed', '24시간 지나면 정답 공개 불가');
select public.t_raises($q$select public.finish_attempt($q$ || :aid_d || $q$)$q$, 'attempt_closed', '포기된 기록은 제출 불가');
select public.t_ok(public.get_wrong_words() = '[]'::jsonb, '포기된 기록의 틀린 단어는 오답 노트에 안 들어감');

-- ---------------------------------------------------------------- 비로그인
set role anon;
select set_config('request.jwt.claim.sub', '', false) \gset x_
select public.t_raises($q$select public.reveal_letter(1, 1)$q$, 'permission denied', '비로그인: 글자 힌트 불가');
select public.t_raises($q$select public.get_wrong_words()$q$, 'permission denied', '비로그인: 오답 노트 불가');
select public.t_raises($q$select public.get_today_puzzle()$q$, 'permission denied', '비로그인: 오늘의 퍼즐 불가');
reset role;
select public.t_ok(not has_function_privilege('authenticated', 'public.letter_known(bigint, bigint, integer)', 'execute'),
                   '내부 도우미는 앱에서 못 부름');

\echo 'week4_check: 모두 통과'
