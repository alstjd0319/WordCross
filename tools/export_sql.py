"""검수한 단어와 퍼즐을 Supabase 입력용 SQL 로 바꾼다 → supabase/seed.sql

    python3 tools/export_sql.py                 # 검수 완료(reviewed=true) 퍼즐만
    python3 tools/export_sql.py --all           # 검수 전 퍼즐도 넣되 앱에는 숨김 (published=false)
    python3 tools/export_sql.py --dev --out /tmp/dev_seed.sql   # 개발용: 검수 전 퍼즐도 앱에 공개
    python3 tools/export_sql.py --all-words ...  # 퍼즐에 안 쓴 단어까지 words 테이블에 전부

 * --dev 로 넣은 검수 전 퍼즐은 기본 실행(검수 완료만)을 다시 하면 숨겨진다 (published=false).

 * 퍼즐에 쓰인 단어만 words 에 넣는다 (word 기준 upsert).
 * 퍼즐은 id 기준 upsert, puzzle_words 는 파일과 달라진 칸만 지우고 새 칸만 넣는다
   (그대로인 칸의 풀이 기록은 남는다). 같은 파일을 여러 번 실행해도 안전하다.
 * 로컬: supabase db reset 때 seed.sql 이 자동 실행된다.
   실제 프로젝트: supabase db push 후 SQL Editor 나 psql 로 seed.sql 을 실행한다.
"""
from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# ETS 교재 단어를 합친 파일(merge_ets.py, 커밋 안 함)이 있으면 그것을 쓴다.
WORDS_CSV = next(p for p in (ROOT / "data" / "words_ets.csv", ROOT / "data" / "words.csv") if p.exists())
EXAMPLE_KO_CSV = ROOT / "data" / "example_ko.csv"
PUZZLE_DIR = ROOT / "data" / "puzzles"
TEMPLATE_DIR = ROOT / "data" / "templates"
OUT = ROOT / "supabase" / "seed.sql"

WORD_COLS = ["word", "type", "level", "pos", "meaning_ko", "definition_en",
             "example", "example_blank", "example_ref", "example_ko", "source", "reviewed"]


def load_example_ko(meta: dict[str, dict]) -> None:
    """data/example_ko.csv 의 예문 해석을 단어에 붙인다.

    적힌 영어 예문이 지금 예문과 다르면(예문을 나중에 고침) 틀린 해석이므로 쓰지 않는다.
    """
    with open(EXAMPLE_KO_CSV, newline="", encoding="utf-8") as f:
        ko = {r["word"]: r for r in csv.DictReader(f)}
    for word, r in meta.items():
        k = ko.get(word)
        r["example_ko"] = k["example_ko"].strip() if k and r["example"] and k["example"] == r["example"] else ""
        r["stale_ko"] = bool(k and k["example"] != r["example"])


def q(v) -> str:
    if v is None or v == "":
        return "null"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    return "'" + str(v).replace("'", "''") + "'"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--all", action="store_true", help="검수 전 퍼즐도 포함 (공개하지 않음)")
    ap.add_argument("--dev", action="store_true",
                    help="개발용: 검수 전 퍼즐도 포함하고 앱에 공개 (앱 화면 개발·시험용)")
    ap.add_argument("--all-words", action="store_true",
                    help="퍼즐에 안 쓴 단어까지 단어 데이터 전체를 words 테이블에 넣기")
    ap.add_argument("--out", type=Path, default=OUT, help=f"저장할 파일 (기본 {OUT.relative_to(ROOT)})")
    args = ap.parse_args()
    if args.dev:
        args.all = True

    with open(WORDS_CSV, newline="", encoding="utf-8") as f:
        meta = {r["word"]: r for r in csv.DictReader(f)}
    load_example_ko(meta)
    puzzles = [json.loads(p.read_text(encoding="utf-8")) for p in sorted(PUZZLE_DIR.glob("*.json"))]
    puzzles = [p for p in puzzles if args.all or p["reviewed"]]
    used = sorted({w["word"] for p in puzzles for w in p["words"]})
    # 검수를 마친 퍼즐에 들어 있는 단어는 사람이 힌트까지 풀어 봤으므로 검수 완료로 넣는다 (기획서 7장).
    approved_words = {w["word"] for p in puzzles if p["reviewed"] for w in p["words"]}
    if args.all_words:
        used = sorted(set(used) | {w for w in meta if 3 <= len(w) <= 15 and w.isalpha()})
    missing = [w for w in used if w not in meta]
    if missing:
        raise SystemExit(f"words.csv 에 없는 단어: {missing}")

    out = ["-- tools/export_sql.py 가 만든 파일입니다. 직접 고치지 마세요.",
           "-- 단어: TSL·BSL·NGSL (CC BY-SA 4.0), Wiktionary (CC BY-SA), 예문: Tatoeba (CC BY 2.0 FR)",
           "begin;", ""]
    if used:
        out.append(f"insert into public.words ({', '.join(WORD_COLS)}) values")
        vals = []
        for w in used:
            r = meta[w]
            vals.append("  (" + ", ".join(
                q(r["reviewed"] == "true" or w in approved_words) if c == "reviewed" else q(r[c])
                for c in WORD_COLS) + ")")
        out.append(",\n".join(vals))
        out.append("on conflict (word) do update set " + ", ".join(
            f"{c} = excluded.{c}" for c in WORD_COLS if c != "word") + ";")
        out.append("")

    for p in puzzles:
        t = json.loads((TEMPLATE_DIR / f"{p['template']}.json").read_text(encoding="utf-8"))
        blocks = [[r, c] for r, row in enumerate(t["grid"]) for c, ch in enumerate(row) if ch == "#"]
        out.append(
            "insert into public.puzzles (id, level, rows, cols, template, blocks, word_count, reviewed, published) "
            f"values ({q(p['id'])}, {q(p['level'])}, {p['size'][0]}, {p['size'][1]}, {q(p['template'])}, "
            f"{q(json.dumps(blocks))}::jsonb, {len(p['words'])}, {q(p['reviewed'])}, {q(p['reviewed'] or args.dev)})\n"
            "on conflict (id) do update set level = excluded.level, rows = excluded.rows, cols = excluded.cols, "
            "template = excluded.template, blocks = excluded.blocks, word_count = excluded.word_count, "
            "reviewed = excluded.reviewed, published = excluded.published;")
        # puzzle_words 를 통째로 지우면 attempt_words 가 cascade 로 같이 지워져 풀이 기록이 사라진다.
        # 파일과 달라진 칸만 지우고, 없는 칸만 넣는다.
        values = ",\n".join(
            f"  ({w['no']}, {q(w['dir'])}, {w['row']}, {w['col']}, {len(w['word'])}, {q(w['word'])})"
            for w in p["words"])
        cte = (f"with f (no, dir, row, col, length, word) as (values\n{values})\n"
               "select f.no, f.dir::public.direction as dir, f.row, f.col, f.length, w.id as word_id "
               "from f join public.words w on w.word = f.word")
        out.append(f"delete from public.puzzle_words pw where pw.puzzle_id = {q(p['id'])} and not exists (\n"
                   f"  select 1 from ({cte}) n\n"
                   "  where (n.no, n.dir, n.row, n.col, n.length, n.word_id) = (pw.no, pw.dir, pw.row, pw.col, pw.length, pw.word_id));")
        out.append("insert into public.puzzle_words (puzzle_id, no, dir, row, col, length, word_id)\n"
                   f"select {q(p['id'])}, n.* from ({cte}) n\n"
                   "on conflict do nothing;")
        out.append("")
    if not args.dev:
        # 개발용으로 공개했던 검수 전 퍼즐을 다시 숨긴다.
        out.append("update public.puzzles set published = false where not reviewed;")
    out.append("commit;")
    args.out.write_text("\n".join(out) + "\n", encoding="utf-8")
    shown = args.out.relative_to(ROOT) if args.out.is_relative_to(ROOT) else args.out
    print(f"검수 완료 퍼즐의 단어 {len(approved_words)}개를 reviewed=true 로")
    no_ko = [w for w in used if meta[w]["example"] and not meta[w]["example_ko"]]
    stale = [w for w in no_ko if meta[w]["stale_ko"]]
    if not args.all_words:
        print(f"예문 해석 {sum(bool(meta[w]['example_ko']) for w in used)}개, 해석 없는 예문 {len(no_ko)}개 {no_ko[:10]}")
    if stale:
        print(f"예문이 바뀌어 쓰지 않은 해석 {len(stale)}개: {stale[:10]} → data/example_ko.csv 를 고치세요")
    print(f"저장: {shown} (퍼즐 {len(puzzles)}개, 단어 {len(used)}개, 공개 {'전체(개발용)' if args.dev else '검수 완료만'})")


if __name__ == "__main__":
    main()
