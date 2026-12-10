-- 예문 해석 (교수님 12/08 피드백: 복습 카드 예문에 해석 추가).
--   words.example_ko            예문의 한국어 해석. data/example_ko.csv 를 export_sql.py 가 넣는다
--   get_wrong_words()           응답에 example_ko 추가
--   get_review_cards(p_limit)   카드에 example_ko 추가
-- 퍼즐 풀이 중 힌트(get_puzzle)에는 넣지 않는다. 해석이 있으면 답을 알기 쉽다.
-- 두 함수는 example_ko 말고는 전과 같다. create or replace 라 실행 권한도 그대로 남는다.

alter table public.words add column example_ko text;
comment on column public.words.example_ko is '예문(example)의 한국어 해석. 없으면 null';

create or replace function public.get_wrong_words()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'word_id', w.id, 'word', w.word, 'level', w.level, 'pos', w.pos,
           'meaning_ko', w.meaning_ko, 'definition_en', w.definition_en,
           'example', w.example, 'example_blank', w.example_blank, 'example_ko', w.example_ko,
           'wrong_count', ww.wrong_count, 'box', ww.box, 'mastered', ww.mastered,
           'next_review_at', ww.next_review_at, 'due', not ww.mastered and ww.next_review_at <= now(),
           'last_wrong_at', ww.last_wrong_at)
         order by (not ww.mastered and ww.next_review_at <= now()) desc, ww.mastered,
                  ww.next_review_at, ww.last_wrong_at desc), '[]'::jsonb)
  from public.wrong_words ww
  join public.words w on w.id = ww.word_id
  where ww.user_id = auth.uid();
$$;

create or replace function public.get_review_cards(p_limit integer default 20)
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
                'example', w.example, 'example_blank', w.example_blank, 'example_ko', w.example_ko,
                'box', c.box, 'wrong_count', c.wrong_count, 'next_review_at', c.next_review_at)
                order by c.next_review_at, c.last_wrong_at), '[]'::jsonb)
                from (select * from public.wrong_words
                       where user_id = v_user and not mastered and next_review_at <= now()
                       order by next_review_at, last_wrong_at
                       limit v_limit) c
                join public.words w on w.id = c.word_id));
end;
$$;
