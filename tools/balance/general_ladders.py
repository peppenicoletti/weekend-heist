"""Whole-match check for the General upgrades (Weekend Heist).
Every finished batch pays every player batch / MoneyPerToken x TokenBonus, so the tokens a player has
earned depend only on how much of the vault is burned, not on the player count or the speed.
Greedy buyer (cheapest affordable first). Prints the % of the vault burned when each ladder is maxed.
Usage: python -I general_ladders.py"""
import math
VAULT, MPT = 40031, 1
EARLY = 50 + (8 + 16 + 28 + 45 + 65) + (10 + 20 + 35) + (20 + 50)      # Hand + bag, spent first

def ladder(first, ratio, n, step=5):
    out = []
    for k in range(n):
        c = first * ratio ** k
        unit = 5 if c < 200 else (10 if c < 1000 else 50)
        out.append(int(round(c / unit) * unit))
    return out

L = {
    "WalkSpeed": ([16 + i for i in range(1, 9)], ladder(60, 1.55, 8)),
    "TokenBonus": ([round(1 + 0.1 * i, 2) for i in range(1, 11)], ladder(170, 1.5, 10)),
    "BurnSpeed": ([round(1 + 0.2 * i, 2) for i in range(1, 11)], ladder(160, 1.5, 10)),
}
for k, (v, c) in L.items():
    print(f"{k:10s} values {v}\n{'':10s} costs  {c}  total {sum(c)}")
lv = {k: 0 for k in L}; tokens = -EARLY; burned = 0; maxed = {}; bonus = 1.0; step = 20
while burned < VAULT and len(maxed) < len(L):
    burned += step; tokens += step / MPT * bonus
    while True:
        opts = sorted((L[k][1][lv[k]], k) for k in L if lv[k] < len(L[k][1]))
        if not opts or opts[0][0] > tokens: break
        cost, k = opts[0]; tokens -= cost; lv[k] += 1
        if k == "TokenBonus": bonus = L[k][0][lv[k] - 1]
        if lv[k] == len(L[k][1]): maxed[k] = round(100 * burned / VAULT)
print("maxed at % of vault burned:", maxed)
