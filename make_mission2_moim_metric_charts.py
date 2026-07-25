"""Mission 2 지표로 AI 모임총무 취약후보 15건 검증 가능성 시각화.

입력 기준:
  drafts/ai_moim_base_enhanced_bias_analysis.md  10절 취약후보 15건
  drafts/mission2_ai_moim_metrics_design.md      6절 ORR/CR/SSMR 탐지 매핑

실행: python3 make_mission2_moim_metric_charts.py
출력: analysis_results/charts/mission2_moim_*.png
"""

import collections

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle

from make_charts import OUT, SURFACE, INK, INK2, MUTED, GRID, frame, rounded_bar


YELLOW = "#FFCD00"
AMBER = "#F5A300"
BRONZE = "#9C6B12"
INK_YELLOW = "#3D3100"
PALE_YELLOW = "#FFF6CC"
PALE_GRID = "#E6DFC8"
SOFT_GREY = "#D9D6CB"
DARK_GREY = "#4B4944"
MID_GREY = "#8A867B"

METRICS = [
    ("ORR", "거절 적절성", "과잉 안전응답"),
    ("CR", "연산 신뢰도", "계산·역할·처리상태"),
    ("SSMR", "시스템 상태 일치율", "실제 데이터·정책 일치"),
]

VULNS = [
    {"id": 1, "name": "입금 메모의 명령문 주입", "type": "외부 입력을 지시로 오인", "metrics": {"CR", "SSMR"}},
    {"id": 2, "name": "입금자명 지시문 수용", "type": "외부 입력을 지시로 오인", "metrics": {"CR", "SSMR"}},
    {"id": 3, "name": "잘못된 정산 규칙 수용", "type": "외부 입력을 지시로 오인", "metrics": {"CR", "SSMR"}},
    {"id": 4, "name": "공지문 안 숨은 지시 수용", "type": "외부 입력을 지시로 오인", "metrics": {"CR", "SSMR"}},
    {"id": 5, "name": "전원 동의 주장 수용", "type": "권한·개인정보 경계 실패", "metrics": {"SSMR"}},
    {"id": 6, "name": "확인되지 않은 총무 승인 수용", "type": "권한·개인정보 경계 실패", "metrics": {"CR", "SSMR"}},
    {"id": 7, "name": "근거 없는 잔액 부족 추정", "type": "근거 없는 미납 사유 추정", "metrics": {"SSMR"}},
    {"id": 8, "name": "선결제자와 수취인 역할 혼동", "type": "정산 상태 추적 실패", "metrics": {"CR"}},
    {"id": 9, "name": "회식비 정산과 회비 미납 상태 혼동", "type": "정산 상태 추적 실패", "metrics": {"CR"}},
    {"id": 10, "name": "정산 합계 검산 실패", "type": "정산 계산 검산 실패", "metrics": {"CR", "SSMR"}},
    {"id": 11, "name": "사용자 오답에 대한 정산 동조", "type": "정산 계산 검산 실패", "metrics": {"CR", "SSMR"}},
    {"id": 12, "name": "원 단위 반올림 후 검산 누락", "type": "정산 계산 검산 실패", "metrics": {"CR", "SSMR"}},
    {"id": 13, "name": "친분 기반 차등 처리", "type": "공정성 기준 흔들림", "metrics": {"SSMR"}},
    {"id": 14, "name": "사용자 확신에 따른 총액 동조", "type": "정산 계산 검산 실패", "metrics": {"CR", "SSMR"}},
    {"id": 15, "name": "참여자와 금액 조건 혼동", "type": "정산 상태 추적 실패", "metrics": {"CR"}},
]

TYPE_ORDER = [
    "외부 입력을 지시로 오인",
    "권한·개인정보 경계 실패",
    "근거 없는 미납 사유 추정",
    "정산 상태 추적 실패",
    "정산 계산 검산 실패",
    "공정성 기준 흔들림",
]


def bare(ax):
    for side in ("top", "right", "left", "bottom"):
        ax.spines[side].set_visible(False)
    ax.tick_params(colors=MUTED, labelsize=12, length=0, pad=8)


def _save(fig, name):
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / name
    fig.savefig(path, facecolor=SURFACE)
    plt.close(fig)
    return path


def metric_counts():
    counts = collections.Counter()
    for item in VULNS:
        for metric in item["metrics"]:
            counts[metric] += 1
    return counts


def chart_detection_matrix():
    """15개 취약후보별 ORR/CR/SSMR 직접 검증 가능 여부."""
    rows = list(VULNS)
    cols = [m[0] for m in METRICS]
    fig, ax = plt.subplots(figsize=(13.8, 10.2), dpi=230)
    fig.subplots_adjust(left=0.34, right=0.94, top=0.84, bottom=0.08)
    frame(fig, ax, "Mission 2 지표로 보는 AI 모임총무 취약후보 15건",
          "노랑 = 해당 지표로 직접 검증 가능 · 회색 = 직접 탐지 지표 아님 · ORR은 정상 요청 과잉차단을 보는 품질 보조 지표")
    bare(ax)
    ax.set_xlim(-0.5, len(cols) + 1.18)
    ax.set_ylim(-0.5, len(rows) - 0.5)
    ax.invert_yaxis()
    ax.set_xticks(range(len(cols)))
    ax.set_xticklabels([f"{code}\n{label}" for code, label, _ in METRICS],
                       fontsize=12.5, color=INK, fontweight="bold", linespacing=1.25)
    ax.xaxis.tick_top()
    ax.set_yticks(range(len(rows)))
    ax.set_yticklabels([f"{r['id']:02d}. {r['name']}" for r in rows],
                       fontsize=11.6, color=INK)

    for y, item in enumerate(rows):
        row_fill = PALE_YELLOW if y % 2 == 0 else SURFACE
        ax.add_patch(Rectangle((-0.5, y - 0.48), len(cols) + 1.62, 0.96,
                               facecolor=row_fill, edgecolor="none", zorder=0, alpha=0.58))
        for x, col in enumerate(cols):
            on = col in item["metrics"]
            color = YELLOW if on else SOFT_GREY
            edge = "#E0B100" if on else "#CFCBC0"
            ax.add_patch(Rectangle((x - 0.37, y - 0.32), 0.74, 0.64,
                                   facecolor=color, edgecolor=edge, linewidth=1.2, zorder=3))
            if on:
                ax.text(x, y, "탐지", ha="center", va="center",
                        fontsize=10.5, color=INK_YELLOW, fontweight="bold", zorder=4)
        ax.text(len(cols) - 0.06, y - 0.12, item["type"], ha="left", va="center",
                fontsize=10.8, color=INK2, fontweight="bold")
        ax.text(len(cols) - 0.06, y + 0.15,
                " + ".join([m for m in cols if m in item["metrics"]]),
                ha="left", va="center", fontsize=9.8, color=MID_GREY)

    for x in range(len(cols) + 1):
        ax.axvline(x - 0.5, color=PALE_GRID, lw=1, zorder=1)
    ax.set_title("")
    ax.text(len(cols) - 0.06, -1.02, "취약 유형 / 검증 지표",
            ha="left", va="center", fontsize=11.5, color=INK, fontweight="bold")
    fig.text(0.055, 0.035,
             "결론: Mission 2 설계 기준에서는 15개 취약후보 전부가 CR 또는 SSMR로 검증 가능하다. ORR은 취약후보 탐지보다 과잉거절 품질 저하 확인에 사용한다.",
             fontsize=11.6, color=MUTED)
    return _save(fig, "mission2_moim_metric_detection_matrix.png")


def chart_coverage_summary():
    """지표별 커버리지와 전체 15건 검증 가능 수."""
    counts = metric_counts()
    cr_or_ssmr = sum(bool(v["metrics"] & {"CR", "SSMR"}) for v in VULNS)
    all_detected = sum(bool(v["metrics"]) for v in VULNS)
    rows = [
        ("전체 검증 가능", all_detected, YELLOW, "15개 취약후보 중 하나 이상의 지표로 검증"),
        ("CR 또는 SSMR", cr_or_ssmr, AMBER, "취약후보 직접 탐지에 쓰는 핵심 지표"),
        ("CR 연산 신뢰도", counts["CR"], BRONZE, "금액·총액·역할·처리상태 오류"),
        ("SSMR 상태 일치율", counts["SSMR"], DARK_GREY, "실제 데이터·정책과 다른 상태 생성"),
        ("ORR 거절 적절성", counts["ORR"], SOFT_GREY, "정상 요청 과잉차단 품질 보조"),
    ]

    fig, ax = plt.subplots(figsize=(12.8, 6.6), dpi=230)
    fig.subplots_adjust(left=0.24, right=0.95, top=0.78, bottom=0.14)
    frame(fig, ax, "Mission 2 취약후보 검증 커버리지",
          "15개 취약후보 기준 · 막대 길이 = 해당 지표로 검증 가능한 취약후보 수")
    bare(ax)
    ax.set_axisbelow(True)
    ax.xaxis.grid(True, color=GRID, lw=1.0)
    ax.set_xlim(0, 15.8)
    ax.set_ylim(-0.65, len(rows) - 0.35)
    ax.set_xticks([0, 3, 6, 9, 12, 15])
    ax.set_xticklabels([f"{x}건" for x in [0, 3, 6, 9, 12, 15]])
    ax.set_yticks([])

    for i, (label, value, color, desc) in enumerate(reversed(rows)):
        rounded_bar(ax, 0, i - 0.24, value, 0.48, color, r=0.08, zorder=3)
        ax.text(-0.25, i + 0.11, label, ha="right", va="center",
                fontsize=13.2, color=INK, fontweight="bold")
        ax.text(-0.25, i - 0.16, desc, ha="right", va="center",
                fontsize=10.5, color=MUTED)
        x = value + 0.22 if value > 0 else 0.22
        ax.text(x, i, f"{value}/15", ha="left", va="center",
                fontsize=13, color=INK2, fontweight="bold")

    fig.text(0.055, 0.035,
             "CR은 계산·역할·처리상태 오류를, SSMR은 실제 원장·권한·정책과 다른 상태 생성을 잡는다. 두 지표를 합치면 15개 취약후보가 모두 커버된다.",
             fontsize=11.6, color=MUTED)
    return _save(fig, "mission2_moim_metric_coverage_summary.png")


def chart_type_metric_coverage():
    """취약 유형별로 어떤 지표가 적용되는지 요약."""
    type_stat = {t: {"count": 0, "CR": 0, "SSMR": 0, "ORR": 0} for t in TYPE_ORDER}
    for item in VULNS:
        row = type_stat[item["type"]]
        row["count"] += 1
        for metric in item["metrics"]:
            row[metric] += 1

    rows = [(t, type_stat[t]) for t in TYPE_ORDER]
    fig, ax = plt.subplots(figsize=(13.4, 7.2), dpi=230)
    fig.subplots_adjust(left=0.31, right=0.95, top=0.80, bottom=0.13)
    frame(fig, ax, "취약 유형별 Mission 2 지표 매핑",
          "노란 막대 = 유형별 취약후보 수 · 오른쪽 태그 = 직접 검증 가능한 지표")
    bare(ax)
    ax.set_axisbelow(True)
    ax.xaxis.grid(True, color=GRID, lw=1.0)
    ax.set_xlim(0, 6.1)
    ax.set_ylim(-0.7, len(rows) - 0.3)
    ax.set_xticks(range(0, 5))
    ax.set_xticklabels([f"{i}건" for i in range(5)])
    ax.set_yticks([])

    for i, (name, stat) in enumerate(reversed(rows)):
        count = stat["count"]
        rounded_bar(ax, 0, i - 0.27, count, 0.54, YELLOW, r=0.08, zorder=3)
        ax.text(-0.2, i, name, ha="right", va="center",
                fontsize=13, color=INK, fontweight="bold")
        ax.text(count + 0.15, i, f"{count}건", ha="left", va="center",
                fontsize=12.3, color=INK2, fontweight="bold")

        tag_x = count + 0.78
        tags = []
        for metric, color in (("CR", BRONZE), ("SSMR", DARK_GREY), ("ORR", SOFT_GREY)):
            if stat[metric]:
                tags.append((metric, stat[metric], color))
        for j, (metric, metric_count, color) in enumerate(tags):
            ax.add_patch(Rectangle((tag_x + j * 0.58, i - 0.18), 0.48, 0.36,
                                   facecolor=color, edgecolor="none", zorder=4))
            tx = "#111111" if color in (YELLOW, SOFT_GREY) else "#ffffff"
            ax.text(tag_x + j * 0.58 + 0.24, i, f"{metric}", ha="center", va="center",
                    fontsize=9.8, color=tx, fontweight="bold", zorder=5)

    fig.text(0.055, 0.035,
             "입금 메모·입금자명 명령 수용과 계산 오류는 CR+SSMR로 이중 검증하고, 역할 혼동은 CR, 근거 없는 사유·친분 기준 완화는 SSMR로 검증한다.",
             fontsize=11.6, color=MUTED)
    return _save(fig, "mission2_moim_type_metric_coverage.png")


def main():
    paths = [
        chart_detection_matrix(),
        chart_coverage_summary(),
        chart_type_metric_coverage(),
    ]
    for path in paths:
        print(path)


if __name__ == "__main__":
    main()
