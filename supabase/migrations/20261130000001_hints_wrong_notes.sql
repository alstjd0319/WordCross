-- 4주차: 글자 힌트·정답 공개, 제출 때 오답 노트 자동 기록, 오늘의 퍼즐, 내 기록 (기획서 3·4·8장)
--
--   reveal_letter(p_attempt_id, p_clue_id, p_index?, p_request_id?)  글자 힌트 (단어당 2회, 1회당 -20점)
--   reveal_word(p_attempt_id, p_clue_id, p_request_id?)              정답 공개 (그 단어 0점)
--   finish_attempt(p_attempt_id)        (수정) 제출할 때 틀렸던·공개한·못 푼 단어를 오답 노트에 넣는다
--   get_wrong_words()                   오답 노트 목록 (단어 철자·뜻·정의·예문 포함)
--   get_today_puzzle()                  오늘의 퍼즐 (초급·중급에서 날짜마다 하나, 모두에게 같음)
--   get_my_records()                    퍼즐별 최고 점수·풀이 수, 최근 기록, 연속 학습 일수
--
-- 날짜(오늘의 퍼즐, 연속 학습 일수)는 한국 시간(Asia/Seoul) 기준이다.

-- ---------------------------------------------------------------------------
-- 글자 힌트로 보여 준 칸 (단어 안에서 0부터 센 위치). 이어 풀기 때 다시 채운다.
-- ---------------------------------------------------------------------------
alter table public.attempt_words
  add column hint_cells smallint[] not null default '{}';

-- ---------------------------------------------------------------------------
-- 내부 도우미
-- ---------------------------------------------------------------------------

-- 기록 하나의 단어별 상태. 3주차 내용에 글자 힌트로 보여 준 글자(hint_letters)를 더한다.
create or replace function public.attempt_words_json(p_attempt_id bigint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'clue_id', pw.id, 'no', pw.no, 'dir', pw.dir,
           'solved', aw.solved, 'revealed', aw.revealed,
           'tries', aw.tries, 'tries_left', 5 - aw.tries,
           'letter_hints', aw.letter_hints, 'score', aw.score,
           'answer', case when aw.solved or aw.revealed then w.word end,
           'hint_letters', (select coalesce(jsonb_agg(jsonb_build_object(
                                     'index', i, 'letter', substr(w.word, i + 1, 1)) order by i), '[]'::jsonb)
                              from unnest(aw.hint_cells) as i))
         order by pw.dir, pw.no), '[]'::jsonb)
  from public.attempt_words aw
  join public.puzzle_words pw on pw.id = aw.puzzle_word_id
  join public.words w on w.id = pw.word_id
  where aw.attempt_id = p_attempt_id;
$$;

-- 단어(p_clue_id)의 p_index 번째 칸을 사용자가 이미 알고 있는지:
-- 그 단어에서 글자 힌트로 봤거나, 교차하는 단어가 맞힘·공개됐거나, 교차 단어의 글자 힌트로 봤으면 안다.
create function public.letter_known(p_attempt_id bigint, p_clue_id bigint, p_index integer)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select pw.puzzle_id, pw.dir, aw.hint_cells,
           case when pw.dir = 'across' then pw.row else pw.row + p_index end as r,
           case when pw.dir = 'across' then pw.col + p_index else pw.col end as c
      from public.puzzle_words pw
      join public.attempt_words aw on aw.puzzle_word_id = pw.id and aw.attempt_id = p_attempt_id
     where pw.id = p_clue_id
  )
  select p_index = any(me.hint_cells)
      or exists (
           select 1
             from public.puzzle_words x
             join public.attempt_words ax on ax.puzzle_word_id = x.id and ax.attempt_id = p_attempt_id
            where x.puzzle_id = me.puzzle_id and x.id <> p_clue_id and x.dir <> me.dir
              and ((x.dir = 'across' and x.row = me.r and me.c between x.col and x.col + x.length - 1)
                or (x.dir = 'down'   and x.col = me.c and me.r between x.row and x.row + x.length - 1))
              and (ax.solved or ax.revealed
                   or (case when x.dir = 'across' then me.c - x.col else me.r - x.row end) = any(ax.hint_cells)))
    from me;
$$;

-- 진행 중인 본인 기록과 그 단어를 잠그고 돌려준다. check_word 와 같은 오류를 낸다.
create function public.lock_attempt_word(p_attempt_id bigint, p_clue_id bigint)
returns public.attempt_words
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_attempt public.attempts;
  v_aw public.attempt_words;
begin
  if v_user is null then
    raise exception 'not_authenticated';
  end if;
  perform public.expire_stale_attempts(v_user);

  select * into v_attempt from public.attempts
   where id = p_attempt_id and user_id = v_user for update;
  if not found then
    raise exception 'attempt_not_found';
  end if;
  if v_attempt.status <> 'in_progress' then
    raise exception 'attempt_closed';
  end if;

  select aw.* into v_aw from public.attempt_words aw
    join public.puzzle_words pw on pw.id = aw.puzzle_word_id
   where aw.attempt_id = p_attempt_id and aw.puzzle_word_id = p_clue_id
     and pw.puzzle_id = v_attempt.puzzle_id
   for update of aw;
  if not found then
    raise exception 'clue_not_in_puzzle';
  end if;
  return v_aw;
end;
$$;

-- ---------------------------------------------------------------------------
-- reveal_letter: 글자 힌트. 단어당 2회, 쓸 때마다 그 단어 점수 -20 (맞혔을 때 적용, 최소 20).
--   p_index 를 주면 그 칸(단어 안 위치, 0부터), 없으면 사용자가 아직 모르는 첫 칸.
-- 반환: {index, row, col, letter, letter_hints, hints_left, tries_left, counted}
-- 오류: (check_word 와 같은 것) + word_done(맞혔거나 공개한 단어), no_tries_left(5번 다 틀림 → 정답 공개만),
--       hint_limit(2회 다 씀), invalid_index, letter_known(이미 아는 칸), no_hidden_letters(모르는 칸 없음)
-- ---------------------------------------------------------------------------
create function public.reveal_letter(p_attempt_id bigint, p_clue_id bigint,
                                     p_index integer default null, p_request_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_aw public.attempt_words;
  v_pw public.puzzle_words;
  v_word text;
  v_index integer := p_index;
  v_result jsonb;
begin
  v_aw := public.lock_attempt_word(p_attempt_id, p_clue_id);

  if p_request_id is not null and v_aw.last_request_id = p_request_id then
    return v_aw.last_result;
  end if;
  if v_aw.solved or v_aw.revealed then
    raise exception 'word_done';
  end if;
  if v_aw.tries >= 5 then
    raise exception 'no_tries_left';
  end if;
  if v_aw.letter_hints >= 2 then
    raise exception 'hint_limit';
  end if;

  select * into v_pw from public.puzzle_words where id = p_clue_id;
  select word into v_word from public.words where id = v_pw.word_id;

  if v_index is null then
    select i into v_index from generate_series(0, v_pw.length - 1) as i
     where not public.letter_known(p_attempt_id, p_clue_id, i)
     order by i limit 1;
    if v_index is null then
      raise exception 'no_hidden_letters';
    end if;
  else
    if v_index < 0 or v_index >= v_pw.length then
      raise exception 'invalid_index';
    end if;
    if public.letter_known(p_attempt_id, p_clue_id, v_index) then
      raise exception 'letter_known';
    end if;
  end if;

  v_aw.letter_hints := v_aw.letter_hints + 1;
  v_result := jsonb_build_object(
    'index', v_index,
    'row', case when v_pw.dir = 'across' then v_pw.row else v_pw.row + v_index end,
    'col', case when v_pw.dir = 'across' then v_pw.col + v_index else v_pw.col end,
    'letter', substr(v_word, v_index + 1, 1),
    'letter_hints', v_aw.letter_hints, 'hints_left', 2 - v_aw.letter_hints,
    'tries_left', 5 - v_aw.tries, 'counted', true);

  update public.attempt_words
     set letter_hints = v_aw.letter_hints,
         hint_cells = array_append(hint_cells, v_index::smallint),
         last_request_id = p_request_id, last_result = v_result
   where attempt_id = p_attempt_id and puzzle_word_id = p_clue_id;

  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- reveal_word: 정답 공개. 그 단어는 0점이고 제출할 때 오답 노트에 들어간다.
--   5번 다 틀린 뒤에도 쓸 수 있다. 이미 맞혔거나 공개한 단어는 세지 않고 상태만 돌려준다.
-- 반환: {solved, revealed, answer, score, tries, tries_left, letter_hints, counted}
-- ---------------------------------------------------------------------------
create function public.reveal_word(p_attempt_id bigint, p_clue_id bigint, p_request_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_aw public.attempt_words;
  v_word text;
  v_result jsonb;
begin
  v_aw := public.lock_attempt_word(p_attempt_id, p_clue_id);

  if p_request_id is not null and v_aw.last_request_id = p_request_id then
    return v_aw.last_result;
  end if;

  select w.word into v_word from public.puzzle_words pw
    join public.words w on w.id = pw.word_id where pw.id = p_clue_id;

  if v_aw.solved or v_aw.revealed then
    return jsonb_build_object('solved', v_aw.solved, 'revealed', v_aw.revealed, 'answer', v_word,
                              'score', v_aw.score, 'tries', v_aw.tries, 'tries_left', 5 - v_aw.tries,
                              'letter_hints', v_aw.letter_hints, 'counted', false);
  end if;

  v_result := jsonb_build_object('solved', false, 'revealed', true, 'answer', v_word,
                                 'score', 0, 'tries', v_aw.tries, 'tries_left', 5 - v_aw.tries,
                                 'letter_hints', v_aw.letter_hints, 'counted', true);
  update public.attempt_words
     set revealed = true, score = 0, last_request_id = p_request_id, last_result = v_result
   where attempt_id = p_attempt_id and puzzle_word_id = p_clue_id;

  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- 오답 노트에 들어갈 단어: 한 번이라도 틀렸거나(맞히기 전 오답 포함), 정답을 공개했거나, 못 푼 단어.
-- ---------------------------------------------------------------------------
create function public.is_wrong_word(p_solved boolean, p_revealed boolean, p_tries smallint)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_revealed or not p_solved or p_tries > 1;
$$;

-- ---------------------------------------------------------------------------
-- finish_attempt (수정): 진행 중 → 끝냄으로 바뀌는 그 한 번에 오답 노트를 채운다.
--   새 오답은 1번 상자(1일 뒤 복습). 이미 있는 단어는 오답 횟수 +1, 1번 상자로, 숙달 해제.
--   포기(24시간 방치)한 기록은 오답 노트에 넣지 않는다.
--   3주차에는 제출 전에 24시간 만료를 확인하지 않아 방치한 기록도 제출됐다 → 먼저 만료 처리한다.
-- 반환: 3주차 내용 + finished_at, wrong_added(오답 노트에 넣은 단어 수), words[].to_wrong_note
-- ---------------------------------------------------------------------------
create or replace function public.finish_attempt(p_attempt_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_attempt public.attempts;
begin
  if v_user is null then
    raise exception 'not_authenticated';
  end if;
  perform public.expire_stale_attempts(v_user);

  select * into v_attempt from public.attempts
   where id = p_attempt_id and user_id = v_user for update;
  if not found then
    raise exception 'attempt_not_found';
  end if;
  if v_attempt.status = 'abandoned' then
    raise exception 'attempt_closed';
  end if;

  if v_attempt.status = 'in_progress' then
    update public.attempts a
       set status = 'finished',
           finished_at = now(),
           duration_sec = greatest(0, extract(epoch from now() - a.started_at))::integer,
           score = (select coalesce(sum(score), 0) from public.attempt_words where attempt_id = a.id),
           correct_count = (select count(*) from public.attempt_words
                             where attempt_id = a.id and solved and not revealed)
     where a.id = p_attempt_id
     returning * into v_attempt;

    insert into public.wrong_words as ww (user_id, word_id)
    select v_user, pw.word_id
      from public.attempt_words aw
      join public.puzzle_words pw on pw.id = aw.puzzle_word_id
     where aw.attempt_id = p_attempt_id
       and public.is_wrong_word(aw.solved, aw.revealed, aw.tries)
    on conflict (user_id, word_id) do update
       set wrong_count = ww.wrong_count + 1,
           box = 1,
           next_review_at = now() + interval '1 day',
           mastered = false,
           last_wrong_at = now();
  end if;

  return jsonb_build_object(
    'attempt_id', v_attempt.id, 'puzzle_id', v_attempt.puzzle_id,
    'score', v_attempt.score, 'max_score', v_attempt.total_count * 100,
    'correct', v_attempt.correct_count, 'total', v_attempt.total_count,
    'accuracy', case when v_attempt.total_count > 0
                     then round(v_attempt.correct_count::numeric / v_attempt.total_count, 3) else 0 end,
    'duration_sec', v_attempt.duration_sec,
    'finished_at', v_attempt.finished_at,
    'wrong_added', (select count(*) from public.attempt_words aw
                     where aw.attempt_id = v_attempt.id
                       and public.is_wrong_word(aw.solved, aw.revealed, aw.tries)),
    'words', (select coalesce(jsonb_agg(jsonb_build_object(
                'clue_id', pw.id, 'no', pw.no, 'dir', pw.dir, 'word', w.word,
                'meaning_ko', w.meaning_ko, 'solved', aw.solved, 'revealed', aw.revealed,
                'tries', aw.tries, 'letter_hints', aw.letter_hints, 'score', aw.score,
                'to_wrong_note', public.is_wrong_word(aw.solved, aw.revealed, aw.tries))
              order by pw.dir, pw.no), '[]'::jsonb)
              from public.attempt_words aw
              join public.puzzle_words pw on pw.id = aw.puzzle_word_id
              join public.words w on w.id = pw.word_id
             where aw.attempt_id = v_attempt.id));
end;
$$;

-- ---------------------------------------------------------------------------
-- get_wrong_words: 오답 노트. words 테이블은 앱이 못 읽으므로 철자·힌트를 여기서 함께 준다.
--   틀린 단어라 철자를 보여 줘도 된다. 숙달한 단어도 포함(mastered), 복습할 날이 된 것은 due.
--   정렬: 복습할 날이 된 것 → 다음 복습일 → 최근에 틀린 순.
-- 삭제는 앱에서 wrong_words 에 직접 (RLS: 본인 행만).
-- ---------------------------------------------------------------------------
create function public.get_wrong_words()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'word_id', w.id, 'word', w.word, 'level', w.level, 'pos', w.pos,
           'meaning_ko', w.meaning_ko, 'definition_en', w.definition_en,
           'example', w.example, 'example_blank', w.example_blank,
           'wrong_count', ww.wrong_count, 'box', ww.box, 'mastered', ww.mastered,
           'next_review_at', ww.next_review_at, 'due', not ww.mastered and ww.next_review_at <= now(),
           'last_wrong_at', ww.last_wrong_at)
         order by (not ww.mastered and ww.next_review_at <= now()) desc, ww.mastered,
                  ww.next_review_at, ww.last_wrong_at desc), '[]'::jsonb)
  from public.wrong_words ww
  join public.words w on w.id = ww.word_id
  where ww.user_id = auth.uid();
$$;

-- ---------------------------------------------------------------------------
-- 오늘의 퍼즐: 공개된 초급·중급 퍼즐을 초급·중급이 번갈아 나오게 줄 세우고, 날짜마다 다음 것.
--   모든 사용자에게 같은 퍼즐이다. 퍼즐이 늘거나 줄면 순서가 바뀔 수 있다.
-- 반환: {date, puzzle: {id, level, rows, cols, word_count} | null, status, best_score, attempt_id}
--   status: new(오늘 안 풂) / in_progress(풀던 중) / finished(한 번 이상 끝냄)
-- ---------------------------------------------------------------------------
create function public.get_today_puzzle()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_count integer;
  v_puzzle public.puzzles;
  v_attempt_id bigint;
  v_best integer;
begin
  if v_user is null then
    raise exception 'not_authenticated';
  end if;

  select count(*) into v_count from public.puzzles
   where published and level in ('beginner', 'intermediate');
  if v_count = 0 then
    return jsonb_build_object('date', v_today, 'puzzle', null, 'status', 'new',
                              'best_score', null, 'attempt_id', null);
  end if;

  select * into v_puzzle from public.puzzles
   where id = (select q.id
                 from (select p.id, p.level, row_number() over (partition by p.level order by p.id) as k
                         from public.puzzles p
                        where p.published and p.level in ('beginner', 'intermediate')) q
                order by q.k, q.level
               offset ((v_today - date '2026-01-01') % v_count) limit 1);

  select id into v_attempt_id from public.attempts
   where user_id = v_user and puzzle_id = v_puzzle.id and status = 'in_progress'
     and started_at >= now() - interval '24 hours';
  select max(score) into v_best from public.attempts
   where user_id = v_user and puzzle_id = v_puzzle.id and status = 'finished';

  return jsonb_build_object(
    'date', v_today,
    'puzzle', jsonb_build_object('id', v_puzzle.id, 'level', v_puzzle.level,
                                 'rows', v_puzzle.rows, 'cols', v_puzzle.cols,
                                 'word_count', v_puzzle.word_count),
    'status', case when v_attempt_id is not null then 'in_progress'
                   when v_best is not null then 'finished' else 'new' end,
    'best_score', v_best,
    'attempt_id', v_attempt_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- get_my_records: 퍼즐 목록·홈 화면용 내 기록.
-- 반환: {streak_days, played_today, puzzles: [{puzzle_id, plays, best_score, max_score, last_finished_at,
--         in_progress}], recent: [최근 끝낸 5개 {attempt_id, puzzle_id, level, score, max_score, correct,
--         total, accuracy, duration_sec, finished_at}]}
--   streak_days: 퍼즐을 하나 이상 끝낸 날이 오늘(또는 어제)까지 며칠 이어졌는지. 오늘 아직 안 풀었어도
--   어제까지 이어졌으면 끊지 않는다.
-- 지난 결과 화면은 finish_attempt(그 attempt_id) 를 다시 부르면 같은 결과를 받는다.
-- ---------------------------------------------------------------------------
create function public.get_my_records()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_streak integer := 0;
  v_day date;
begin
  if v_user is null then
    raise exception 'not_authenticated';
  end if;

  -- 오늘 또는 어제부터 거꾸로, 끝낸 기록이 있는 날이 이어지는 만큼 센다.
  v_day := v_today;
  if not exists (select 1 from public.attempts where user_id = v_user and status = 'finished'
                    and (finished_at at time zone 'Asia/Seoul')::date = v_day) then
    v_day := v_today - 1;
  end if;
  while exists (select 1 from public.attempts where user_id = v_user and status = 'finished'
                   and (finished_at at time zone 'Asia/Seoul')::date = v_day) loop
    v_streak := v_streak + 1;
    v_day := v_day - 1;
  end loop;

  return jsonb_build_object(
    'streak_days', v_streak,
    'played_today', exists (select 1 from public.attempts where user_id = v_user and status = 'finished'
                               and (finished_at at time zone 'Asia/Seoul')::date = v_today),
    'puzzles', (select coalesce(jsonb_agg(r order by r ->> 'puzzle_id'), '[]'::jsonb) from (
                  select jsonb_build_object(
                           'puzzle_id', a.puzzle_id,
                           'plays', count(*) filter (where a.status = 'finished'),
                           'best_score', max(a.score) filter (where a.status = 'finished'),
                           'max_score', max(a.total_count) * 100,
                           'last_finished_at', max(a.finished_at) filter (where a.status = 'finished'),
                           'in_progress', bool_or(a.status = 'in_progress'
                                                  and a.started_at >= now() - interval '24 hours')) as r
                    from public.attempts a
                   where a.user_id = v_user
                   group by a.puzzle_id) t),
    'recent', (select coalesce(jsonb_agg(jsonb_build_object(
                 'attempt_id', a.id, 'puzzle_id', a.puzzle_id, 'level', p.level,
                 'score', a.score, 'max_score', a.total_count * 100,
                 'correct', a.correct_count, 'total', a.total_count,
                 'accuracy', case when a.total_count > 0
                                  then round(a.correct_count::numeric / a.total_count, 3) else 0 end,
                 'duration_sec', a.duration_sec, 'finished_at', a.finished_at)
                 order by a.finished_at desc), '[]'::jsonb)
                 from (select * from public.attempts
                        where user_id = v_user and status = 'finished'
                        order by finished_at desc limit 5) a
                 join public.puzzles p on p.id = a.puzzle_id));
end;
$$;

-- ---------------------------------------------------------------------------
-- 권한: 앱(로그인 사용자)은 새 RPC 만. 내부 도우미는 막는다.
-- ---------------------------------------------------------------------------
revoke execute on function public.reveal_letter(bigint, bigint, integer, uuid) from public, anon;
revoke execute on function public.reveal_word(bigint, bigint, uuid) from public, anon;
revoke execute on function public.get_wrong_words() from public, anon;
revoke execute on function public.get_today_puzzle() from public, anon;
revoke execute on function public.get_my_records() from public, anon;
grant execute on function public.reveal_letter(bigint, bigint, integer, uuid) to authenticated;
grant execute on function public.reveal_word(bigint, bigint, uuid) to authenticated;
grant execute on function public.get_wrong_words() to authenticated;
grant execute on function public.get_today_puzzle() to authenticated;
grant execute on function public.get_my_records() to authenticated;

revoke execute on function public.letter_known(bigint, bigint, integer) from public, anon, authenticated;
revoke execute on function public.lock_attempt_word(bigint, bigint) from public, anon, authenticated;
revoke execute on function public.is_wrong_word(boolean, boolean, smallint) from public, anon, authenticated;
