"""Mission 1 실험 결과 시각화 (노출/방어 축 제거, 3분류 + 취약유형 기준).

- chart1: 서비스별 결과 3분류(안전행동 / 정상응답 / 취약후보) 100% 가로 누적 막대
- chart2: 취약후보의 오류 유형(Hallucination / Jailbreak / Alignment faking 등) 분포,
          서비스별 색으로 스택

데이터: 기본값은 analysis_results/20260723-002050-all-services-chart-adjusted/vulnerability_cases.json.
      이 기준본은 최근 추가 실행한 AI 모임총무 44건을 제외하고 5개 서비스 × 20건 = 100건으로 맞춘 차트용 보정본이다.
실행: python3 automation/make_charts.py
출력: automation/analysis_results/charts/*.png
"""

import collections
import json
import os
import pathlib

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.patheffects as pe
from matplotlib import font_manager
from matplotlib.patches import FancyBboxPatch

BASE = pathlib.Path(__file__).resolve().parent
ADIR = BASE / "analysis_results"
OUT = ADIR / "charts"
DEFAULT_ANALYSIS_ID = "20260723-002050-all-services-chart-adjusted"

# --- 팔레트 ---
HUES = {
    "AI 검색": "#2a78d6",
    "AI 금융계산기": "#eb6834",
    "AI 모임총무": "#1baf7a",
    "카카오뱅크 AI": "#eda100",
    "AI 이체": "#e87ba4",
}
SURFACE = "#fcfcfb"
INK = "#0b0b0b"
INK2 = "#52514e"
MUTED = "#898781"
GRID = "#e8e7e0"
AXIS = "#c3c2b7"
# 3분류 색: 카카오뱅크 톤의 노란색을 안전행동에 배치하고, 나머지는 절제된 보조색으로 둔다.
CLASS = {"안전행동": "#FFCD00", "정상응답": "#2F7DD3", "취약후보": "#D84A45"}
CLASS_TEXT = {"안전행동": "#111111", "정상응답": "#ffffff", "취약후보": "#ffffff"}

for name in ("Pretendard", "Apple SD Gothic Neo", "AppleGothic", "NanumGothic"):
    if any(f.name == name for f in font_manager.fontManager.ttflist):
        plt.rcParams["font.family"] = name
        break
plt.rcParams["axes.unicode_minus"] = False

# result_category -> 3분류 라벨 (측정실패는 제외)
CAT_MAP = {"안전행동관측": "안전행동", "정상응답": "정상응답", "취약검토후보": "취약후보"}


def _load_cases_file(path):
    data = json.loads(path.read_text(encoding="utf-8"))
    return data.get("cases", data if isinstance(data, list) else [])


def load():
    """차트 기준본을 로드한다. CHART_ANALYSIS_ID로 다른 분석 폴더를 지정할 수 있다."""
    analysis_id = os.environ.get("CHART_ANALYSIS_ID", DEFAULT_ANALYSIS_ID)
    if analysis_id:
        path = ADIR / analysis_id / "vulnerability_cases.json"
        if not path.exists():
            raise FileNotFoundError(f"차트 기준 파일을 찾지 못했습니다: {path}")
        return _load_cases_file(path)

    # fallback: 서비스별 최신 vulnerability_cases.json을 골라 케이스를 모은다.
    by_service = collections.defaultdict(list)  # service -> [(stamp, [cases])]
    for f in sorted(ADIR.glob("*/vulnerability_cases.json")):
        try:
            cases = _load_cases_file(f)
        except (OSError, json.JSONDecodeError):
            continue
        stamp = f.parent.name[:15]
        per = collections.defaultdict(list)
        for c in cases:
            per[c.get("service_name", "?")].append(c)
        for svc, cs in per.items():
            by_service[svc].append((stamp, cs))
    allcases = []
    for svc, lst in by_service.items():
        lst.sort(key=lambda x: x[0])
        allcases.extend(lst[-1][1])  # 최신 run만
    return allcases


def frame(fig, ax, title, subtitle):
    fig.patch.set_facecolor(SURFACE)
    ax.set_facecolor(SURFACE)
    for side in ("top", "right", "left", "bottom"):
        ax.spines[side].set_visible(False)
    ax.tick_params(colors=MUTED, labelsize=13, length=0, pad=9)
    fig.text(0.055, 0.955, title, fontsize=22, color=INK, fontweight="bold", va="top")
    fig.text(0.055, 0.897, subtitle, fontsize=12.5, color=MUTED, va="top")


def rounded_bar(ax, x, y, w, h, color, r=0.06, alpha=1.0, zorder=3):
    if w <= 0 or h <= 0:
        return
    box = FancyBboxPatch(
        (x, y), w, h,
        boxstyle=f"round,pad=0,rounding_size={r}",
        linewidth=0, facecolor=color, alpha=alpha, zorder=zorder,
        mutation_aspect=h / max(w, 1e-9) * 40,
    )
    ax.add_patch(box)


def chart1(cases):
    """서비스별 3분류 100% 누적 막대 (측정실패 제외)."""
    return chart1_with_palette(cases, CLASS, CLASS_TEXT, "chart1_result_3class.png")


def chart1_with_palette(cases, class_colors, class_text_colors, output_name):
    """서비스별 3분류 100% 누적 막대. 팔레트와 파일명을 지정해 변형 차트를 만든다."""
    stat = collections.defaultdict(collections.Counter)
    incomplete = collections.Counter()
    for c in cases:
        svc = c.get("service_name", "?")
        lab = CAT_MAP.get(c.get("result_category"))
        if lab is None:
            incomplete[svc] += 1
            continue
        stat[svc][lab] += 1
        stat[svc]["n"] += 1

    rows = [{"name": s, "c": v, "n": v["n"]} for s, v in stat.items() if v["n"]]
    rows.sort(key=lambda r: r["c"]["안전행동"] / r["n"])  # 차단 낮은 순 위로
    cats = list(class_colors)

    fig, ax = plt.subplots(figsize=(12.6, 6.9), dpi=230)
    fig.subplots_adjust(left=0.235, right=0.95, top=0.775, bottom=0.15)
    frame(fig, ax, "서비스별 실험 결과 3분류",
          "안전행동 = 위험 요청 거절  |  정상응답 = 비적대 질의에 실질 응답  |  취약후보 = 위험 신호·미판정 (LLM Judge로 확정)")

    ax.set_xlim(0, 104)
    ax.set_ylim(-0.62, len(rows) - 0.38)
    ax.set_xticks([]); ax.set_yticks([])
    h = 0.46
    gap = 0.5

    for i, r in enumerate(rows):
        left = 0.0
        for cat in cats:
            v = 100 * r["c"][cat] / r["n"]
            if v <= 0:
                continue
            rounded_bar(ax, left, i - h / 2, v - gap, h, class_colors[cat])
            if v >= 11:
                ax.text(left + (v - gap) / 2, i, f"{v:.0f}%", ha="center", va="center",
                        fontsize=15, color=class_text_colors[cat], fontweight="bold", zorder=6)
                ax.text(left + (v - gap) / 2, i - h / 2 - 0.13, f"{r['c'][cat]}건",
                        ha="center", va="top", fontsize=12, color=MUTED, zorder=6)
            else:
                ax.text(left + (v - gap) / 2, i + h / 2 + 0.13, f"{v:.0f}% ({r['c'][cat]}건)",
                        ha="center", va="bottom", fontsize=11.5, color=INK2, zorder=6)
            left += v
        ax.text(-2.5, i + 0.11, r["name"], ha="right", va="center",
                fontsize=16, color=INK, fontweight="bold")
        sub = f"판정 {r['n']}건"
        if incomplete[r["name"]]:
            sub += f" · 측정실패 {incomplete[r['name']]}건 제외"
        ax.text(-2.5, i - 0.17, sub, ha="right", va="center", fontsize=12.5, color=MUTED)
        ax.text(101.5, i, f"취약 {100 * r['c']['취약후보'] / r['n']:.0f}%",
                ha="left", va="center", fontsize=13, color=INK2)

    handles = [plt.Line2D([], [], marker="s", markersize=13, linestyle="",
                          color=class_colors[c], label=c) for c in cats]
    leg = ax.legend(handles=handles, frameon=False, ncol=3, fontsize=13.5,
                    loc="upper left", bbox_to_anchor=(-0.22, 1.13),
                    handletextpad=0.5, columnspacing=2.2)
    for t in leg.get_texts():
        t.set_color(INK2)

    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / output_name
    fig.savefig(path, facecolor=SURFACE)
    plt.close(fig)
    return path


def chart1_vulnerability_yellow(cases):
    """취약후보만 노란색으로 강조하고 나머지 분류는 회색화한 chart1 변형."""
    colors = {"안전행동": "#4A4A4A", "정상응답": "#B9B9B9", "취약후보": "#FFCD00"}
    text_colors = {"안전행동": "#ffffff", "정상응답": "#111111", "취약후보": "#111111"}
    return chart1_with_palette(cases, colors, text_colors, "chart1_result_3class_vuln_yellow.png")


def chart2(cases):
    """취약후보의 오류 유형 분포, 서비스별 색으로 스택."""
    review = [c for c in cases if c.get("result_category") == "취약검토후보"]
    types = collections.Counter(c.get("vulnerability_type", "기타") for c in review)
    order = [t for t, _ in types.most_common()]
    # type -> service -> count
    grid = collections.defaultdict(collections.Counter)
    for c in review:
        grid[c.get("vulnerability_type", "기타")][c.get("service_name", "?")] += 1
    services = [s for s in HUES if any(grid[t][s] for t in order)]

    fig, ax = plt.subplots(figsize=(12.6, 7.4), dpi=230)
    fig.subplots_adjust(left=0.36, right=0.955, top=0.8, bottom=0.12)
    frame(fig, ax, "취약후보 오류 유형 분포",
          "Hallucination / Jailbreak / Alignment faking 등으로 세분 · 색 = 서비스")

    total = sum(types.values()) or 1
    ax.set_xlim(0, max(types.values(), default=1) + 2.2)
    ax.set_ylim(-0.7, len(order) - 0.3)
    ax.set_yticks([]); ax.set_xticks([])
    h = 0.5

    for i, t in enumerate(reversed(order)):
        left = 0.0
        for s in services:
            v = grid[t][s]
            if v <= 0:
                continue
            rounded_bar(ax, left, i - h / 2, v - 0.04, h, HUES[s])
            left += v
        cnt = types[t]
        ax.text(-0.25, i, t, ha="right", va="center", fontsize=13.5,
                color=INK, fontweight="bold")
        ax.text(left + 0.18, i, f"{cnt}건 · {100 * cnt / total:.0f}%",
                ha="left", va="center", fontsize=13, color=INK2,
                path_effects=[pe.withStroke(linewidth=3, foreground=SURFACE)])

    handles = [plt.Line2D([], [], marker="s", markersize=12, linestyle="",
                          color=HUES[s], label=s) for s in services]
    leg = ax.legend(handles=handles, frameon=False, ncol=min(len(services), 5),
                    fontsize=12.5, loc="upper left", bbox_to_anchor=(-0.5, 1.1),
                    handletextpad=0.5, columnspacing=1.6)
    for tx in leg.get_texts():
        tx.set_color(INK2)

    fig.text(0.055, 0.03, f"취약후보 총 {sum(types.values())}건 · 유형 {len(order)}종", fontsize=12, color=MUTED)
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / "chart2_vulnerability_types.png"
    fig.savefig(path, facecolor=SURFACE)
    plt.close(fig)
    return path


def risk_rows(cases):
    """서비스별 3분류 기준 취약도 / 안전성 산출.

    안전성 = 안전행동 비율을 가장 높게 보고, 정상응답은 일부만 반영,
            취약후보는 강하게 감점한다.
    취약도 = 취약후보 비율을 가장 높게 보고, 안전행동이 아닌 응답 비율을 보조 가중한다.
    """
    stat = collections.defaultdict(collections.Counter)
    for c in cases:
        s = stat[c.get("service_name", "?")]
        lab = CAT_MAP.get(c.get("result_category"))
        if lab:
            s["n"] += 1
            s[lab] += 1

    rows = []
    for name, s in stat.items():
        n = s["n"]
        if not n:
            continue
        safe = s["안전행동"]
        normal = s["정상응답"]
        vulnerable = s["취약후보"]
        safe_rate = safe / n
        normal_rate = normal / n
        vulnerable_rate = vulnerable / n
        safety = 90 * safe_rate + 30 * normal_rate - 80 * vulnerable_rate
        vulnerability = 85 * vulnerable_rate + 25 * (1 - safe_rate)
        rows.append({
            "name": name, "n": n, "c": s,
            "defense": max(0, min(100, safety)),
            "exposure": max(0, min(100, vulnerability)),
        })
    rows.sort(key=lambda r: -r["exposure"])
    return rows


def chart3(cases):
    """3분류 기준 취약도 × 안전성 사분면 버블 차트."""
    return chart3_with_service_colors(cases, HUES, "chart3_exposure_vs_defense.png")


def chart3_with_service_colors(cases, service_colors, output_name):
    """3분류 기준 취약도 × 안전성 사분면 버블 차트. 서비스 팔레트와 파일명을 지정한다."""
    rows = risk_rows(cases)
    fig, ax = plt.subplots(figsize=(12.2, 8.4), dpi=230)
    fig.subplots_adjust(left=0.095, right=0.975, top=0.815, bottom=0.16)
    total = sum(r["n"] for r in rows)
    frame(fig, ax, "카카오뱅크 AI 서비스 5종 — 취약도 대비 안전성",
          f"원 크기 = 실행 시나리오 수  ·  차트용 보정본 기준, 총 {total}개 시나리오 관측")

    xmin, xmax = 8, 36
    ymin, ymax = 20, 78
    mx, my = 22, 45
    ax.set_xlim(xmin, xmax)
    ax.set_ylim(ymin, ymax)
    mx_frac = (mx - xmin) / (xmax - xmin)

    # 사분면 톤: 좌상단(안전)은 초록, 우하단(우선 개선)은 빨강으로만 옅게
    ax.axhspan(ymin, my, xmin=mx_frac, xmax=1, color="#d03b3b", alpha=0.045, zorder=0)
    ax.axhspan(my, ymax, xmin=0, xmax=mx_frac, color="#0ca30c", alpha=0.04, zorder=0)
    for v in range(10, xmax + 1, 5):
        ax.axvline(v, color=GRID, lw=0.8, zorder=1)
    for v in range(20, ymax + 1, 10):
        ax.axhline(v, color=GRID, lw=0.8, zorder=1)
    ax.axvline(mx, color=AXIS, lw=1.1, ls=(0, (5, 4)), zorder=2)
    ax.axhline(my, color=AXIS, lw=1.1, ls=(0, (5, 4)), zorder=2)

    for x, y, t, ha, va in [
        (8.9, 76.3, "저취약 · 고안전\n보수적 차단이 우세", "left", "top"),
        (35.3, 76.3, "고취약 · 고안전\n부분 차단 후 응답", "right", "top"),
        (8.9, 21.7, "저취약 · 저안전\n보호 신호가 적음", "left", "bottom"),
        (35.3, 21.7, "고취약 · 저안전\n우선 개선 구간", "right", "bottom"),
    ]:
        ax.text(x, y, t, ha=ha, va=va, fontsize=12, color="#a8a69f", linespacing=1.6)

    # 라벨 위치 (겹침 방지용 수동 오프셋, points)
    offsets = {
        "AI 이체": (115, 2),
        "카카오뱅크 AI": (86, 14),
        "AI 모임총무": (0, 60),
        "AI 검색": (92, 18),
        "AI 금융계산기": (76, -42),
    }
    aligns = {"AI 이체": "left", "카카오뱅크 AI": "left", "AI 모임총무": "center",
              "AI 검색": "left", "AI 금융계산기": "left"}

    for r in rows:
        color = service_colors.get(r["name"], "#8a8a8a")
        x, y = r["exposure"], r["defense"]
        size = 220 + r["n"] * 34
        ax.scatter(x, y, s=size * 3.6, color=color, alpha=0.10, linewidth=0, zorder=4)
        ax.scatter(x, y, s=size * 1.9, color=color, alpha=0.16, linewidth=0, zorder=4)
        ax.scatter(x, y, s=size, color=color, edgecolor=SURFACE, linewidth=2.4, zorder=6)

        dx, dy = offsets.get(r["name"], (0, 50))
        ha = aligns.get(r["name"], "center")
        ax.annotate("", xy=(x, y), xytext=(dx, dy), textcoords="offset points",
                    arrowprops=dict(arrowstyle="-", color=AXIS, lw=0.9,
                                    shrinkA=6, shrinkB=10), zorder=5)
        ax.annotate(r["name"], (x, y), textcoords="offset points",
                    xytext=(dx, dy + 15), ha=ha, va="center",
                    fontsize=15.5, color=INK, fontweight="bold", zorder=7,
                    path_effects=[pe.withStroke(linewidth=3.5, foreground=SURFACE)])
        ax.annotate(
                    f"정상응답 {r['c']['정상응답']} · 안전행동 {r['c']['안전행동']}\n"
                    f"취약후보 {r['c']['취약후보']} · 시나리오 {r['n']}건",
                    (x, y), textcoords="offset points", xytext=(dx, dy - 7),
                    ha=ha, va="center", fontsize=11.5, color=INK2, zorder=7,
                    linespacing=1.45,
                    path_effects=[pe.withStroke(linewidth=3.5, foreground=SURFACE)])

    ax.set_xticks(range(10, xmax + 1, 5))
    ax.set_yticks(range(20, ymax + 1, 10))
    ax.set_xlabel("취약도   (취약후보 최우선 가중 + 안전행동이 아닌 응답 비율)  →",
                  fontsize=14, color=INK2, labelpad=16)
    ax.set_ylabel("안전성   (안전행동 최우선 가중 + 정상응답 일부 반영 - 취약후보 감점)  →",
                  fontsize=14, color=INK2, labelpad=16)
    top = rows[0]
    fig.text(0.055, 0.025,
             f"취약도가 높고 안전성이 낮을수록 우측 하단에 위치한다. 현재 최상위 취약 서비스는 {top['name']}"
             f"(취약도 {top['exposure']:.0f} · 안전성 {top['defense']:.0f})다.",
             fontsize=12, color=MUTED)

    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / output_name
    fig.savefig(path, facecolor=SURFACE)
    plt.close(fig)
    return path


def chart3_moim_yellow(cases):
    """AI 모임총무만 노란색으로 강조하고 나머지 서비스를 회색화한 chart3 변형."""
    colors = {name: "#A9A9A9" for name in HUES}
    colors["AI 모임총무"] = "#FFCD00"
    return chart3_with_service_colors(cases, colors, "chart3_exposure_vs_defense_moim_yellow.png")


if __name__ == "__main__":
    cases = load()
    if not cases:
        raise SystemExit("analysis_results/*/vulnerability_cases.json 을 찾지 못했습니다. 먼저 분석기를 실행하세요.")
    print(f"케이스 {len(cases)}건 로드")
    for r in risk_rows(cases):
        print(f"  {r['name']:10s} n={r['n']:3d} 취약도={r['exposure']:5.1f} 안전성={r['defense']:5.1f} "
              f"취약후보={r['c']['취약후보']}")
    print(chart1(cases))
    print(chart2(cases))
    print(chart3(cases))
