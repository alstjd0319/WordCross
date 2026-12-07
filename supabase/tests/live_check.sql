-- 실시간 점수·서버 시각 검사: start_attempt·check_word·reveal_letter·reveal_word 응답의 total_score, max_score,
-- solved, total, server_now, elapsed_sec. run_rls_check.sh 가 week4_check.sql 다음에 실행한다 (t_ok·t_raises 는 week4 것).
\set ON_ERROR_STOP 1
\set QUIET 1

insert into auth.users (id) values ('99999999-0000-0000-0000-000000000009');
insert into public.words (word, type, level, meaning_ko, source) values
  ('INVOICE', 'learn', 'beginner', '송장', 'TSL'), ('MERGER', 'learn', 'beginner', '합병', 'TSL');
insert into public.puzzles (id, level, rows, cols, template, word_count, published) values
  ('lv-001', 'beginner', 9, 9, 'uk-9-01', 2, true);
insert into public.puzzle_words (puzzle_id, no, dir, row, col, length, word_id)
select 'lv-001', v.no, 'across', v.r, 0, length(v.w), (select id from public.words where word = v.w)
  from (values (1, 0, 'INVOICE'), (3, 2, 'MERGER')) as v(no, r, w);
select (select id from public.puzzle_words where puzzle_id = 'lv-001' and no = 1) as invoice,
       (select id from public.puzzle_words where puzzle_id = 'lv-001' and no = 3) as merger \gset

set role authenticated;
select set_config('request.jwt.claim.sub', '99999999-0000-0000-0000-000000000009', false) \gset x_
select public.start_attempt('lv-001') as r \gset
select (:'r'::jsonb ->> 'attempt_id')::bigint as aid \gset
select public.t_ok((:'r'::jsonb ->> 'total_score')::int = 0 and (:'r'::jsonb ->> 'max_score')::int = 200
                   and (:'r'::jsonb ->> 'solved_count')::int = 0 and (:'r'::jsonb ->> 'word_count')::int = 2
                   and (:'r'::jsonb ->> 'elapsed_sec')::int between 0 and 5
                   and abs(extract(epoch from (:'r'::jsonb ->> 'server_now')::timestamptz - now())) < 5
                   and jsonb_array_length(:'r'::jsonb -> 'words') = 2 and :'r'::jsonb ? 'started_at',
                   '시작: 점수 0/200, 0/2단어, 서버 시각·경과 시간 (기존 값도 그대로)');

select public.check_word(:aid, :invoice, 'INVOICX') as r \gset
select public.t_ok((:'r'::jsonb ->> 'correct')::boolean = false and (:'r'::jsonb ->> 'tries')::int = 1
                   and (:'r'::jsonb ->> 'total_score')::int = 0 and (:'r'::jsonb ->> 'solved_count')::int = 0,
                   '틀린 확인: 점수 그대로 0');
select public.reveal_letter(:aid, :merger) as r \gset
select public.t_ok(:'r'::jsonb ->> 'letter' = 'M' and (:'r'::jsonb ->> 'total_score')::int = 0
                   and :'r'::jsonb ? 'server_now', '글자 힌트: 실시간 값도 함께');
select public.check_word(:aid, :invoice, 'INVOICE', 'cccccccc-9999-2222-3333-444444444444') as r \gset
select public.check_word(:aid, :invoice, 'INVOICE', 'cccccccc-9999-2222-3333-444444444444') as r2 \gset
select public.t_ok((:'r'::jsonb ->> 'score')::int = 90 and (:'r'::jsonb ->> 'total_score')::int = 90
                   and (:'r'::jsonb ->> 'solved_count')::int = 1 and :'r'::jsonb ->> 'answer' = 'INVOICE',
                   '맞힘: 단어 90점, 총점 90, 1/2단어');
select public.t_ok((:'r'::jsonb - 'server_now' - 'elapsed_sec') = (:'r2'::jsonb - 'server_now' - 'elapsed_sec'),
                   '같은 요청 다시 보내도 같은 결과, 총점 두 번 안 셈');
select public.reveal_word(:aid, :merger) as r \gset
select public.t_ok(:'r'::jsonb ->> 'answer' = 'MERGER' and (:'r'::jsonb ->> 'total_score')::int = 90
                   and (:'r'::jsonb ->> 'solved_count')::int = 1, '정답 공개: 0점, 맞힌 수에 안 들어감');

-- 이어 풀기: 10분 전에 시작한 것으로 → 경과 시간은 서버 기준 약 600초
reset role;
update public.attempts set started_at = now() - interval '10 minutes' where id = :aid;
set role authenticated;
select set_config('request.jwt.claim.sub', '99999999-0000-0000-0000-000000000009', false) \gset x_
select public.start_attempt('lv-001') as r \gset
select public.t_ok((:'r'::jsonb ->> 'resumed')::boolean and (:'r'::jsonb ->> 'elapsed_sec')::int between 599 and 605
                   and (:'r'::jsonb ->> 'total_score')::int = 90,
                   '이어 풀기: 서버 기준 경과 600초, 총점 90');

-- 오류 이름은 그대로
select set_config('request.jwt.claim.sub', 'eeeeeeee-0000-0000-0000-00000000000e', false) \gset x_
select public.t_raises($q$select public.check_word($q$ || :aid || ', ' || :invoice || $q$, 'INVOICE')$q$,
                       'attempt_not_found', '남의 기록: 오류 이름 그대로');
select public.t_raises($q$select public.start_attempt('no-such')$q$, 'puzzle_not_found', '없는 퍼즐: 오류 이름 그대로');
reset role;
select public.t_ok(not has_function_privilege('authenticated', 'public.check_word_core(bigint, bigint, text, uuid)', 'execute')
                   and not has_function_privilege('authenticated', 'public.start_attempt_core(text)', 'execute')
                   and not has_function_privilege('authenticated', 'public.reveal_letter_core(bigint, bigint, integer, uuid)', 'execute')
                   and not has_function_privilege('authenticated', 'public.reveal_word_core(bigint, bigint, uuid)', 'execute')
                   and not has_function_privilege('authenticated', 'public.attempt_live(bigint)', 'execute')
                   and has_function_privilege('authenticated', 'public.check_word(bigint, bigint, text, uuid)', 'execute')
                   and not has_function_privilege('anon', 'public.check_word(bigint, bigint, text, uuid)', 'execute'),
                   '내부 함수는 앱에서 못 부름, 바깥 함수만');

-- 홈 응답에도 서버 시각 (기존 값은 그대로)
set role authenticated;
select set_config('request.jwt.claim.sub', '99999999-0000-0000-0000-000000000009', false) \gset x_
select public.get_my_records() as r \gset
select public.get_today_puzzle() as t \gset
select public.t_ok(abs(extract(epoch from (:'r'::jsonb ->> 'server_now')::timestamptz - now())) < 5
                   and :'r'::jsonb ? 'streak_days' and :'r'::jsonb ? 'puzzles' and :'r'::jsonb ? 'recent',
                   '내 기록: server_now 추가, 기존 값 그대로');
select public.t_ok(abs(extract(epoch from (:'t'::jsonb ->> 'server_now')::timestamptz - now())) < 5
                   and :'t'::jsonb ? 'puzzle' and :'t'::jsonb ? 'status' and :'t'::jsonb ? 'date',
                   '오늘의 퍼즐: server_now 추가, 기존 값 그대로');
select public.t_ok(jsonb_typeof(public.get_wrong_words()) = 'array', '오답 노트는 그대로 배열');
reset role;
set role anon;
select public.t_raises($q$select public.get_my_records()$q$, 'permission denied', '비로그인: 내 기록 불가');
reset role;
select public.t_ok(not has_function_privilege('authenticated', 'public.get_my_records_core()', 'execute')
                   and not has_function_privilege('authenticated', 'public.get_today_puzzle_core()', 'execute'),
                   '내 기록·오늘의 퍼즐 내부 함수는 앱에서 못 부름');

\echo 'live_check: 모두 통과'
