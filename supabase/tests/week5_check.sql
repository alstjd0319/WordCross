-- 5주차 검사: 복습 카드(Leitner 상자 이동), 통계, 오답 노트 직접 수정 막기.
-- run_rls_check.sh 가 week4_check.sql 다음에 실행한다 (t_ok·t_raises 는 week4 에서 만든 것). 하나라도 틀리면 ERROR 로 멈춘다.
\set ON_ERROR_STOP 1
\set QUIET 1

-- 데이터: w5-001 (초급) 1가로 AGENDA, 3가로 BUDGET. 사용자 E 가 풀고, F 는 남.
insert into auth.users (id) values ('eeeeeeee-0000-0000-0000-000000000005'), ('ffffffff-0000-0000-0000-000000000006');
insert into public.words (word, type, level, meaning_ko, definition_en, example, example_blank, source) values
  ('AGENDA', 'learn', 'beginner', '안건', 'a list of things to discuss', null, null, 'TSL'),
  ('BUDGET', 'learn', 'beginner', '예산', 'a plan for spending money', 'We are over budget.', 'We are over _____.', 'TSL'),
  ('CLIENT', 'learn', 'beginner', '고객', null, null, null, 'TSL'),
  ('DEPOSIT', 'learn', 'beginner', '보증금', null, null, null, 'TSL');
update public.words set example_ko = '예산을 넘었어요.' where word = 'BUDGET';
insert into public.puzzles (id, level, rows, cols, template, word_count, published) values
  ('w5-001', 'beginner', 9, 9, 'uk-9-01', 2, true);
insert into public.puzzle_words (puzzle_id, no, dir, row, col, length, word_id)
select 'w5-001', v.no, 'across', v.r, 0, length(v.w), (select id from public.words where word = v.w)
  from (values (1, 0, 'AGENDA'), (3, 2, 'BUDGET')) as v(no, r, w);
select (select id from public.puzzle_words where puzzle_id = 'w5-001' and no = 1) as agenda,
       (select id from public.puzzle_words where puzzle_id = 'w5-001' and no = 3) as budget,
       (select id from public.words where word = 'AGENDA') as agenda_w,
       (select id from public.words where word = 'BUDGET') as budget_w,
       (select id from public.words where word = 'CLIENT') as client_w,
       (select id from public.words where word = 'DEPOSIT') as deposit_w \gset
-- E 가 오답 노트에서 뺄 단어, F 의 복습할 단어 2개
insert into public.wrong_words (user_id, word_id) values ('eeeeeeee-0000-0000-0000-000000000005', :deposit_w);
insert into public.wrong_words (user_id, word_id, next_review_at) values
  ('ffffffff-0000-0000-0000-000000000006', :agenda_w, now() - interval '2 hours'),
  ('ffffffff-0000-0000-0000-000000000006', :client_w, now() - interval '1 hour');

-- ---------------------------------------------------------------- 사용자 E: 아직 기록 없음
set role authenticated;
select set_config('request.jwt.claim.sub', 'eeeeeeee-0000-0000-0000-000000000005', false) \gset x_
select public.get_my_stats() as s \gset
select public.t_ok((:'s'::jsonb ->> 'plays')::int = 0 and (:'s'::jsonb ->> 'accuracy')::numeric = 0
                   and jsonb_array_length(:'s'::jsonb -> 'levels') = 3
                   and :'s'::jsonb -> 'levels' -> 0 ->> 'level' = 'beginner'
                   and (:'s'::jsonb -> 'levels' -> 0 ->> 'plays')::int = 0,
                   '통계: 기록이 없으면 0, 난이도는 항상 3개');

-- 한 판 풀기: AGENDA 맞힘, BUDGET 한 번 틀리고 제출 → BUDGET 오답 노트 1번 상자
select (public.start_attempt('w5-001') ->> 'attempt_id')::bigint as aid \gset
select public.check_word(:aid, :agenda, 'AGENDA') \g /dev/null
select public.check_word(:aid, :budget, 'BUDGEX') \g /dev/null
select public.finish_attempt(:aid) \g /dev/null

select public.get_review_cards() as c \gset
select public.t_ok((:'c'::jsonb ->> 'due_count')::int = 0 and :'c'::jsonb -> 'cards' = '[]'::jsonb
                   and (:'c'::jsonb ->> 'next_review_at')::timestamptz between now() + interval '23 hours'
                                                                       and now() + interval '25 hours',
                   '새 오답은 내일 복습: 오늘 카드 0개, 다음 복습 시각 약 1일 뒤');

select public.review_word(:budget_w, true) as r \gset
select public.t_ok((:'r'::jsonb ->> 'counted')::boolean = false and (:'r'::jsonb ->> 'box')::int = 1,
                   '복습 날짜 전 알았음은 상자를 옮기지 않음');
select public.review_word(:budget_w, false) as r \gset
select public.t_ok((:'r'::jsonb ->> 'counted')::boolean and (:'r'::jsonb ->> 'box')::int = 1
                   and (:'r'::jsonb ->> 'next_review_at')::timestamptz > now() + interval '23 hours',
                   '몰랐음은 언제나 1번 상자, 1일 뒤');

-- 복습 날짜가 된 것으로 만든다
reset role;
update public.wrong_words set next_review_at = now() - interval '1 minute'
 where user_id = 'eeeeeeee-0000-0000-0000-000000000005' and word_id = :budget_w;
set role authenticated;
select set_config('request.jwt.claim.sub', 'eeeeeeee-0000-0000-0000-000000000005', false) \gset x_

select public.get_review_cards() as c \gset
select public.t_ok((:'c'::jsonb ->> 'due_count')::int = 1
                   and :'c'::jsonb -> 'cards' -> 0 ->> 'word' = 'BUDGET'
                   and :'c'::jsonb -> 'cards' -> 0 ->> 'meaning_ko' = '예산'
                   and :'c'::jsonb -> 'cards' -> 0 ->> 'example_blank' = 'We are over _____.'
                   and :'c'::jsonb -> 'cards' -> 0 ->> 'example_ko' = '예산을 넘었어요.'
                   and (:'c'::jsonb -> 'cards' -> 0 ->> 'box')::int = 1,
                   '복습 카드: 날짜가 된 BUDGET, 뜻·빈칸 예문 포함');

select public.review_word(:budget_w, true, 'bbbbbbbb-1111-2222-3333-444444444444') as r \gset
select public.review_word(:budget_w, true, 'bbbbbbbb-1111-2222-3333-444444444444') as r2 \gset
select public.t_ok((:'r'::jsonb ->> 'counted')::boolean and (:'r'::jsonb ->> 'box')::int = 2
                   and (:'r'::jsonb ->> 'next_review_at')::timestamptz between now() + interval '71 hours'
                                                                        and now() + interval '73 hours'
                   and (:'r'::jsonb ->> 'due_left')::int = 0,
                   '1번 상자에서 알았음 → 2번 상자, 3일 뒤');
select public.t_ok(:'r'::jsonb = :'r2'::jsonb
                   and (select count(*) from public.review_logs
                         where request_id = 'bbbbbbbb-1111-2222-3333-444444444444') = 1,
                   '같은 요청을 다시 보내면 한 번만 처리');

reset role;
update public.wrong_words set next_review_at = now() - interval '1 minute'
 where user_id = 'eeeeeeee-0000-0000-0000-000000000005' and word_id = :budget_w;
set role authenticated;
select set_config('request.jwt.claim.sub', 'eeeeeeee-0000-0000-0000-000000000005', false) \gset x_
select public.review_word(:budget_w, true) as r \gset
select public.t_ok((:'r'::jsonb ->> 'mastered')::boolean and (:'r'::jsonb ->> 'box')::int = 2,
                   '2번 상자에서 알았음 → 숙달');
select public.t_ok((public.get_review_cards() ->> 'next_review_at') is null
                   or (public.get_review_cards() ->> 'next_review_at')::timestamptz > now(),
                   '숙달한 단어는 복습 카드·알림 대상이 아님');
select public.t_raises($q$select public.review_word($q$ || :budget_w || $q$, true)$q$,
                       'already_mastered', '숙달한 단어는 복습 불가');
select public.t_raises($q$select public.review_word($q$ || :agenda_w || $q$, true)$q$,
                       'not_in_wrong_notes', '오답 노트에 없는 단어는 복습 불가');
select public.t_raises($q$select public.review_word($q$ || :deposit_w || $q$, null)$q$,
                       'invalid_answer', '알았음·몰랐음 없이 보내면 거부');

-- 앱이 상자·숙달을 직접 바꿀 수 없음. 빼기(삭제)는 그대로 됨.
select public.t_raises($q$update public.wrong_words set mastered = true, box = 2$q$,
                       'permission denied', '오답 노트 상자·숙달 직접 수정 불가');
select public.t_raises($q$insert into public.review_logs (word_id, known, counted, box_before, box_after, mastered_after, result)
                          values (1, true, true, 1, 2, false, '{}')$q$,
                       'permission denied', '복습 기록 직접 쓰기 불가');
delete from public.wrong_words where word_id = :deposit_w;
select public.t_ok(not exists (select 1 from public.wrong_words where word_id = :deposit_w),
                   '오답 노트에서 빼기는 그대로 됨');

-- 통계: 1판, 단어 2개 중 1개 맞힘, 복습 4번 (날짜 전 알았음·몰랐음·알았음·알았음, 같은 요청 중복은 안 셈)
select public.get_my_stats() as s \gset
select public.t_ok((:'s'::jsonb ->> 'plays')::int = 1 and (:'s'::jsonb ->> 'puzzles_cleared')::int = 1
                   and (:'s'::jsonb ->> 'words_total')::int = 2 and (:'s'::jsonb ->> 'words_correct')::int = 1
                   and (:'s'::jsonb ->> 'accuracy')::numeric = 0.5
                   and (:'s'::jsonb ->> 'total_time_sec')::int >= 0
                   and (:'s'::jsonb ->> 'best_score')::int = 100,
                   '통계: 풀이 수·정답률·누적 시간·최고 점수');
select public.t_ok((:'s'::jsonb -> 'levels' -> 0 ->> 'plays')::int = 1
                   and (:'s'::jsonb -> 'levels' -> 0 ->> 'cleared')::int = 1
                   and (:'s'::jsonb -> 'levels' -> 0 ->> 'accuracy')::numeric = 0.5
                   and (:'s'::jsonb -> 'levels' -> 0 ->> 'puzzles')::int >= 1
                   and (:'s'::jsonb -> 'levels' -> 1 ->> 'plays')::int = 0,
                   '통계: 난이도별 현황 (초급만 1판)');
select public.t_ok(:'s'::jsonb -> 'wrong_notes' = '{"total": 1, "due": 0, "box1": 0, "box2": 0, "mastered": 1}'::jsonb,
                   '통계: 오답 노트 상자별 개수');
select public.t_ok(:'s'::jsonb -> 'reviews' = '{"total": 4, "today": 4, "known": 3}'::jsonb,
                   '통계: 복습 횟수');

-- ---------------------------------------------------------------- 사용자 F: 남의 것은 안 보임
select set_config('request.jwt.claim.sub', 'ffffffff-0000-0000-0000-000000000006', false) \gset x_
select public.get_review_cards(1) as c \gset
select public.t_ok((:'c'::jsonb ->> 'due_count')::int = 2 and jsonb_array_length(:'c'::jsonb -> 'cards') = 1
                   and :'c'::jsonb -> 'cards' -> 0 ->> 'word' = 'AGENDA',
                   '개수 제한: 2개 중 오래 기다린 1개만');
select public.t_raises($q$select public.review_word($q$ || :budget_w || $q$, true)$q$,
                       'not_in_wrong_notes', '남의 오답 단어는 복습 불가');
select public.t_ok((public.get_my_stats() ->> 'plays')::int = 0
                   and (public.get_my_stats() -> 'reviews' ->> 'total')::int = 0,
                   '남의 풀이·복습은 통계에 안 들어감');
select public.t_ok((select count(*) from public.review_logs) = 0, '남의 복습 기록은 안 보임');

-- ---------------------------------------------------------------- 비로그인
set role anon;
select set_config('request.jwt.claim.sub', '', false) \gset x_
select public.t_raises($q$select public.get_review_cards()$q$, 'permission denied', '비로그인: 복습 카드 불가');
select public.t_raises($q$select public.review_word(1, true)$q$, 'permission denied', '비로그인: 복습 불가');
select public.t_raises($q$select public.get_my_stats()$q$, 'permission denied', '비로그인: 통계 불가');
reset role;

\echo 'week5_check: 모두 통과'
