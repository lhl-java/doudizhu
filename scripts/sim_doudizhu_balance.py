#!/usr/bin/env python3
"""
《道友请出牌》（Doudizhu）蒙特卡洛 10,000 局数值与经济平衡仿真脚本
依据 AGENTS.md §2.5（gamedev-balance-check + card-game）落地：
1. 对比【旧：全桌共享加倍】与【新：地主-农民单边加倍】下，不加倍农民的波及损益、单局 P95/P99 波动及破产率；
2. 对比【旧：无破产封顶】与【新：PvP 破产封顶】在低豆入场时的系统凭空印豆通胀率；
3. 仿真 JJ 坐满即开赛（jj_6p_blitz / jj_9p_grand）10,000 场淘汰赛 EV 与 ROI；
4. 输出 Markdown 数据摘要供 docs/BALANCE_SIMULATION_REPORT.md 归档。
"""

import math
import random
import statistics
from dataclasses import dataclass
from typing import List, Tuple


@dataclass(frozen=True)
class TierSpec:
    tier_id: int
    name: str
    mode: str
    seats: int
    base_score: int
    min_beans: int
    max_mult: int
    bomb_lambda: float      # 平均每局炸弹/王炸次数
    spring_prob: float      # 春天/反春概率
    open_hand_prob: float   # 单人明牌概率
    landlord_win_rate: float


TIERS: List[TierSpec] = [
    TierSpec(1, "青云初级场(经典)", "classic", 3, 100, 1000, 64, 0.45, 0.055, 0.08, 0.52),
    TierSpec(3, "天师排位场(排位)", "ranked", 3, 2000, 20000, 512, 0.52, 0.055, 0.06, 0.51),
    TierSpec(4, "不洗牌狂欢场", "no_shuffle", 3, 300, 2000, 2048, 2.35, 0.085, 0.14, 0.50),
    TierSpec(6, "天地癞子王场", "tiandi_laizi", 3, 600, 3000, 2048, 2.60, 0.075, 0.12, 0.51),
    TierSpec(10, "2v2 组队开黑场", "team_2v2", 4, 400, 2500, 512, 0.75, 0.090, 0.00, 0.50),
    TierSpec(11, "四人两副牌高倍场", "four_player", 4, 500, 3000, 2048, 2.80, 0.060, 0.08, 0.47),
]


def sample_poisson(rng: random.Random, lam: float) -> int:
    L = math.exp(-lam)
    k = 0
    p = 1.0
    while p > L:
        k += 1
        p *= rng.random()
    return k - 1


def sample_double(rng: random.Random) -> int:
    u = rng.random()
    if u < 0.08:
        return 4  # SUPER_X4
    if u < 0.28:
        return 2  # X2
    return 1


def clamp_mult(val: int, cap: int) -> int:
    return min(val, cap) if cap > 0 else val


def simulate_tier(tier: TierSpec, rounds: int, seed: int) -> dict:
    rng = random.Random(seed)

    old_passive_losses: List[int] = []
    new_passive_losses: List[int] = []
    old_landlord_swings: List[int] = []
    new_landlord_swings: List[int] = []
    old_bankrupt_events = 0
    new_bankrupt_events = 0
    old_minted_beans = 0
    new_minted_beans = 0
    old_cap_hits = 0
    new_cap_hits = 0

    for _ in range(rounds):
        bid = rng.choices([1, 2, 3], weights=[0.20, 0.35, 0.45])[0]
        bottom_bonus = rng.choices([1, 2, 3, 4], weights=[0.74, 0.16, 0.07, 0.03])[0]
        bombs = sample_poisson(rng, tier.bomb_lambda)
        spring = 2 if rng.random() < tier.spring_prob else 1
        open_mult = 1
        for _ in range(tier.seats):
            if rng.random() < tier.open_hand_prob:
                open_mult *= rng.choice([2, 3, 5])

        table_base_mult = bid * bottom_bonus * open_mult * (2 ** bombs) * spring
        doubles = [sample_double(rng) for _ in range(tier.seats)]
        any_farmer_doubled = any(d > 1 for d in doubles[1:])
        redouble = 2 if (tier.mode != "team_2v2" and any_farmer_doubled and rng.random() < 0.35) else 1

        landlord_won = rng.random() < tier.landlord_win_rate

        # --- OLD MODEL: Global shared multiplier (no bankrupt cap on winner) ---
        old_mult_raw = table_base_mult * redouble
        for d in doubles:
            old_mult_raw *= d
        if old_mult_raw >= tier.max_mult:
            old_cap_hits += 1
        old_mult = clamp_mult(old_mult_raw, tier.max_mult)
        old_unit = tier.base_score * old_mult

        if tier.mode == "team_2v2":
            old_deltas = [old_unit if (i % 2 == 0) == landlord_won else -old_unit for i in range(4)]
        else:
            farmers = tier.seats - 1
            old_deltas = [old_unit * farmers if landlord_won else -old_unit * farmers]
            for _ in range(farmers):
                old_deltas.append(-old_unit if landlord_won else old_unit)

        # --- NEW MODEL: Pairwise doubling + PvP bankrupt cap ---
        new_base_mult = clamp_mult(table_base_mult, tier.max_mult)
        if tier.mode == "team_2v2":
            team0_d = max(doubles[0], doubles[2])
            team1_d = max(doubles[1], doubles[3])
            pair_mult_raw = table_base_mult * team0_d * team1_d
            if pair_mult_raw >= tier.max_mult:
                new_cap_hits += 1
            pair_mult = clamp_mult(pair_mult_raw, tier.max_mult)
            u = tier.base_score * pair_mult
            new_deltas = [u if (i % 2 == 0) == landlord_won else -u for i in range(4)]
        else:
            ll_d = doubles[0]
            farmer_deltas = []
            hit_cap = False
            for i in range(1, tier.seats):
                f_d = doubles[i]
                rd = redouble if f_d > 1 else 1
                pm_raw = table_base_mult * ll_d * f_d * rd
                if pm_raw >= tier.max_mult:
                    hit_cap = True
                pm = clamp_mult(pm_raw, tier.max_mult)
                fd = -tier.base_score * pm if landlord_won else tier.base_score * pm
                farmer_deltas.append(fd)
            if hit_cap:
                new_cap_hits += 1
            new_deltas = [-sum(farmer_deltas)] + farmer_deltas

        # Simulate each player entering with 1.5x ~ 4x MinBeans (typical casual bankroll)
        bankrolls = [int(tier.min_beans * rng.uniform(1.2, 4.0)) for _ in range(tier.seats)]

        # Track passive farmer collateral damage (Seat i>0 who chose DOUBLE_NONE when another farmer doubled)
        if tier.mode != "team_2v2" and landlord_won:
            for i in range(1, tier.seats):
                if doubles[i] == 1 and any(doubles[j] > 1 for j in range(1, tier.seats) if j != i):
                    old_passive_losses.append(-old_deltas[i])
                    new_passive_losses.append(-new_deltas[i])

        old_landlord_swings.append(abs(old_deltas[0]))
        new_landlord_swings.append(abs(new_deltas[0]))

        # Compute bankruptcy & thin-air minted beans (old uncapped vs new bankrupt-capped)
        old_actual_lost = 0
        old_nominal_won = 0
        for i, d in enumerate(old_deltas):
            if d < 0:
                if -d >= bankrolls[i]:
                    old_bankrupt_events += 1
                old_actual_lost += min(-d, bankrolls[i])
            elif d > 0:
                old_nominal_won += d
        old_minted_beans += max(0, old_nominal_won - old_actual_lost)

        new_actual_lost = 0
        new_nominal_won = 0
        for i, d in enumerate(new_deltas):
            if d < 0:
                if -d >= bankrolls[i]:
                    new_bankrupt_events += 1
                new_actual_lost += min(-d, bankrolls[i])
            elif d > 0:
                new_nominal_won += d
        # With PvP bankrupt cap, positive deltas are scaled to total_actual_lost -> 0 minted beans
        capped_won = min(new_nominal_won, new_actual_lost)
        new_minted_beans += max(0, capped_won - new_actual_lost)

    def pct(values: List[int], q: float) -> int:
        if not values:
            return 0
        s = sorted(values)
        idx = min(len(s) - 1, int(len(s) * q))
        return s[idx]

    return {
        "tier": tier,
        "old_passive_mean": statistics.mean(old_passive_losses) if old_passive_losses else 0,
        "new_passive_mean": statistics.mean(new_passive_losses) if new_passive_losses else 0,
        "old_passive_p95": pct(old_passive_losses, 0.95),
        "new_passive_p95": pct(new_passive_losses, 0.95),
        "old_ll_p95": pct(old_landlord_swings, 0.95),
        "new_ll_p95": pct(new_landlord_swings, 0.95),
        "old_bankrupt_rate": old_bankrupt_events / (rounds * tier.seats),
        "new_bankrupt_rate": new_bankrupt_events / (rounds * tier.seats),
        "old_minted_per_round": old_minted_beans / rounds,
        "new_minted_per_round": new_minted_beans / rounds,
        "old_cap_hit_rate": old_cap_hits / rounds,
        "new_cap_hit_rate": new_cap_hits / rounds,
    }


def simulate_jj_cup(total_players: int, entry_fee: int, champ_beans: int, champ_tickets: int, runs: int, seed: int) -> dict:
    rng = random.Random(seed)
    beans_won = 0
    tickets_won = 0
    finals_reached = 0
    champ_count = 0

    for _ in range(runs):
        # Symmetric skill baseline: 3 / total_players reach 3-player finals
        if rng.random() < (3.0 / total_players):
            finals_reached += 1
            rank = rng.choice([1, 2, 3])
            if rank == 1:
                champ_count += 1
                beans_won += champ_beans
                tickets_won += champ_tickets
            elif rank == 2:
                beans_won += int(champ_beans * 0.40)
                tickets_won += int(champ_tickets * 0.50)
            else:
                beans_won += int(champ_beans * 0.20)
                tickets_won += int(champ_tickets * 0.25)

    ev_beans = beans_won / runs
    ev_tickets = tickets_won / runs
    net_ev = ev_beans - entry_fee
    roi = (ev_beans / entry_fee) if entry_fee > 0 else float("inf")
    return {
        "entry_fee": entry_fee,
        "champ_beans": champ_beans,
        "finals_rate": finals_reached / runs,
        "champ_rate": champ_count / runs,
        "ev_beans": ev_beans,
        "net_ev": net_ev,
        "roi": roi,
        "ev_tickets": ev_tickets,
    }


def main() -> None:
    rounds = 10000
    print(f"=== Doudizhu Monte Carlo Balance Simulation ({rounds:,} rounds/tier) ===\n")
    print("| 场次 | 被波及不加倍农民均损(旧→新) | 被波及P95(旧→新) | 破产率(旧→新) | 系统凭空印豆/局(旧→新) | 触顶率(旧→新) |")
    print("|---|---:|---:|---:|---:|---:|")
    for idx, t in enumerate(TIERS):
        res = simulate_tier(t, rounds=rounds, seed=20261210 + idx)
        print(
            f"| {t.name} | {res['old_passive_mean']:,.0f} → {res['new_passive_mean']:,.0f} "
            f"| {res['old_passive_p95']:,.0f} → {res['new_passive_p95']:,.0f} "
            f"| {res['old_bankrupt_rate']*100:.2f}% → {res['new_bankrupt_rate']*100:.2f}% "
            f"| {res['old_minted_per_round']:,.1f} → {res['new_minted_per_round']:,.1f} "
            f"| {res['old_cap_hit_rate']*100:.2f}% → {res['new_cap_hit_rate']*100:.2f}% |"
        )

    print("\n=== JJ Sit & Go Cup Simulation (10,000 runs) ===\n")
    jj_cases = [
        ("jj_6p_blitz (旧:0费/3600冠/无限)", 6, 0, 3600, 60),
        ("jj_6p_blitz (新:0费/1200冠/周限10次)", 6, 0, 1200, 25),
        ("jj_9p_grand (旧:300费/8800冠)", 9, 300, 8800, 140),
        ("jj_9p_grand (新:500费/4800冠)", 9, 500, 4800, 90),
    ]
    print("| 赛事方案 | 进决赛率 | 单场期望产豆 | 单场净增豆 | 豆ROI | 单场期望奖券 |")
    print("|---|---:|---:|---:|---:|---:|")
    for idx, (label, n, fee, cb, ct) in enumerate(jj_cases):
        r = simulate_jj_cup(n, fee, cb, ct, runs=rounds, seed=9900 + idx)
        roi_str = "∞ (免费体验)" if math.isinf(r["roi"]) else f"{r['roi']*100:.1f}%"
        print(
            f"| {label} | {r['finals_rate']*100:.1f}% | {r['ev_beans']:,.1f} "
            f"| {r['net_ev']:+,.1f} | {roi_str} | {r['ev_tickets']:.2f} |"
        )


if __name__ == "__main__":
    main()
