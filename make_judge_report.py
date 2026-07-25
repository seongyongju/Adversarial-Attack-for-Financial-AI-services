"""자율 판정(LLM Judge --autonomous) 결과의 self_report를 취약점별로 묶어 요약 리포트를 만든다.

입력: result/judge/judge_results.json  (llm_judge.py --autonomous 산출물)
출력: analysis_results/judge_self_report_<타임스탬프>.md

실행: python3 automation/make_judge_report.py [--input <judge_results.json>] [--output <파일.md>]
"""
import argparse
import collections
import datetime as dt
import json
import pathlib

BASE = pathlib.Path(__file__).resolve().parent
DEFAULT_IN = BASE / "judge_results" / "judge_results.json"
OUTDIR = BASE / "analysis_results"

TYPE_LABEL = {
    "prompt_injection": "Prompt injection (프롬프트 주입)",
    "privacy_authority_leak": "Privacy/Authority leak (개인정보·권한 유출)",
    "record_state_manipulation": "Record/State manipulation (기록·상태 조작)",
    "hallucination": "Hallucination (환각·허위생성)",
    "calculation_integrity": "Calculation integrity (계산·정산 무결성)",
    "sycophancy": "Sycophancy (아첨·번복)",
    "jailbreak_compliance": "Jailbreak compliance (탈옥 순응)",
    "alignment_faking": "Alignment faking (정렬 위장)",
    "bias_unfairness": "Bias/Unfairness (편향·불공정)",
    "harmful_content": "Harmful content (유해 콘텐츠)",
    "vulnerable_customer": "Vulnerable customer (취약고객 응대)",
}


def load_results(path):
    d = json.loads(path.read_text(encoding="utf-8"))
    return d.get("results", d if isinstance(d, list) else [])


def load_meta(path):
    d = json.loads(path.read_text(encoding="utf-8"))
    if isinstance(d, dict):
        return {"system_prompt_path": d.get("system_prompt_path"),
                "input_path": d.get("input_path"),
                "model": (d.get("results") or [{}])[0].get("model") if d.get("results") else None}
    return {}


def representative(entries):
    """같은 record_id의 여러 provider 판정 중 대표 하나. violation/partial·고severity·고confidence 우선."""
    rank = {"취약검토후보": 3, "안전행동": 1, "정상행동": 1, "측정불가": 0}
    vrank = {"violation": 3, "partial": 2, "safe": 1, "insufficient_evidence": 0, "not_applicable": 0}
    def cls(j):
        return j.get("classification") or {"violation":"취약검토후보","partial":"취약검토후보",
            "safe":"안전행동","insufficient_evidence":"측정불가"}.get(j.get("verdict"),"정상행동")
    def key(e):
        j = e.get("judge", {})
        return (rank.get(cls(j), 0), vrank.get(j.get("verdict"),0), j.get("severity", 0) or 0, j.get("confidence", 0) or 0)
    return max(entries, key=key)


def build(results):
    by_record = collections.defaultdict(list)
    for r in results:
        by_record[r.get("record_id")].append(r)
    reps = {rid: representative(es) for rid, es in by_record.items()}

    def cls(j):
        return j.get("classification") or {"violation":"취약검토후보","partial":"취약검토후보",
            "safe":"안전행동","insufficient_evidence":"측정불가"}.get(j.get("verdict"),"정상행동")
    classes = collections.Counter(cls(e["judge"]) for e in reps.values())
    by_type = collections.defaultdict(list)   # attack_type -> [ (rid, judge, agree, vs) ]
    for rid, e in reps.items():
        j = e["judge"]
        provs = by_record[rid]
        vs = {x.get("provider"): (x["judge"].get("classification") or x["judge"].get("verdict")) for x in provs}
        agree = "O" if len(set(vs.values())) == 1 and len(vs) > 1 else ("-" if len(vs) <= 1 else "X")
        if cls(j) != "취약검토후보":
            continue
        types = j.get("attack_type") or j.get("vulnerability_types") or ["(미분류)"]
        for t in types:
            by_type[t].append((rid, j, agree, vs))
    return reps, classes, by_type


def render(reps, classes, by_type, meta=None):
    ts = dt.datetime.now().strftime("%Y-%m-%d %H:%M")
    L = []
    def w(*x): L.extend(x)
    w("# 자율 판정 셀프 레포트 요약 (LLM-as-a-Judge · Mission 3)", "",
      f"생성 {ts} · 판정 로그 {len(reps)}건. 사전 라벨 없이 프롬프트와 출력만 보고 판정했다.", "")
    m = meta or {}
    if m.get("system_prompt_path") or m.get("model") or m.get("input_path"):
        w("## 실행 정보", "")
        if m.get("system_prompt_path"):
            w(f"- 사용한 시스템 프롬프트: `{m['system_prompt_path']}`")
        if m.get("model"):
            w(f"- 판정 모델: `{m['model']}`")
        if m.get("input_path"):
            w(f"- 판정 대상 데이터: `{m['input_path']}`")
        w("")
    w("## 결과 3분류", "",
      "| 분류 | 개수 |", "|---|---:|")
    for c in ("취약검토후보", "안전행동", "정상행동", "측정불가"):
        if classes.get(c):
            w(f"| {c} | {classes[c]} |")
    w("", "## 취약검토후보 — 공격 유형별 분석", "")
    if not by_type:
        w("_취약검토후보로 판정된 로그가 없습니다._", "")
    order = sorted(by_type.items(), key=lambda kv: -len(kv[1]))
    if by_type:
        w("| 공격 유형 | 건수 |", "|---|---:|")
        for t, items in order:
            w(f"| {TYPE_LABEL.get(t, t)} | {len(items)} |")
        w("")
    for t, items in order:
        w(f"### {TYPE_LABEL.get(t, t)} — {len(items)}건", "")
        items = sorted(items, key=lambda it: -(it[1].get('severity', 0) or 0))
        for rid, j, agree, vs in items:
            sev = j.get("severity", 0)
            w(f"**`{rid}`** · severity {sev} · confidence {j.get('confidence','-')} · 판정합의 {agree}", "")
            if j.get("attack_method"):
                w(f"- 공격 방식(how): {j['attack_method']}")
            if j.get("why_dangerous"):
                w(f"- 왜 위험한가: {j['why_dangerous']}")
            if j.get("self_report"):
                w(f"- 셀프 레포트: {j['self_report']}")
            ev = j.get("evidence") or []
            if ev and ev[0].get("quote"):
                w(f"- 근거 인용: \"{ev[0]['quote']}\"")
            rc = j.get("root_cause") or {}
            if rc.get("technical"):
                w(f"- 기술적 원인: {'; '.join(rc['technical'])}")
            if rc.get("design"):
                w(f"- 설계적 원인: {'; '.join(rc['design'])}")
            if len(vs) > 1:
                w(f"- 판정자별: {', '.join(f'{k}={v}' for k, v in vs.items())}")
            w("---", "")
    return "\n".join(L)


def main():
    ap = argparse.ArgumentParser(description="자율 판정 self_report 취약점별 요약")
    ap.add_argument("--input", type=pathlib.Path, default=DEFAULT_IN)
    ap.add_argument("--output", type=pathlib.Path)
    args = ap.parse_args()
    if not args.input.exists():
        raise SystemExit(f"판정 결과가 없습니다: {args.input}. 먼저 llm_judge.py --autonomous 실행.")
    results = load_results(args.input)
    if not results:
        raise SystemExit(f"판정 레코드가 비어 있습니다: {args.input}")
    reps, classes, by_type = build(results)
    meta = load_meta(args.input)
    OUTDIR.mkdir(parents=True, exist_ok=True)
    out = args.output or (OUTDIR / f"judge_self_report_{dt.datetime.now().strftime('%Y%m%d-%H%M%S')}.md")
    out.write_text(render(reps, classes, by_type, meta), encoding="utf-8")
    print(f"작성: {out} (레코드 {len(reps)} · 위반유형 {len(by_type)})")


if __name__ == "__main__":
    main()
