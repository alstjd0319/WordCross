# supabase — 백엔드

담당: 김민성

## 시작하기

저장소 최상위 폴더에서 실행합니다. `config.toml` 과 `migrations/` 는 이미 들어 있습니다.

```
supabase link --project-ref 프로젝트ID
supabase db push              # migrations/ 를 실제 프로젝트에 반영
```

로컬에서 돌려 보기 (Docker 필요): `supabase start` → `supabase db reset` (migration 적용)

## 로그인 설정 (실제 프로젝트 대시보드)

`config.toml` 은 로컬용입니다. 호스팅 프로젝트는 대시보드 **Authentication** 에서 아래처럼 맞춥니다.

| 위치 | 값 |
|---|---|
| Sign In / Providers → Email | 켜기, Confirm email 켜기 |
| Sign In / Providers → Anonymous | 끄기 |
| Passwords | 최소 8자, 영문+숫자 |
| URL Configuration → Redirect URLs | `com.wordcross.wordcross://login-callback` 추가 (앱 딥링크) |

- 가입할 때 `options.data.nickname` 을 넘기면 `profiles.nickname` 에 들어갑니다 (트리거 `handle_new_user`).
- 앱에는 URL과 anon 키만 넣습니다. service_role 키는 `tools/` 에서만 씁니다.

## 테이블

| 테이블 | 내용 | 앱에서 |
|---|---|---|
| `profiles` | 닉네임, 알림 켜기·시간 | 본인 행 읽기·수정 |
| `words` | 단어(정답), 난이도, 뜻, 정의, 예문 | **직접 읽기 불가** |
| `puzzles` | 퍼즐 크기, 틀, 검은 칸, 공개 여부 | 공개된 퍼즐 목록 읽기 |
| `puzzle_words` | 퍼즐 속 단어 번호·방향·위치·길이 | **직접 읽기 불가** |
| `attempts` | 풀이 기록, 점수 | 본인 행 읽기 (만들기·고치기는 RPC로만) |
| `attempt_words` | 단어별 시도 횟수, 글자 힌트, 정답 공개 | 본인 기록 읽기 |
| `wrong_words` | 오답 횟수, 복습 상자(1·2), 다음 복습일, 숙달 | 본인 행 읽기·삭제 (넣기는 제출 때 자동, 상자·숙달은 `review_word` 로만) |
| `review_logs` | 복습 카드 결과 (알았음·몰랐음, 상자 이동) | 본인 행 읽기 (쓰기는 `review_word`) |

풀이 기록·점수·오답 노트 추가·복습 상자 이동은 앱이 직접 쓰지 못하고 아래 RPC(security definer)만 씁니다.

## RPC (앱에서 `supabase.rpc(...)`)

모두 로그인한 사용자만 부를 수 있습니다 (비로그인은 401).

| 함수 | 내용 |
|---|---|
| `get_puzzle(p_puzzle_id)` | 퍼즐 틀과 힌트. 정답 철자는 보내지 않음. 진행 중 기록이 있으면 비공개로 바뀐 퍼즐도 받음 |
| `start_attempt(p_puzzle_id)` | 풀이 시작. 같은 퍼즐의 진행 중 기록이 있으면 그것을 돌려줌(이어 풀기) |
| `check_word(p_attempt_id, p_clue_id, p_guess, p_request_id?)` | "확인" 버튼: 단어 하나 채점 |
| `finish_attempt(p_attempt_id)` | "제출" 버튼: 퍼즐 끝내기. 빈칸이 있어도 됨. 틀린 단어를 오답 노트에 넣음 |
| `reveal_letter(p_attempt_id, p_clue_id, p_index?, p_request_id?)` | "글자 힌트": 칸 하나의 글자 (단어당 2회, 1회당 −20점) |
| `reveal_word(p_attempt_id, p_clue_id, p_request_id?)` | "정답 공개": 철자 (그 단어 0점) |
| `get_wrong_words()` | 오답 노트 목록 (철자·뜻·정의·예문·복습 상태) |
| `get_today_puzzle()` | 오늘의 퍼즐 (초급·중급, 날짜마다 하나) 과 내 상태 |
| `get_my_records()` | 퍼즐별 최고 점수·풀이 수, 최근 기록 5개, 연속 학습 일수 |
| `get_review_cards(p_limit?)` | 오늘 복습할 카드 (복습 날짜가 된 오답 노트 단어, 기본 20개) |
| `review_word(p_word_id, p_known, p_request_id?)` | 복습 카드 "알았음"(true) / "몰랐음"(false): Leitner 상자 이동 |
| `get_my_stats()` | 마이페이지 통계: 풀이 수·정답률·누적 시간·난이도별 현황·오답 노트·복습 횟수 |
| `delete_my_account()` | 계정 삭제. 관련 데이터도 함께 지워짐 |

`get_puzzle` 반환 예:

```json
{"id": "mid-001", "level": "intermediate", "rows": 13, "cols": 13, "template": "uk-13-01",
 "blocks": [[0, 4], [1, 1]],
 "clues": [{"id": 17, "no": 1, "dir": "across", "row": 0, "col": 0, "length": 4,
            "meaning_ko": "일정", "definition_en": "...", "example_blank": "Check the _____."}]}
```

### 풀이 흐름 (앱에서)

1. 퍼즐 화면을 열 때 `get_puzzle` 과 `start_attempt` 를 함께 부른다.
   `start_attempt` 의 `words[]` 로 이미 맞힌 단어(`solved`, `answer`)와 남은 시도(`tries_left`),
   받은 글자 힌트(`hint_letters`)를 격자에 채운다 (이어 풀기).
2. 단어 칸을 다 채우고 "확인" → `check_word(attempt_id, clue_id, guess, request_id)`.
   `clue_id` = `get_puzzle` 의 `clues[].id`. `request_id` 는 확인 한 번마다 새 UUID (네트워크가 끊겨 다시 보내도 한 번만 처리됨).
   막히면 "글자 힌트" → `reveal_letter`, "정답 공개" → `reveal_word` (둘 다 `request_id` 를 붙이면 재전송 안전).
3. "제출" → 못 맞힌 단어가 있으면 "아직 n단어 남았어요. 제출할까요?" 확인 창 → `finish_attempt(attempt_id)` → 결과 화면.
   기준은 빈칸이 아니라 **맞힌 것으로 확정되지 않은 단어**다. 칸을 다 채웠어도 "확인"을 누르지 않았거나 틀린 단어는 0점이고
   제출은 되돌릴 수 없어서, 확인을 깜빡한 단어도 알려 준다 (n = 못 맞힌 단어 수).

### 실시간 점수·서버 시각 (풀이 중 응답 공통)

`start_attempt` · `check_word` · `reveal_letter` · `reveal_word` 응답에는 아래 값이 함께 온다.

```json
{"total_score": 270, "max_score": 1900, "solved_count": 3, "word_count": 19,
 "server_now": "2026-12-07T05:10:12Z", "elapsed_sec": 412}
```

- `total_score`: 지금까지 점수 (맞힌 단어 점수 합). 응답마다 새로 계산하므로 화면 점수를 이 값으로 바꾸면 됨
- `solved_count` / `word_count`: 맞힌 단어 수(공개 제외) / 전체 단어 수 → 진행 게이지
- `server_now`, `elapsed_sec`: 서버 기준 지금 시각과 시작 후 지난 초. 기기 시계가 틀려도 풀이 시계를 맞출 수 있음
  (이어 풀기 포함). 예: 화면 시계 = `elapsed_sec` + 응답을 받은 뒤 흐른 시간
- 같은 `p_request_id` 로 다시 보내 이전 결과를 받을 때도 이 값들은 그때 새로 계산됨
- 홈의 `get_my_records` · `get_today_puzzle` 응답에도 `server_now` 가 온다. 앱을 켜자마자(퍼즐을 열기 전에도) 서버 시각을 맞출 수 있음.
  `get_wrong_words` 는 응답이 배열이라 넣지 않음 (홈을 먼저 부르므로 그 값을 쓰면 됨)

### `start_attempt` 반환

```json
{"attempt_id": 12, "puzzle_id": "beg-001", "started_at": "2026-11-23T06:00:54Z", "resumed": false,
 "words": [{"clue_id": 33, "no": 1, "dir": "across", "solved": false, "revealed": false,
            "tries": 0, "tries_left": 5, "letter_hints": 1, "score": 0, "answer": null,
            "hint_letters": [{"index": 2, "letter": "T"}]}]}
```

### `check_word` 반환

```json
{"correct": true, "solved": true, "revealed": false, "tries": 3, "tries_left": 2,
 "score": 80, "answer": "NOTE", "counted": true}
```

- `answer` 는 맞혔을 때만 들어 있음 (틀리면 맞은 글자 위치도 알려 주지 않음)
- `counted: false` = 시도 횟수에 안 들어감: 바로 앞과 같은 오답을 다시 냈거나, 이미 맞힌 단어
- 대소문자는 구분하지 않음

### `reveal_letter` 반환 (글자 힌트)

```json
{"index": 2, "row": 0, "col": 2, "letter": "T", "letter_hints": 1, "hints_left": 1,
 "tries_left": 5, "counted": true}
```

- `p_index`(단어 안 위치, 0부터)를 주면 그 칸, 없으면 **사용자가 아직 모르는 첫 칸**을 준다.
  아는 칸 = 이 단어에서 이미 받은 글자 + 교차하는 단어가 맞힘·공개됐거나 그 단어의 글자 힌트로 본 칸.
  앱이 지금 칸(커서)을 보내면 그 칸을 열어 줄 수 있다.
- 감점(−20)은 그 단어를 맞혔을 때 점수에 반영된다 (`word_score`). 맞히지 못하면 어차피 0점.
- 5번 다 틀린 단어는 글자 힌트를 못 쓰고 정답 공개만 된다.

### `reveal_word` 반환 (정답 공개)

```json
{"solved": false, "revealed": true, "answer": "NOTE", "score": 0, "tries": 2, "tries_left": 3,
 "letter_hints": 0, "counted": true}
```

- 공개한 단어는 0점, 맞힌 것으로 치지 않음(정답률 제외), 제출 때 오답 노트로.
- 이미 맞혔거나 공개한 단어는 `counted: false` 로 상태만 돌려줌. 5번 다 틀린 뒤에도 쓸 수 있음.

### `finish_attempt` 반환

```json
{"attempt_id": 12, "puzzle_id": "beg-001", "score": 1580, "max_score": 1900,
 "correct": 17, "total": 19, "accuracy": 0.895, "duration_sec": 412,
 "finished_at": "2026-11-30T07:12:03Z", "wrong_added": 3,
 "words": [{"clue_id": 33, "no": 1, "dir": "across", "word": "NOTE", "meaning_ko": "...",
            "solved": true, "revealed": false, "tries": 1, "letter_hints": 0, "score": 100,
            "to_wrong_note": false}]}
```

- 결과 화면용이라 `words[]` 에 **모든 단어의 정답 철자**가 들어 있음
- 이미 제출한 기록에 다시 부르면 같은 결과를 돌려줌 (지난 결과 화면 다시 보기에도 씀)
- 제출하는 순간 오답 노트를 채운다: `to_wrong_note` = 한 번이라도 틀렸거나, 공개했거나, 못 푼 단어.
  새 단어는 1번 상자(1일 뒤 복습), 이미 있던 단어는 오답 횟수 +1·1번 상자·숙달 해제.
  24시간 방치해 포기된 기록은 넣지 않음 (제출도 `attempt_closed`)

### `get_wrong_words` 반환 (오답 노트)

```json
[{"word_id": 812, "word": "BAGGAGE", "level": "beginner", "pos": "noun", "meaning_ko": "수하물",
  "definition_en": "...", "example": "...", "example_blank": "...", "example_ko": "...",
  "wrong_count": 2, "box": 1, "mastered": false, "next_review_at": "2026-12-01T07:12:03Z",
  "due": false, "last_wrong_at": "2026-11-30T07:12:03Z"}]
```

- `words` 테이블을 앱이 못 읽어서 철자·힌트를 여기서 함께 준다 (틀린 단어라 철자를 보여 줘도 됨)
- 정렬: 복습할 날이 된 것(`due`) → 다음 복습일 → 최근에 틀린 순. 숙달한 단어도 들어 있음
- 오답 노트에서 지우기: `supabase.from('wrong_words').delete().eq('word_id', id)` (본인 행만)
- 복습 카드("알았음" → 상자 이동·숙달)는 5주차 RPC

### `get_today_puzzle` 반환

```json
{"date": "2026-11-30", "puzzle": {"id": "mid-004", "level": "intermediate", "rows": 13, "cols": 13,
 "word_count": 28}, "status": "new", "best_score": null, "attempt_id": null}
```

- 공개된 초급·중급 퍼즐을 초급·중급이 번갈아 나오게 줄 세우고 날짜(한국 시간)마다 다음 것. 모두에게 같음
- `status`: `new` / `in_progress`(풀던 중, `attempt_id` 있음) / `finished`(끝낸 적 있음, `best_score`)
- 공개 퍼즐이 없으면 `puzzle: null`

### `get_my_records` 반환

```json
{"streak_days": 3, "played_today": true,
 "puzzles": [{"puzzle_id": "beg-001", "plays": 2, "best_score": 1780, "max_score": 1900,
              "last_finished_at": "...", "in_progress": false}],
 "recent": [{"attempt_id": 12, "puzzle_id": "beg-001", "level": "beginner", "score": 1580,
             "max_score": 1900, "correct": 17, "total": 19, "accuracy": 0.895,
             "duration_sec": 412, "finished_at": "..."}]}
```

- `puzzles[]` 는 퍼즐 목록 카드의 최고 점수·"풀던 중" 표시용 (한 번도 안 연 퍼즐은 없음)
- `recent[]` 는 최근 끝낸 5개. 눌러서 결과를 다시 보려면 `finish_attempt(attempt_id)`
- `streak_days`: 퍼즐을 하나 이상 끝낸 날이 이어진 일수(한국 시간). 오늘 아직 안 풀었어도 어제까지 이어졌으면 유지

### `get_review_cards` 반환 (복습 카드)

```json
{"due_count": 7, "next_review_at": "2026-12-08T11:00:00+00:00",
 "cards": [{"word_id": 31, "word": "BUDGET", "level": "beginner", "pos": "n",
            "meaning_ko": "예산", "definition_en": "a plan for spending money",
            "example": "We are over budget.", "example_blank": "We are over _____.",
            "example_ko": "예산을 넘었어요.",
            "box": 1, "wrong_count": 2, "next_review_at": "..."}]}
```

- `example_ko`: 예문의 한국어 해석. 아직 없는 단어는 `null`. 퍼즐 힌트(`get_puzzle`)에는 보내지 않음
- `cards[]`: 복습 날짜가 된(숙달 아닌) 단어를 오래 기다린 순으로, `p_limit` 개(1~100, 기본 20)
- `due_count`: 지금 복습할 단어 전체 수 (홈의 "복습할 단어 n개"에도 쓸 수 있음)
- `next_review_at`: 아직 날짜가 안 된 단어 중 가장 이른 복습 시각. 복습 알림 예약용 (없으면 `null`)

### `review_word` 반환 (복습 결과)

```json
{"word_id": 31, "known": true, "counted": true, "box": 2, "mastered": false,
 "next_review_at": "...", "due_left": 6}
```

| 지금 상자 | "알았음" | "몰랐음" |
|---|---|---|
| 1번 | 2번 상자, 3일 뒤 | 1번 상자, 1일 뒤 |
| 2번 | 숙달 (복습·알림 대상에서 빠짐) | 1번 상자, 1일 뒤 |

- 복습 날짜 전 단어에 "알았음"은 상자를 옮기지 않음 (`counted: false`). 미리 눌러 숙달되는 것을 막음
- 숙달한 단어도 퍼즐에서 다시 틀리면 제출 때 1번 상자로 돌아감 (`finish_attempt`)
- `p_request_id` 를 붙이면 같은 요청을 다시 보내도 한 번만 처리
- `due_left`: 이 결과 뒤 남은 복습 카드 수

### `get_my_stats` 반환 (마이페이지 통계)

```json
{"plays": 12, "puzzles_cleared": 8, "words_total": 214, "words_correct": 180, "accuracy": 0.841,
 "total_time_sec": 5230, "best_score": 1880,
 "levels": [{"level": "beginner", "puzzles": 12, "cleared": 6, "plays": 9, "accuracy": 0.9, "best_score": 1880},
            {"level": "intermediate", "puzzles": 12, "cleared": 2, "plays": 3, "accuracy": 0.7, "best_score": 1400},
            {"level": "advanced", "puzzles": 12, "cleared": 0, "plays": 0, "accuracy": 0, "best_score": null}],
 "wrong_notes": {"total": 40, "due": 7, "box1": 20, "box2": 12, "mastered": 8},
 "reviews": {"total": 55, "today": 9, "known": 41}}
```

- 끝낸 풀이만 셈 (진행 중·포기 제외). `accuracy` = 맞힌 단어 / 전체 단어 (공개한 단어는 맞힘 아님)
- `levels` 는 초급·중급·고급 3개 항상. `puzzles` 는 공개된 퍼즐 수, `cleared` 는 한 번 이상 끝낸 퍼즐 수
- `reviews.today` 는 한국 시간 기준. 같은 `p_request_id` 로 다시 보낸 요청은 세지 않음

### 오류 (예외 메시지 → 앱 문구 예)

| 메시지 | 언제 | 앱에서 |
|---|---|---|
| `not_authenticated` | 로그인 안 함 | 로그인 화면으로 |
| `puzzle_not_found` | 없는·비공개 퍼즐로 시작 | "퍼즐을 찾을 수 없어요." |
| `attempt_not_found` | 없는 기록이거나 남의 기록 | 퍼즐을 다시 열기 |
| `attempt_closed` | 제출했거나 24시간이 지나 포기 처리됨 | "이미 끝난 퍼즐이에요" 후 다시 시작 |
| `clue_not_in_puzzle` | 다른 퍼즐의 단어 | (앱 버그) |
| `invalid_guess` | 빈칸, 글자 수 다름, 알파벳 아님 (시도 안 셈) | 확인 버튼을 막아 두면 안 생김 |
| `no_tries_left` | 5번 다 틀림 (확인·글자 힌트) | "정답 공개만 할 수 있어요." |
| `word_done` | 맞혔거나 공개한 단어에 글자 힌트 | 버튼을 막아 두면 안 생김 |
| `hint_limit` | 그 단어의 글자 힌트 2회를 다 씀 | "글자 힌트를 다 썼어요." |
| `letter_known` / `invalid_index` | 이미 아는 칸·단어 밖 칸을 골라 글자 힌트 (힌트 안 씀) | 칸을 안 보내면 서버가 고름 |
| `no_hidden_letters` | 모르는 칸이 남지 않음 (힌트 안 씀) | "이미 모든 글자를 알고 있어요." |
| `not_in_wrong_notes` | 오답 노트에 없는 단어(뺐거나 남의 단어)를 복습 | 카드 목록을 다시 받기 |
| `already_mastered` | 이미 숙달한 단어를 복습 | 카드 넘기기 |
| `invalid_answer` | `p_known` 없이 보냄 | (앱 버그) |

### 점수 규칙 (기획서 4장)

- 맞힌 단어 = max(20, 100 − 10 × 틀린 확인 횟수 − 20 × 글자 힌트 횟수), 공개·못 푼 단어 = 0
- 퍼즐 점수 = 단어 점수의 합, 정답률 = 공개 없이 맞힌 단어 ÷ 전체
- 진행 중 기록은 퍼즐당 하나, 시작 후 24시간이 지나면 포기(`abandoned`)로 정리
- 맞힌 단어의 글자 힌트 감점: 2회 쓰고 한 번에 맞히면 60점
- 검사: `bash supabase/tests/run_rls_check.sh` (3주차 정답 확인·점수 35가지, 4주차 힌트·오답 노트·오늘의 퍼즐·기록 48가지)

## 데이터 입력

`python3 tools/export_sql.py` 가 검수한 퍼즐과 그 단어로 `seed.sql` 을 만듭니다 (3주차 퍼즐 등록에 사용).
개발용으로 검수 전 퍼즐 36개(난이도별 12개)를 실제 프로젝트에 공개해 두었습니다 (`export_sql.py --dev`, `tools/README.md` 참고).
로컬은 `supabase db reset` 때 `seed.sql` 이 자동 적용되고, 실제 프로젝트는 SQL Editor 에서 실행합니다.

## 규칙

- DB 변경(테이블, RLS, RPC)은 모두 migration 파일로 남깁니다.
  - 새 변경: `supabase migration new 이름`
  - 대시보드에서 바꾼 내용 가져오기: `supabase db diff -f 이름`
- 바꾼 뒤에는 RLS 검사를 돌립니다 (Docker만 있으면 됨): `bash supabase/tests/run_rls_check.sh`
