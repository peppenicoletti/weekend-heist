# Weekend Heist early-game economy sim (solo). Hold-to-grab: GrabBundles every GrabCooldown s.
# Cycle: fill the bag, walk to the machine (trip/2), deposit, walk back (trip/2). Tokens arrive when the batch has
# burned (BurnRate $/s, one machine). Buying uses the U key anywhere. Greedy: cheapest affordable upgrade first.
import sys, json
def run(cfg, skill=1.0, value=1.05, trip=9.0, horizon=600, focus=False):
    hand = dict(cfg["hand"]); hand.update(cfg.get("general", {})); lv = {k: 1 for k in hand}; bag = 1
    t = 0.0; tokens = 0.0; log = []; pending = []; handmax = None; trips = 0
    def stat(k): return hand[k][lv[k] - 1][0]
    def collect(now):
        nonlocal tokens
        for p in [p for p in pending if p[0] <= now]:
            tokens += p[1] / cfg["mpt"] * (stat("TokenBonus") if "TokenBonus" in hand else 1); pending.remove(p)
    def buy(now):
        nonlocal tokens, bag, handmax
        while True:
            opts = [(hand[k][lv[k]][1], k) for k in hand if lv[k] < len(hand[k])]
            if bag < len(cfg["bag"]): opts.append((cfg["bag"][bag][1], "Bag"))
            opts = sorted((o for o in opts if o[0] <= tokens), key=lambda o: (focus and o[1] not in cfg['hand'], o[0]))
            if not opts: break
            cost, k = opts[0]; tokens -= cost
            if k == "Bag": bag += 1
            else: lv[k] += 1
            log.append((round(now), k, cost))
            if handmax is None and all(lv[x] == len(hand[x]) for x in cfg["hand"]): handmax = round(now)
    while t < horizon:
        cap = cfg["bag"][bag - 1][0]
        rate = stat("GrabBundles") / stat("GrabCooldown") * skill
        reach = 1 + 0.04 * (stat("GrabRange") - 8)          # less stepping around the pile
        t += cap / (rate * value * reach)                    # fill
        ws = stat("WalkSpeed") if "WalkSpeed" in hand else 16
        t += trip / 2 * 16 / ws; trips += 1                            # walk + deposit
        pending.append((t + cap / cfg["burn"], cap))
        t += trip / 2 * 16 / ws                              # walk back
        collect(t); buy(t)
    return log, handmax, trips, round(tokens)
cfg = json.loads(open(sys.argv[1]).read())
# skill = share of the ideal grab rate actually reached (playtest 2026-11-12: about 0.8 at the pile edge)
for skill, trip, label, focus in ((0.85, 9.0, "average", False), (0.7, 12.0, "new player", False), (1.0, 7.0, "skilled", True)):
    log, hm, trips, left = run(cfg, skill=skill, trip=trip, focus=focus)
    print(f"{label:10s}: hand maxed at {hm}s, trips in 10 min {trips}, tokens left {left}")
    if label == "average":
        for e in log: print("   ", e)
