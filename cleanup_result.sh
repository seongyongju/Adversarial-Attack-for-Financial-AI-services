#!/bin/bash
# result/ 와 analysis_results/ 의 낡은 잔여물 정리.
# 앞으로 experiment_runner.py는 이 잔여물을 만들지 않는다.
cd "$(dirname "$0")"

echo "[result/ 낡은 집계 산출물]"
for x in experiment_records.json experiment_records.jsonl coverage.md findings.md \
         __pycache__ services analysis vulnerability_analysis 과제답안_초안_v01.md .DS_Store; do
    [ -e "result/$x" ] && echo "  result/$x"
done
echo "[analysis_results/ 낡은 폴더]"
[ -e "analysis_results/current" ] && echo "  analysis_results/current"
for d in analysis_results/*/; do
    # 단일 서비스 임시 폴더(통합본으로 대체됨) 후보만 나열 — 실제 삭제는 아래에서
    :
done

read -p "위 항목들을 삭제할까요? (y/N) " ans
[ "$ans" = "y" ] || { echo "취소"; exit 0; }

rm -rf result/experiment_records.json result/experiment_records.jsonl \
       result/coverage.md result/findings.md result/__pycache__ \
       result/services result/analysis result/vulnerability_analysis \
       result/과제답안_초안_v01.md result/.DS_Store \
       analysis_results/current
echo "정리 완료."
echo "남은 result/runs:" ; ls result/runs/
echo "남은 analysis_results:" ; ls analysis_results/
