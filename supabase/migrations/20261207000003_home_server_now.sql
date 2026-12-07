-- 홈 화면 응답에도 서버 시각(server_now)을 넣는다.
--   get_my_records · get_today_puzzle 응답에 server_now 를 덧붙인다 (기존 값은 그대로).
--   앱을 켜면 홈이 이 둘을 먼저 부르므로, 퍼즐을 열기 전에도 기기 시계 대신 서버 시각으로
--   "오늘·n일 전", 목록 "푸는 중"(시작 후 24시간) 등을 계산할 수 있다 (#32 요청).
--   get_wrong_words 는 응답이 배열이라 넣지 않는다 (형태를 바꾸면 지금 앱이 깨짐). 홈을 먼저 부르므로 그 값을 쓴다.
-- 원래 함수는 *_core 로 이름만 바꾸고, 같은 이름의 바깥 함수가 값을 덧붙인다 (#31 과 같은 방식).

alter function public.get_my_records() rename to get_my_records_core;
alter function public.get_today_puzzle() rename to get_today_puzzle_core;
revoke execute on function public.get_my_records_core() from public, anon, authenticated;
revoke execute on function public.get_today_puzzle_core() from public, anon, authenticated;

create function public.get_my_records()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select public.get_my_records_core() || jsonb_build_object('server_now', now());
$$;

create function public.get_today_puzzle()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select public.get_today_puzzle_core() || jsonb_build_object('server_now', now());
$$;

revoke execute on function public.get_my_records() from public, anon;
revoke execute on function public.get_today_puzzle() from public, anon;
grant execute on function public.get_my_records() to authenticated;
grant execute on function public.get_today_puzzle() to authenticated;
