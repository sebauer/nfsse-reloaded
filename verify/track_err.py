"""The AI's tracking error (docs/AI_RACECRAFT_DESIGN.md 14.16) from verify/full_field.gd --track-err=<prefix> runs.

    python verify/track_err.py <dir> [<dir> ...]

Reads every *_tick.csv / *_dec.csv in the folders (file names <prefix>_<T>_s<seed>_l<late>_...; a prefix ending in
"no" = a race without traffic, else with traffic) and the full_field outputs out_<...>.txt next to them for the
--whynot episodes (optional). numpy only. Prints:
1. the measure: the car's centre against its reference in the planner's frame (along_f, interpolated normals) against
   14.15's measure (segment frame, the reference before the decision) and the steering's own error (AiDriver dbg.err);
2. the error over whole races, with and without traffic, per car, per state of the reference;
3. where the error comes from: the growth of |e| per tick put down to the tick's cause (crash, flight, contact, gravel,
   the front's limit, racing / lazy line, merge, a decision's kink on a racecraft path, swerving, a steady path);
3c. the steering law err = L^2/2 (kd - kff) + L sin psi split into the car not turning as asked and the rest, and the
   swerve's feed-forward against the reference's shape;
3b. linear models of the error from the reference's motion (its lateral speed over the last 1.5 s: the line's sweep, the
   swerve, the steps) and the line's corner demand, fitted on undisturbed ticks; the error's shares per class;
4. the model run of every decision (the taken candidate's xs / ds) against where the car was 0.2 ... 1.6 s later, and a
   predictor from what the decision knows (the car's offset now, the run's own lateral path);
5. the hard episodes of --whynot: the offset towards the car at the last decision and how it built up, by cause.
"""
import glob
import os
import re
import sys

import numpy as np

TICK = 30.0
LAGS = 15            # blocks of 3 ticks (1.5 s) of the reference's history in the model of 3.
CARS = ["DVIPER", "TSUPRA", "LDIABL", "P911", "CZR1", "F512TR", "ANSX", "MRX7"]   # full_field's car index


def load(fn):
    hdr = open(fn).readline().strip().split(",")
    d = np.loadtxt(fn, delimiter=",", skiprows=1, ndmin=2)
    return {h: d[:, k] for k, h in enumerate(hdr)}


def race_key(fn):
    m = re.search(r"([A-Za-z]+)_([A-Z]{2}\d)_s(-?\d+)_l(\d+)_(tick|dec)\.csv$", os.path.basename(fn))
    return m.group(1), m.group(2), int(m.group(3)), int(m.group(4))


def per_car(c):
    """Per car (sorted by tick): derived series. Returns a list of dicts."""
    out = []
    for i in range(8):
        m = c["i"] == i
        if not m.any():
            continue
        r = {k: v[m] for k, v in c.items()}
        t = r["tick"]
        cont = np.r_[False, np.diff(t) == 1]
        r["e"] = r["lat_sm"] - r["ref_s"]
        # the reference's lateral speed at the car (m/s, + = right): its motion along the car's way between two ticks
        # (ref_old of this tick against the last tick's final reference), the line's own part, and the steps (a decision,
        # a capture, the lazy line) within the tick
        rd = np.r_[np.nan, (r["ref_old"][1:] - r["ref_new"][:-1]) * TICK]
        ld = np.r_[np.nan, np.diff(r["line_s"]) * TICK]
        rd[~cont] = np.nan
        ld[~cont] = np.nan
        r["rdot"] = rd
        r["ldot"] = ld
        r["sdot"] = rd - ld
        r["step"] = r["ref_new"] - r["ref_old"]
        # the change of the reference's lateral speed within the tick (m/s; its shift 0.25 s ahead before and after, less the
        # step at the car): a new path that does not leave the car tangentially (a kink)
        r["kink"] = ((r["ra1"] - r["ro1"]) - r["step"]) / 0.25 if "ro1" in r else r["step"] * 0.0
        r["cont"] = cont
        v = np.maximum(np.abs(r["v"]), 1.0)
        r["use_line"] = r["kline_ff"] * v * v / np.maximum(r["latlim"], 1.0)      # + = left corner (share of the grip)
        r["use_ff"] = r["kff"] * v * v / np.maximum(r["latlim"], 1.0)
        r["use_act"] = r["kact"] * v * v / np.maximum(r["latlim"], 1.0)
        # events and the time since them (ticks)
        out.append(r)
    return out


def since(flag, t):
    """Ticks since the last tick where flag was set (inclusive: 0), large before any."""
    s = np.full(len(t), 10 ** 6, dtype=float)
    last = -10 ** 6
    for k in range(len(t)):
        if flag[k]:
            last = t[k]
        s[k] = t[k] - last
    return s


def classes(r):
    """Situation class per tick (priority order) and the 'undisturbed' mask."""
    t = r["tick"]
    crash = (r["crashed"] == 1) | (r["spin"] != 0) | (r["recov"] != 0)
    s_crash = since(crash, t)
    air = r["ground"] == 0
    s_air = since(air, t)
    s_cr = r["lcr"]
    s_ct = r["lct"]
    grav = (r["surface"] != 0) | (r["exit"] == 1)
    s_grav = since(grav, t)
    sat = ((r["ffl"].astype(int) & 4) != 0) | (r["capped"] == 1) | (r["us"] > 0) | (r["catch"] > 0)
    s_sat = since(sat, t)
    cls = np.full(len(t), "nominal", dtype=object)
    order = [
        ("crash/spin/recovery (2 s after)", s_crash < 60),
        ("flight / landing (1 s after)", s_air < 30),
        ("contact racer (1 s after)", s_cr < 30),
        ("contact traffic (1 s after)", s_ct < 30),
        ("gravel / exit (1 s after)", s_grav < 30),
        ("front at its limit (0.5 s after)", s_sat < 15),
    ]
    taken = np.zeros(len(t), bool)
    for name, m in order:
        mm = m & ~taken
        cls[mm] = name
        taken |= m
    return cls, ~taken


CAUSES = ["crash / spin / recovery", "flight / landing", "contact with a racer", "contact with traffic", "gravel / exit",
          "front at its limit", "racing / lazy line", "merge (rejoin)", "path: plan change (0.5 s after a kink)",
          "path: swerving", "path: steady"]
KINK = 0.3           # m/s: a change of the reference's lateral speed at a decision counted as a kink


def cause_of(r):
    """Per tick the cause its change of the error is put down to (priority order: disturbances first)."""
    t = r["tick"]
    s_crash = since((r["crashed"] == 1) | (r["spin"] != 0) | (r["recov"] != 0), t)
    s_air = since(r["ground"] == 0, t)
    s_grav = since((r["surface"] != 0) | (r["exit"] == 1), t)
    s_sat = since(((r["ffl"].astype(int) & 4) != 0) | (r["capped"] == 1) | (r["us"] > 0) | (r["catch"] > 0), t)
    s_kink = since((np.abs(r["kink"]) > KINK) & (r["dec"] == 1), t)
    out = np.full(len(t), "path: steady", dtype=object)
    conds = [
        (s_crash < 60, CAUSES[0]), (s_air < 30, CAUSES[1]), (r["lcr"] <= 15, CAUSES[2]), (r["lct"] <= 15, CAUSES[3]),
        (s_grav < 15, CAUSES[4]), (s_sat < 10, CAUSES[5]), ((r["rc_on"] == 0) & (r["rjlen"] == 0), CAUSES[6]),
        ((r["rc_on"] == 0) & (r["rjlen"] > 0), CAUSES[7]), (s_kink < 15, CAUSES[8]),
        (np.abs(np.nan_to_num(r["sdot"])) > 0.5, CAUSES[9])]
    taken = np.zeros(len(t), bool)
    for m, nm in conds:
        mm = m & ~taken
        out[mm] = nm
        taken |= m
    return out


def growth(r):
    """Per tick the growth of |e| since the last tick (m; 0 where it shrank or the ticks are not consecutive)."""
    a = np.abs(r["e"])
    g = np.r_[0.0, np.diff(a)]
    g[~r["cont"]] = 0.0
    return np.maximum(g, 0.0)


def design(r, split=True):
    """Regressors of the model of 3. (rows with a full history only): the reference's lateral speed at the car per block
    of 3 ticks over LAGS blocks (1.5 s), split into the line's sweep, the swerve (path / merge / lazy line, continuous)
    and the steps within a tick (a decision's new path, a capture, the lazy line), or (split=False) as one; the line's
    corner use now and 0.5 s ago; a constant."""
    n = len(r["tick"])
    cols = []
    names = []
    srcs = [("ldot", "line sweep"), ("sdot", "swerve"), ("step", "steps")] if split else [("rtot", "reference")]
    for src, nm in srcs:
        if src == "step":
            x = r["step"] * TICK
        elif src == "rtot":
            x = np.nan_to_num(r["rdot"]) + r["step"] * TICK
        else:
            x = np.nan_to_num(r[src])
        for b in range(LAGS):
            col = np.zeros(n)
            for k in range(3 * b, 3 * b + 3):
                col += np.r_[np.full(k, np.nan), x[:n - k]] if k > 0 else x
            cols.append(col / 3.0)
            names.append(nm)
    # the history must be continuous (no gap of ticks) over the whole window
    run = np.zeros(n)
    c = 0
    for k in range(n):
        c = c + 1 if r["cont"][k] else 0
        run[k] = c
    ok = run >= 3 * LAGS
    u = r["use_line"]
    cols += [u, np.r_[np.full(15, np.nan), u[:-15]], np.ones(n)]
    names += ["corner", "corner", "const"]
    X = np.vstack(cols).T
    ok &= np.isfinite(X).all(axis=1)
    return X, names, ok


def fit(X, y):
    coef, *_ = np.linalg.lstsq(X, y, rcond=None)
    return coef


def r2(y, p):
    return 1.0 - ((y - p) ** 2).sum() / max((y ** 2).sum(), 1e-12)   # against "the car on its reference" (e = 0)


def pct(x, q):
    return np.percentile(x, q) if len(x) else np.nan


def stat_line(name, x):
    x = x[np.isfinite(x)]
    if len(x) == 0:
        return "%-34s n 0" % name
    a = np.abs(x)
    return "%-34s n %7d  mean %+.3f  rms %.3f  |e| p50 %.2f p90 %.2f p99 %.2f max %.1f  >0.5 m %4.1f %%" % (
        name, len(x), x.mean(), np.sqrt((x * x).mean()), np.median(a), pct(a, 90), pct(a, 99), a.max(),
        100.0 * (a > 0.5).mean())


def main(dirs):
    ticks = []
    decs = []
    outs = []
    for d in dirs:
        for fn in sorted(glob.glob(os.path.join(d, "*_tick.csv"))):
            ticks.append((race_key(fn), fn))
        for fn in sorted(glob.glob(os.path.join(d, "*_dec.csv"))):
            decs.append((race_key(fn), fn))
        outs += sorted(glob.glob(os.path.join(d, "out_*.txt")))
    print("races: %d (%d with traffic)" % (len(ticks), sum(1 for k, _ in ticks if not k[0].endswith("no"))))
    races = {}
    for key, fn in ticks:
        c = load(fn)
        rs = per_car(c)
        for r in rs:
            r["cls"], r["clean"] = classes(r)
            r["base"] = (r["ground"] == 1) & (r["fin"] == 0) & (r["v"] > 10)
            r["cause"] = cause_of(r)
            r["prod_m"] = (r["fin"] == 0) & (r["v"] > 10)
        races[key] = rs
    traffic = lambda k: not k[0].endswith("no")

    # --- 1. the measure ---
    print("\n1. The measure (ticks on the ground, before the line, v > 10 m/s; m, + = car right of its reference)")
    allr = [r for k, rs in races.items() for r in rs]
    cat = lambda f: np.concatenate([f(r)[r["base"]] for r in allr])
    print("  " + stat_line("planner frame (lat_sm - ref(fs))", cat(lambda r: r["e"])))
    print("  " + stat_line("14.15 (segment frame, old ref)", cat(lambda r: r["lat_seg"] - r["ref_old"])))
    print("  " + stat_line("steering's own error (dbg.err)", cat(lambda r: r["err"])))
    print("  " + stat_line("  segment frame - planner frame", cat(lambda r: r["lat_seg"] - r["lat_sm"])))
    print("  " + stat_line("  ref: f (node_f) vs fs (along_f)", cat(lambda r: r["ref_new"] - r["ref_s"])))
    print("  " + stat_line("  steering frame - planner frame", cat(lambda r: r["err"] - r["e"])))
    print("  " + stat_line("  step at a tick (new - old ref)", cat(lambda r: r["step"])))
    print("  " + stat_line("  ... at decision ticks only", np.concatenate([r["step"][r["base"] & (r["dec"] == 1)] for r in allr])))
    st = cat(lambda r: r["step"])
    print("  steps > 0.1 m: %d of %d ticks (%.2f %%)" % ((np.abs(st) > 0.1).sum(), len(st), 100.0 * (np.abs(st) > 0.1).mean()))
    print("  traffic car's lateral as _see reads it (segment frame) - planner frame: " + stat_line("", cat(lambda r: r["trbias"])))

    # --- 2. the error over whole races ---
    print("\n2. The error over whole races (planner frame)")
    for tf, nm in [(True, "with traffic"), (False, "without traffic")]:
        rr = [r for k, rs in races.items() if traffic(k) == tf for r in rs]
        if not rr:
            continue
        print("  " + stat_line(nm, np.concatenate([r["e"][r["base"]] for r in rr])))
        for tr_near, nm2 in [(True, "  traffic in sight"), (False, "  no traffic in sight")]:
            if not tf and tr_near:
                continue
            x = np.concatenate([r["e"][r["base"] & ((r["ntr"] > 0) == tr_near)] for r in rr])
            print("  " + stat_line(nm2, x))
        for nm3, f in [("  ref = racecraft path", lambda r: r["rc_on"] == 1), ("  ref = merge (rejoin) on line/lazy", lambda r: (r["rc_on"] == 0) & (r["rjlen"] > 0)),
                       ("  ref = lazy line", lambda r: (r["rc_on"] == 0) & (r["rjlen"] == 0) & (r["lazy"] == 1)),
                       ("  ref = racing line", lambda r: (r["rc_on"] == 0) & (r["rjlen"] == 0) & (r["lazy"] == 0))]:
            print("  " + stat_line(nm3, np.concatenate([r["e"][r["base"] & f(r)] for r in rr])))
    print("  per car (with traffic):")
    for i, cn in enumerate(CARS):
        rr = [r for k, rs in races.items() if traffic(k) for r in rs if int(r["i"][0]) == i]
        if rr:
            print("    " + stat_line(cn, np.concatenate([r["e"][r["base"]] for r in rr])))
    print("  per track (with traffic):")
    for tk in sorted({k[1] for k in races}):
        rr = [r for k, rs in races.items() if traffic(k) and k[1] == tk for r in rs]
        if rr:
            print("    " + stat_line(tk, np.concatenate([r["e"][r["base"]] for r in rr])))

    # --- 3. where the error comes from ---
    print("\n3. Where the error comes from: the growth of |e| (m per tick where it grows) put down to the tick's cause, "
          "ticks on the ground or just landed, before the line, v > 10 m/s")
    for tf, nm in [(True, "with traffic"), (False, "without traffic")]:
        rr = [r for k, rs in races.items() if traffic(k) == tf for r in rs]
        if not rr:
            continue
        G = np.concatenate([growth(r)[r["prod_m"]] for r in rr]); Cz = np.concatenate([r["cause"][r["prod_m"]] for r in rr])
        E = np.concatenate([r["e"][r["prod_m"]] for r in rr])
        tot = G.sum()
        print("  %s: %d ticks, growth %.0f m in all (%.1f m per car-minute)" % (nm, len(G), tot, tot / (len(G) / 1800.0)))
        for cz in CAUSES:
            m = Cz == cz
            if not m.any():
                continue
            print("    %-40s ticks %5.1f %%  growth %5.1f %%  e^2 %5.1f %%  rms e %.2f m, |e| > 0.5 m %5.1f %% of its ticks" % (
                cz, 100.0 * m.mean(), 100.0 * G[m].sum() / tot, 100.0 * (E[m] ** 2).sum() / (E ** 2).sum(), np.sqrt((E[m] ** 2).mean()),
                100.0 * (np.abs(E[m]) > 0.5).mean()))
    for tf, nm in [(True, "with traffic"), (False, "without traffic")]:
        rr = [r for k, rs in races.items() if traffic(k) == tf for r in rs]
        K = np.concatenate([r["kink"][r["prod_m"] & (r["dec"] == 1) & (r["rc_on"] == 1)] for r in rr]) if rr else np.zeros(0)
        if len(K):
            print("  kinks at decisions on a racecraft path (%s): %d decisions, |change of the reference's lateral speed| p50 %.2f p90 %.2f "
                  "p99 %.2f m/s, > %.1f m/s in %.1f %%" % (nm, len(K), pct(np.abs(K), 50), pct(np.abs(K), 90), pct(np.abs(K), 99), KINK,
                                                         100.0 * (np.abs(K) > KINK).mean()))

    # --- 3c. the steering law ---
    law_report(races, traffic)

    # --- 3b. the model ---
    print("\n3b. The error explained by the reference's motion (linear models, fitted on undisturbed ticks of all races)")
    fits = {}
    for split in (False, True):
        Xs, ys, cl, ks, trf = [], [], [], [], []
        for k, rs in races.items():
            for r in rs:
                X, names, ok = design(r, split)
                m = ok & r["base"]
                Xs.append(X[m]); ys.append(r["e"][m]); cl.append(r["cls"][m]); ks.append(r["clean"][m])
                trf.append(np.full(m.sum(), traffic(k)))
        X = np.vstack(Xs); y = np.concatenate(ys); cls = np.concatenate(cl); clean = np.concatenate(ks); trm = np.concatenate(trf)
        coef = fit(X[clean], y[clean])
        p = X @ coef
        names = np.array(names)
        fits[split] = (coef, names)
        print("  %s: fit on %d undisturbed ticks; R^2 (against e = 0): all %.3f, with traffic %.3f, without %.3f" % (
            "per source (line sweep, swerve, steps)" if split else "one reference speed", clean.sum(), r2(y[clean], p[clean]),
            r2(y[clean & trm], p[clean & trm]) if (clean & trm).any() else np.nan,
            r2(y[clean & ~trm], p[clean & ~trm]) if (clean & ~trm).any() else np.nan))
        groups = ["line sweep", "swerve", "steps", "corner", "const"] if split else ["reference", "corner", "const"]
        for g in groups:
            gm = names == g
            pg = X[:, gm] @ coef[gm]
            # covariance share: sum p_g y / sum y^2 (the groups add up to the model's R^2)
            sh = lambda mm: (pg[mm] * y[mm]).sum() / max((y[mm] ** 2).sum(), 1e-12)
            line = "    %-11s share of e^2: undisturbed with traffic %5.1f %%, without %5.1f %%" % (
                g, 100 * sh(clean & trm) if (clean & trm).any() else np.nan, 100 * sh(clean & ~trm) if (clean & ~trm).any() else np.nan)
            if g not in ("corner", "const"):
                line += "; response per m/s (s, per 0.1 s back): %s; sum %+.3f s" % (" ".join("%+.3f" % (x * 0.1) for x in coef[gm]), coef[gm].sum() * 0.1)
            print(line)
        cm = names == "corner"
        print("    corner: %+.3f m per grip share now, %+.3f m 0.5 s before (+ = right in a left corner: wide); const %+.3f m" % (
            coef[cm][0], coef[cm][1], coef[names == "const"][0]))
        if split:
            continue
        # shares of the squared error per class, with the model's part
        print("  shares of the squared error (sum e^2) and of the ticks with |e| > 0.5 m, per class (model: one reference speed):")
        for tf, nm in [(True, "with traffic"), (False, "without traffic")]:
            m0 = trm == tf
            if not m0.any():
                continue
            tot = (y[m0] ** 2).sum(); big = (np.abs(y[m0]) > 0.5).sum()
            print("    %s: %d ticks, rms %.3f m, %d ticks over 0.5 m" % (nm, m0.sum(), np.sqrt((y[m0] ** 2).mean()), big))
            for c in ["nominal", "front at its limit (0.5 s after)", "contact racer (1 s after)", "contact traffic (1 s after)",
                      "flight / landing (1 s after)", "gravel / exit (1 s after)", "crash/spin/recovery (2 s after)"]:
                mm = m0 & (cls == c)
                if not mm.any():
                    continue
                e2 = (y[mm] ** 2).sum(); ex = (p[mm] * y[mm]).sum()
                print("      %-34s ticks %5.1f %%  e^2 %5.1f %%  of it the model %5.1f %%  |e|>0.5 m %5.1f %%" % (
                    c, 100.0 * mm.sum() / m0.sum(), 100.0 * e2 / tot, 100.0 * ex / tot, 100.0 * (np.abs(y[mm]) > 0.5).sum() / max(big, 1)))
        print("  undisturbed ticks by the reference's lateral speed |rdot| (m/s, its last 0.1 s, steps included): rms e, mean e x sign(rdot)")
        rd = X[:, names == "reference"][:, 0]
        for lo, hi in [(0, 0.5), (0.5, 1), (1, 2), (2, 3), (3, 5), (5, 99)]:
            for tf in (True, False):
                mm = clean & (trm == tf) & (np.abs(rd) >= lo) & (np.abs(rd) < hi)
                if mm.any():
                    print("    %3.1f ... %4.1f %-8s: %6d ticks, rms e %.3f, e x sign %+.3f, model %+.3f" % (lo, hi, "traffic" if tf else "none",
                          mm.sum(), np.sqrt((y[mm] ** 2).mean()), (y[mm] * np.sign(rd[mm])).mean(), (p[mm] * np.sign(rd[mm])).mean()))
    allr = [r for k, rs in races.items() for r in rs]
    # the feed-forward of the swerve against the reference's own shape (the shift's second derivative from 0 to 0.5 s ahead)
    print("  the swerve's feed-forward (dbg kff - the line's curvature) against the shift's curvature ahead (ra), |that| > 0.002 1/m:")
    for nm, f in [("racecraft path", lambda r: r["rc_on"] == 1), ("merge (rejoin)", lambda r: (r["rc_on"] == 0) & (r["rjlen"] > 0)),
                  ("lazy line", lambda r: (r["rc_on"] == 0) & (r["rjlen"] == 0) & (r["lazy"] == 1))]:
        A, B = [], []
        for r in allr:
            m = r["base"] & r["clean"] & f(r) & (r["v"] > 15)
            ds = 1.25 * r["v"][m] * 0.25
            s0 = (r["ref_s"] - r["line_s"])[m]
            A.append(-(r["ra2"][m] - 2 * r["ra1"][m] + s0) / ds ** 2); B.append((r["kff"] - r["kline_ff"])[m])
        A = np.concatenate(A); B = np.concatenate(B)
        big = np.abs(A) > 0.002
        if big.sum() > 10:
            print("    %-15s %6d ticks: fed forward / shape: slope %.2f, median %.2f" % (nm, big.sum(), (A[big] * B[big]).sum() / (A[big] ** 2).sum(),
                  np.median(B[big] / A[big])))
    ua = np.concatenate([np.abs(r["use_act"][r["base"] & r["clean"]]) for r in allr])
    uf = np.concatenate([np.abs(r["use_ff"][r["base"] & r["clean"]]) for r in allr])
    print("  grip use |k| v^2 / lateral limit, undisturbed: the feed-forward asks p50 %.2f p90 %.2f p99 %.2f, the car does p50 %.2f p90 %.2f p99 %.2f" % (
        pct(uf, 50), pct(uf, 90), pct(uf, 99), pct(ua, 50), pct(ua, 90), pct(ua, 99)))
    # --- 4. decisions ---
    pred = dec_report(decs, traffic, races, fits[False])
    # --- 5. episodes ---
    if outs:
        ep_report(outs, races, fits[False], pred)


def ma(x, w):
    return np.convolve(x, np.ones(w) / w, mode="same")


def law_report(races, traffic):
    """The steering law (AiDriver.inputs): kd = kff + 2 (err - L sin psi) / L^2 with L the pursuit's look-ahead, so
    err = L^2/2 (kd - kff) + L sin psi exactly. A curvature the car is off by turns into L^2/2 of offset. Parts, averaged
    over 0.5 s (the identity holds for the averages): the car not turning as wanted (L^2/2 (kd - kact)), the rest
    (L^2/2 (kact - kff): the feed-forward against the curvature the car really needs, and the heading's transients) and
    L sin psi. And the swerve's own feed-forward against its shape (ra): the offset its deficit asks for."""
    print("\n3c. The steering law: err = L^2/2 (kd - kff) + L sin psi (L = 5 + 0.625 v, 8 ... 55 m)")
    W = 15
    for tf, nm in [(True, "with traffic"), (False, "without traffic")]:
        B = {}
        for k, rs in races.items():
            if traffic(k) != tf:
                continue
            for r in rs:
                m = (r["ground"] == 1) & (r["fin"] == 0) & (r["v"] > 15) & (r["crashed"] == 0) & (r["spin"] == 0) & (r["catch"] == 0) & r["cont"]
                v = np.abs(r["v"]); L = np.clip(5 + 0.625 * v, 8, 55); H = L * L / 2
                ds = 1.25 * np.maximum(v, 1.0) * 0.25
                s0 = r["ref_s"] - r["line_s"]
                kshape = -(r["ra2"] - 2 * r["ra1"] + s0) / ds ** 2
                ksw = r["kff"] - r["kline_ff"]
                parts = dict(err=r["err"], resp=H * (r["kd"] - r["kact"]), rest=H * (r["kact"] - r["kff"]), head=L * np.sin(r["psi"]),
                             ident=H * (r["kd"] - r["kff"]) + L * np.sin(r["psi"]), sw=H * (kshape - ksw), H=H,
                             path=(r["rc_on"] == 1).astype(float), v=v)
                mm = ma(m.astype(float), W) > 0.999
                for kk, x in parts.items():
                    B.setdefault(kk, []).append(ma(np.where(m, np.nan_to_num(x), 0.0), W)[mm])
        if not B:
            continue
        B = {k: np.concatenate(x) for k, x in B.items()}
        e = B["err"]
        print("  %s (%d ticks, 0.5 s averages): identity residual rms %.3f m; e rms %.3f; L^2/2 median %.0f m (per 0.001 1/m of "
              "curvature off: %.2f m)" % (nm, len(e), np.sqrt(((B["ident"] - e) ** 2).mean()), np.sqrt((e ** 2).mean()), np.median(B["H"]),
                                          np.median(B["H"]) * 0.001))
        for kk, lab in [("resp", "the car does not turn as wanted: L^2/2 (kd - kact)"), ("rest", "feed-forward / heading transients: L^2/2 (kact - kff)"),
                        ("head", "heading: L sin psi")]:
            x = B[kk]
            print("    %-55s rms %.3f m, share of e^2 %+5.1f %%" % (lab, np.sqrt((x ** 2).mean()), 100 * (x * e).sum() / (e ** 2).sum()))
        pm = B["path"] > 0.999
        x = B["sw"][pm]; y = e[pm]
        if pm.sum() > 100:
            sl = (x * y).sum() / (x * x).sum()
            print("    on a racecraft path: the swerve's feed-forward deficit, L^2/2 (shape - fed forward) (0.25 s ahead), rms %.3f m; "
                  "e against it: slope %.2f, R^2 %.3f, share of e^2 %+.1f %%" % (np.sqrt((x ** 2).mean()), sl, r2(y, sl * x),
                                                                                 100 * (x * y).sum() / (y ** 2).sum()))
        for lo, hi in [(15, 30), (30, 45), (45, 60), (60, 99)]:
            mv = (B["v"] >= lo) & (B["v"] < hi)
            if mv.any():
                print("    v %2d ... %2d m/s: e rms %.3f, the car not turning as wanted rms %.3f, L^2/2 %.0f m" % (
                    lo, hi, np.sqrt((e[mv] ** 2).mean()), np.sqrt((B["resp"][mv] ** 2).mean()), np.median(B["H"][mv])))


def model_pred(r, fitn):
    coef, names = fitn
    X, _, ok = design(r, False)
    p = X @ coef
    p[~ok] = np.nan
    return p


def dec_report(decs, traffic, races, fitn):
    print("\n4. The model run of each decision against the real car (lateral: real - run at the same time, + = right; m)")
    allD = []
    keys = []
    for key, fn in decs:
        c = load(fn)
        if len(c["tick"]) == 0:
            continue
        rs = {int(r["i"][0]): r for r in races.get(key, [])}
        # join: the tracking error at the decision and at the run's steps, its history (known at the decision)
        n = len(c["tick"])
        c["trf"] = np.full(n, 1.0 if traffic(key) else 0.0)
        c["rid"] = np.full(n, float(len(keys)))
        keys.append(key)
        for nm in ["e_now", "e_d", "rd_h", "use", "ok"] + ["e%d" % j for j in range(9)]:
            c[nm] = np.full(n, np.nan)
        for k in range(n):
            r = rs.get(int(c["i"][k]))
            if r is None:
                continue
            t = int(c["tick"][k])
            q = np.searchsorted(r["tick"], t)
            if q >= len(r["tick"]) or r["tick"][q] != t or q < 6:
                continue
            c["e_now"][k] = r["e"][q]
            c["e_d"][k] = (r["e"][q] - r["e"][q - 3]) * 10.0 if r["tick"][q - 3] == t - 3 else np.nan
            rd = np.nan_to_num(r["rdot"][q - 5:q + 1]) + r["step"][q - 5:q + 1] * TICK
            c["rd_h"][k] = rd.mean()
            c["use"][k] = r["use_line"][q]
            c["ok"][k] = 1.0 if (r["clean"][q] and r["base"][q]) else 0.0
            for j in range(9):
                qj = np.searchsorted(r["tick"], t + 1 + 6 * j)
                if qj < len(r["tick"]) and r["tick"][qj] == t + 1 + 6 * j:
                    c["e%d" % j][k] = r["e"][qj]
        allD.append(c)
    D = {k: np.concatenate([c[k] for c in allD]) for k in allD[0]}
    ok = np.isfinite(D["lr8"]) & (D["v0"] > 10)
    for nm, m in [("all", ok), ("traffic in sight", ok & (D["traffic"] == 1)), ("a pass / side plan", ok & (D["plan"] > 0)),
                  ("traffic in sight and a plan", ok & (D["traffic"] == 1) & (D["plan"] > 0))]:
        print("  %s: %d decisions" % (nm, m.sum()))
        for j in [0, 1, 3, 5, 8]:
            dl = (D["lr%d" % j] - D["ds%d" % j])[m]; dx = (D["xr%d" % j] - D["xs%d" % j])[m]; dh = (D["hr%d" % j] - D["hw0"])[m]
            ej = D["e%d" % j][m]; ej = ej[np.isfinite(ej)]
            print("    %.1f s: lateral mean %+.3f rms %.3f p90 %.2f p99 %.2f (of it the tracking error then: rms %.3f) | along mean %+.2f rms %.2f | "
                  "half width %+.3f (p99 %+.3f)" % (0.2 * j, dl.mean(), np.sqrt((dl ** 2).mean()), pct(np.abs(dl), 90), pct(np.abs(dl), 99),
                                                     np.sqrt((ej ** 2).mean()), dx.mean(), np.sqrt((dx ** 2).mean()), dh.mean(), pct(dh, 99)))
    # predicting the tracking error at step j from what the decision knows: the error now and its rate, the reference's
    # speed over the last 0.2 s, the run's own lateral speed ahead (ds), the corner use now
    print("  predicting the tracking error j steps ahead from the decision (undisturbed decisions, v > 10 m/s):")
    m = ok & (D["ok"] == 1) & np.isfinite(D["e_d"])
    res = {}
    for j in [1, 2, 3, 5, 8]:
        y = D["e%d" % j]
        mm = m & np.isfinite(y)
        y = y[mm]
        F2 = feats(D, j, mm)
        F0 = F2[:1]; F1 = F2[:3]
        out = []
        for nm, F in [("error now", F0), ("+ its rate, the reference's speed", F1), ("+ the run's lateral speed ahead, corner", F2)]:
            XX = np.vstack(F).T
            cf = fit(XX, y)
            out.append("%s R^2 %.3f" % (nm, r2(y, XX @ cf)))
            res[j] = cf
        print("    %.1f s (%d): rms %.3f | %s" % (0.2 * j, mm.sum(), np.sqrt((y ** 2).mean()), " | ".join(out)))
        for tf, nm2 in [(1, "with traffic in sight"), (0, "no traffic in sight")]:
            m2 = D["traffic"][mm] == tf
            XX = np.vstack(F2).T
            cf = fit(XX[m2], y[m2])
            print("        %s: R^2 %.3f (the same fit for all: %.3f)" % (nm2, r2(y[m2], XX[m2] @ cf), r2(y[m2], XX[m2] @ res[j])))
    res["D"] = D; res["keys"] = keys
    return res


def feats(D, j, mm):
    """The predictor's features at decisions mm for step j: the error now, its rate, the reference's speed over the last
    0.2 s, the run's lateral speed (ds) over its first step, at step j and the step before, the corner use now, 1."""
    f = lambda a: a[mm]
    vel = lambda a, b: ((D["ds%d" % a] - D["ds%d" % b]) / (0.2 * (a - b)))[mm]
    return [f(D["e_now"]), f(D["e_d"]), f(D["rd_h"]), vel(1, 0), vel(j, j - 1) if j > 1 else vel(1, 0),
            vel(j - 1, j - 2) if j > 1 else vel(1, 0), f(D["use"]), np.ones(int(np.sum(mm)))]


def ep_report(outs, races, fitn, pred):
    print("\n5. Hard episodes (--whynot) against the tracking error")
    eps = []
    for fn in outs:
        base = os.path.basename(fn)
        m = re.match(r"out_(\w+?)_([A-Z]{2}\d)_s(-?\d+)_l(\d+)\.txt", base)
        if not m:
            continue
        for line in open(fn, encoding="utf-8", errors="replace"):
            if "whynot track=" not in line:
                continue
            kv = dict(re.findall(r"(\w+)=(\S+)", line.split("|")[0]))
            eps.append(kv)
    print("  %d hard episodes" % len(eps))
    if not eps:
        return
    preds = {}
    rows = []
    for kv in eps:
        key = None
        for k in races:
            if k[1] == kv["track"] and k[2] == int(kv["seed"]) and k[3] == int(kv["late"]) and not k[0].endswith("no"):
                key = k
        if key is None:
            continue
        ci = CARS.index(kv["racer"])
        rr = [r for r in races[key] if int(r["i"][0]) == ci]
        if not rr:
            continue
        r = rr[0]
        pk = (key, ci)
        if pk not in preds:
            preds[pk] = model_pred(r, fitn)
        pm = preds[pk]
        t0 = int(kv["tick"]); last = float(kv["last"])
        tl = t0 + int(round(last * 30)) if last < 90 else t0
        k = np.searchsorted(r["tick"], tl)
        if k >= len(r["tick"]) or r["tick"][k] != tl:
            continue
        side = kv["side"][:1]
        sg = 1.0 if side == "R" else (-1.0 if side == "L" else 0.0)   # R: the car right of the traffic car: towards = -
        w0 = max(k - 30, 0)
        rd = np.nan_to_num(r["rdot"][w0:k + 1]) + r["step"][w0:k + 1] * TICK
        sd = r["sdot"][w0:k + 1]
        # the decision about 0.6 s and 1 s before the last one: what the predictor of 4. said for the error now
        pr = {}
        D = pred["D"]
        rid = float(pred["keys"].index(key)) if key in pred["keys"] else -1.0
        for lag_j in (3, 5):
            pr[lag_j] = np.nan
            mm = (D["rid"] == rid) & (D["i"] == ci) & (D["tick"] >= tl - 1 - 6 * lag_j - 2) & (D["tick"] <= tl - 1 - 6 * lag_j) & np.isfinite(D["e_d"])
            if mm.any():
                F = np.vstack(feats(D, lag_j, mm)).T[-1]
                pr[lag_j] = -sg * float(F @ pred[lag_j])
        # the offset towards the car at the last decision built up over the last 1.5 s: per tick its change, put down to the
        # tick's cause (the reference's steps within a tick apart), and what it was 1.5 s before
        q0 = max(k - 45, 1)
        contrib = {"already 1.5 s before": -sg * r["e"][q0 - 1], "steps of the reference": 0.0}
        for q in range(q0, k + 1):
            if r["tick"][q] != r["tick"][q - 1] + 1:
                contrib["already 1.5 s before"] += -sg * (r["e"][q] - r["e"][q - 1])
                continue
            de = -sg * (r["e"][q] - r["e"][q - 1])
            stp = sg * r["step"][q]
            contrib["steps of the reference"] += stp
            contrib[r["cause"][q]] = contrib.get(r["cause"][q], 0.0) + de - stp
        rows.append(dict(contrib=contrib, cause=kv["cause"], dir=kv["dir"], side=side, tow=-sg * r["e"][k], towp=-sg * pm[k], cc=float(kv["cc"]),
                         rtow=-sg * rd[-15:].mean(), stow=-sg * np.nanmean(sd[-15:]) if np.isfinite(sd[-15:]).any() else np.nan,
                         cr=bool(r["lcr"][k] < 30), ct=bool(r["lct"][k] < 30), air=bool((r["ground"][w0:k + 1] == 0).any()),
                         sat=bool((((r["ffl"][w0:k + 1].astype(int) & 4) != 0) | (r["capped"][w0:k + 1] == 1) | (r["us"][w0:k + 1] > 0)).any()),
                         grav=bool((r["surface"][w0:k + 1] != 0).any()), hwd=r["hw_road"][k] - r["hw"][max(k - 15, 0)], v=r["v"][k],
                         track=kv["track"], seed=kv["seed"], late=kv["late"], tick=t0, racer=kv["racer"], T=kv["T"], tl=tl,
                         rc=bool(r["rc_on"][k] == 1), rj=bool(r["rjlen"][k] > 0), clean=bool(r["clean"][k]),
                         steps=-sg * r["step"][w0:k + 1].sum(), use=r["use_line"][k], p3=pr[3], p5=pr[5]))
    print("  matched with their tick rows: %d" % len(rows))
    for cause in ["exec", "speed", "all"]:
        for d in ["onc", "own"]:
            R = [x for x in rows if (cause == "all" or x["cause"] == cause) and x["dir"] == d]
            if not R:
                continue
            a = lambda f: np.array([f(x) for x in R], dtype=float)
            tow = a(lambda x: x["tow"]); towp = a(lambda x: x["towp"]); cc = a(lambda x: x["cc"])
            fin = np.isfinite(towp)
            big = (tow > 0.3) & fin
            print("  %s / %s: %d; offset towards the car at the last decision: median %+.2f m (> the run's clearance in %d); the model "
                  "of 3. (the reference's motion) predicts median %+.2f m, at least half of the offset in %d of %d with more than 0.3 m "
                  "(sum over them: %.0f %% of the offset)" % (
                      cause, d, len(R), np.median(tow), int((tow > cc).sum()), np.nanmedian(towp), int((big & (towp >= 0.5 * tow)).sum()),
                      int(big.sum()), 100.0 * towp[big].sum() / max(tow[big].sum(), 1e-9)))
            print("      the reference's speed towards the car's side over the last 0.5 s: median %+.2f m/s (swerve part %+.2f; steps over "
                  "1 s %+.2f m); disturbed in the last 1 s: racer contact %d, traffic contact %d, flight %d, front at its limit %d, gravel %d "
                  "(undisturbed now %d); racecraft path %d, merge %d; half width +%.3f m over 0.5 s (median); corner use median %.2f" % (
                      np.nanmedian(a(lambda x: x["rtow"])), np.nanmedian(a(lambda x: x["stow"])), np.median(a(lambda x: x["steps"])),
                      sum(x["cr"] for x in R), sum(x["ct"] for x in R), sum(x["air"] for x in R), sum(x["sat"] for x in R),
                      sum(x["grav"] for x in R), sum(x["clean"] for x in R), sum(x["rc"] for x in R), sum(x["rj"] for x in R),
                      np.median(a(lambda x: x["hwd"])), np.median(np.abs(a(lambda x: x["use"])))))
            # the build-up of the offset by cause (sum over the episodes with more than 0.3 m towards the car)
            Rb = [x for x in R if x["tow"] > 0.3]
            if Rb:
                tot = sum(x["tow"] for x in Rb)
                keys = ["already 1.5 s before", "steps of the reference"] + CAUSES
                dom = {}
                for x in Rb:
                    kk = max(keys, key=lambda c: x["contrib"].get(c, 0.0))
                    dom[kk] = dom.get(kk, 0) + 1
                print("      built up over the last 1.5 s (%d episodes with > 0.3 m, %.1f m in all): %s" % (len(Rb), tot, "; ".join(
                    "%s %+.0f %% (largest part in %d)" % (c, 100.0 * sum(x["contrib"].get(c, 0.0) for x in Rb) / tot, dom.get(c, 0))
                    for c in keys if abs(sum(x["contrib"].get(c, 0.0) for x in Rb)) > 0.005 * tot or dom.get(c, 0))))
            p3 = a(lambda x: x["p3"]); p5 = a(lambda x: x["p5"])
            for nm, pp in [("0.6 s", p3), ("1.0 s", p5)]:
                ff = np.isfinite(pp)
                print("      the predictor of 4. at the decision %s before: median %+.2f m towards (%d of them); it exceeds the run's "
                      "clearance in %d of %d (the real offset does in %d)" % (nm, np.nanmedian(pp), ff.sum(), int((pp[ff] > cc[ff]).sum()), ff.sum(),
                                                                             int((tow[ff] > cc[ff]).sum())))
    print("  examples (exec, the largest offsets towards the car):")
    ex = sorted([x for x in rows if x["cause"] == "exec"], key=lambda x: -x["tow"])[:8]
    for x in ex:
        print("    %s seed %s late %s tick %d (last decision %d) %s T %s %s side %s: offset towards %+.2f (model %+.2f), clearance %.2f, v %.1f, "
              "ref speed towards %+.2f m/s (swerve %+.2f), contact r/t %d/%d, limit %d, flight %d" % (
                  x["track"], x["seed"], x["late"], x["tick"], x["tl"], x["racer"], x["T"], x["dir"], x["side"], x["tow"], x["towp"], x["cc"],
                  x["v"], x["rtow"], x["stow"], x["cr"], x["ct"], x["sat"], x["air"]))
    globals()["_eps"] = rows


if __name__ == "__main__":
    main(sys.argv[1:] or ["."])
