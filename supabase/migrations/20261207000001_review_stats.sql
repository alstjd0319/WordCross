-- 5주차: 복습 카드(Leitner 상자 이동)와 통계.
--   get_review_cards(p_limit?)                       오늘 복습할 카드 (복습 날짜가 된 오답 노트 단어)
--   review_word(p_word_id, p_known, p_request_id?)   복습 카드 '알았음' / '몰랐음'
--   get_my_stats()                                   마이페이지 통계
--
-- 상자 규칙 (기획서 4장):
--   1번 상자 → 1일 뒤 복습. 새 오답이나 다시 틀린 단어, 복습에서 '몰랐음'.
--   2번 상자 → 3일 뒤 복습. 1번 상자에서 '알았음'.
--   숙달     → 2번 상자에서 '알았음' (연속 2회). 알림 대상 아님. 퍼즐에서 다시 틀리면 1번 상자로 (finish_attempt).
--   복습 날짜가 안 된 단어에 '알았음'을 누르면 상자를 옮기지 않는다 (counted=false). 미리 두 번 눌러 숙달되는 것을 막는다.
--   '몰랐음'은 언제 눌러도 1번 상자, 1일 뒤로 되돌린다.

-- ---------------------------------------------------------------------------
-- 복습 기록: 같은 요청을 두 번 처리하지 않게 하고, 통계(복습 횟수)에 쓴다.
-- ---------------------------------------------------------------------------
create table public.review_logs (
  id              bigint generated always as identity primary key,
  user_id         uuid not null default auth.uid() references auth.users (id) on delete cascade,
  word_id         bigint not null references public.words (id) on delete cascade,
  known           boolean not null,
  counted         boolean not null,
  box_before      smallint not null,
  box_after       smallint not null,
  mastered_after  boolean not null,
  request_id      uuid,
  result          jsonb not null,
  reviewed_at     timestamptz not null default now(),
  unique (user_id, request_id)
);
create index review_logs_user_idx on public.review_logs (user_id, reviewed_at desc);

alter table public.review_logs enable row level security;
revoke all on public.review_logs from anon;
revoke insert, update, delete, truncate on public.review_logs from authenticated;
create policy "own review logs: select" on public.review_logs for select to authenticated
  using (user_id = (select auth.uid()));
-- 쓰기는 review_word 에서만.

-- 상자·다음 복습일·숙달은 서버 규칙으로만 바뀌게 한다. 앱은 오답 노트에서 빼기(삭제)만 직접 한다.
drop policy "own wrong words: update" on public.wrong_words;
revoke update on public.wrong_words from authenticated;

-- ---------------------------------------------------------------------------
-- get_review_cards: 복습 날짜가 된(숙달 아닌) 단어를 오래 기다린 순으로.
-- 반환: {due_count, next_review_at, cards: [{word_id, word, level, pos, meaning_ko, definition_en,
--         example, example_blank, box, wrong_count, next_review_at}]}
--   due_count: 지금 복습할 단어 수 (p_limit 과 상관없이 전체)
--   next_review_at: 아직 날짜가 안 된 단어 중 가장 이른 복습 시각 (복습 알림 예약용, 없으면 null)
--   p_limit: 1~100, 기본 20
-- ---------------------------------------------------------------------------
create function public.get_review_cards(p_limit integer default 20)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_limit integer := least(greatest(coalesce(p_limit, 20), 1), 100);
begin
  if v_user is null then
    raise exception 'not_authenticated';
  end if;

  return jsonb_build_object(
    'due_count', (select count(*) from public.wrong_words
                   where user_id = v_user and not mastered and next_review_at <= now()),
    'next_review_at', (select min(next_review_at) from public.wrong_words
                        where user_id = v_user and not mastered and next_review_at > now()),
    'cards', (select coalesce(jsonb_agg(jsonb_build_object(
                'word_id', w.id, 'word', w.word, 'level', w.level, 'pos', w.pos,
                'meaning_ko', w.meaning_ko, 'definition_en', w.definition_en,
                'example', w.example, 'example_blank', w.example_blank,
                'box', c.box, 'wrong_count', c.wrong_count, 'next_review_at', c.next_review_at)
                order by c.next_review_at, c.last_wrong_at), '[]'::jsonb)
                from (select * from public.wrong_words
                       where user_id = v_user and not mastered and next_review_at <= now()
                       order by next_review_at, last_wrong_at
                       limit v_limit) c
                join public.words w on w.id = c.word_id));
end;
$$;

-- ---------------------------------------------------------------------------
-- review_word: 복습 카드 결과.
--   p_known = true '알았음', false '몰랐음'. 같은 p_request_id 로 다시 보내면 처음 결과를 돌려준다.
-- 반환: {word_id, known, counted, box, mastered, next_review_at, due_left}
--   counted: 상자를 옮겼는지 (복습 날짜 전 '알았음'은 false)
--   due_left: 이 결과 뒤 지금 복습할 단어 수
-- 오류: not_authenticated, not_in_wrong_notes, already_mastered
-- ---------------------------------------------------------------------------
create function public.review_word(p_word_id bigint, p_known boolean, p_request_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_ww public.wrong_words;
  v_box_before smallint;
  v_counted boolean;
  v_result jsonb;
begin
  if v_user is null then
    raise exception 'not_authenticated';
  end if;
  if p_known is null then
    raise exception 'invalid_answer';
  end if;

  if p_request_id is not null then
    select result into v_result from public.review_logs
     where user_id = v_user and request_id = p_request_id;
    if found then
      return v_result;
    end if;
  end if;

  select * into v_ww from public.wrong_words
   where user_id = v_user and word_id = p_word_id
   for update;
  if not found then
    raise exception 'not_in_wrong_notes';
  end if;
  if v_ww.mastered then
    raise exception 'already_mastered';
  end if;

  v_box_before := v_ww.box;
  if not p_known then
    v_counted := true;
    update public.wrong_words
       set box = 1, next_review_at = now() + interval '1 day'
     where user_id = v_user and word_id = p_word_id
     returning * into v_ww;
  elsif v_ww.next_review_at > now() then
    v_counted := false;
  elsif v_ww.box = 1 then
    v_counted := true;
    update public.wrong_words
       set box = 2, next_review_at = now() + interval '3 days'
     where user_id = v_user and word_id = p_word_id
     returning * into v_ww;
  else
    v_counted := true;
    update public.wrong_words
       set mastered = true
     where user_id = v_user and word_id = p_word_id
     returning * into v_ww;
  end if;

  v_result := jsonb_build_object(
    'word_id', p_word_id, 'known', p_known, 'counted', v_counted,
    'box', v_ww.box, 'mastered', v_ww.mastered, 'next_review_at', v_ww.next_review_at,
    'due_left', (select count(*) from public.wrong_words
                  where user_id = v_user and not mastered and next_review_at <= now()));

  insert into public.review_logs (user_id, word_id, known, counted, box_before, box_after,
                                  mastered_after, request_id, result)
  values (v_user, p_word_id, p_known, v_counted, v_box_before, v_ww.box, v_ww.mastered,
          p_request_id, v_result);

  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- get_my_stats: 마이페이지 통계. 끝낸(finished) 풀이만 센다 (포기·진행 중 제외).
-- 반환: {plays, puzzles_cleared, words_total, words_correct, accuracy, total_time_sec, best_score,
--         levels: [{level, puzzles, cleared, plays, accuracy, best_score}]  (초급·중급·고급 항상 3개),
--         wrong_notes: {total, due, box1, box2, mastered},
--         reviews: {total, today, known}}
--   accuracy: 맞힌 단어 / 전체 단어 (0~1, 소수 셋째 자리). puzzles: 공개된 퍼즐 수.
--   reviews.today 는 한국 시간 기준.
-- ---------------------------------------------------------------------------
create function public.get_my_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Seoul')::date;
begin
  if v_user is null then
    raise exception 'not_authenticated';
  end if;

  return (
    select jsonb_build_object(
      'plays', count(*),
      'puzzles_cleared', count(distinct a.puzzle_id),
      'words_total', coalesce(sum(a.total_count), 0),
      'words_correct', coalesce(sum(a.correct_count), 0),
      'accuracy', case when coalesce(sum(a.total_count), 0) > 0
                       then round(sum(a.correct_count)::numeric / sum(a.total_count), 3) else 0 end,
      'total_time_sec', coalesce(sum(a.duration_sec), 0),
      'best_score', max(a.score),
      'levels', (select jsonb_agg(t.row order by t.ord) from (
                   select l.ord, jsonb_build_object(
                     'level', l.level,
                     'puzzles', (select count(*) from public.puzzles p where p.published and p.level = l.level),
                     'cleared', count(distinct f.puzzle_id),
                     'plays', count(f.id),
                     'accuracy', case when coalesce(sum(f.total_count), 0) > 0
                                      then round(sum(f.correct_count)::numeric / sum(f.total_count), 3) else 0 end,
                     'best_score', max(f.score)) as row
                     from (values ('beginner'::public.level, 1), ('intermediate', 2), ('advanced', 3))
                          as l(level, ord)
                     left join (select a2.id, a2.puzzle_id, a2.score, a2.total_count, a2.correct_count, p2.level
                                  from public.attempts a2
                                  join public.puzzles p2 on p2.id = a2.puzzle_id
                                 where a2.user_id = v_user and a2.status = 'finished') f
                       on f.level = l.level
                    group by l.level, l.ord) t),
      'wrong_notes', (select jsonb_build_object(
                        'total', count(*),
                        'due', count(*) filter (where not ww.mastered and ww.next_review_at <= now()),
                        'box1', count(*) filter (where not ww.mastered and ww.box = 1),
                        'box2', count(*) filter (where not ww.mastered and ww.box = 2),
                        'mastered', count(*) filter (where ww.mastered))
                        from public.wrong_words ww where ww.user_id = v_user),
      'reviews', (select jsonb_build_object(
                    'total', count(*),
                    'today', count(*) filter (where (r.reviewed_at at time zone 'Asia/Seoul')::date = v_today),
                    'known', count(*) filter (where r.known))
                    from public.review_logs r where r.user_id = v_user))
    from public.attempts a
    where a.user_id = v_user and a.status = 'finished');
end;
$$;

-- ---------------------------------------------------------------------------
-- 권한
-- ---------------------------------------------------------------------------
revoke execute on function public.get_review_cards(integer) from public, anon;
revoke execute on function public.review_word(bigint, boolean, uuid) from public, anon;
revoke execute on function public.get_my_stats() from public, anon;
grant execute on function public.get_review_cards(integer) to authenticated;
grant execute on function public.review_word(bigint, boolean, uuid) to authenticated;
grant execute on function public.get_my_stats() to authenticated;
