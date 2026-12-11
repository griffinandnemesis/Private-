#!/usr/bin/env python3
"""
Simulator PAC ZONE EA v3.0 (SD_RBR_DBD_EA.mq5) di data M1 export MT5.

Meniru logika EA sedekat mungkin:
  - deteksi control PAC per TF (M1,M2,M3,M5) dengan aturan yang sama (base, leg-out,
    leg-in original/reaction, gugur saat distal tersentuh, pivot, gabung zona)
  - pemilihan pasangan atap/lantai, mode trend (atap/lantai virtual)
  - layer limit, TP tengah, CL candle close di TF zona, SL broker
  - pindah TP ke proximal saat layer terakhir terisi, re-entry setelah TP,
    batas sentuhan, area lebar (lot x0.5 / skip)
Model harga = "1 minute OHLC" MT5: 4 tick per candle (O,L,H,C bila bullish, O,H,L,C bila bearish).
Harga data = BID, ASK = BID + spread kolom <SPREAD>.

Tidak disimulasikan: filter berita (kalender tidak ada), filter jam, rugi harian,
TP_OPPOSING, TOUCH_LAST2, swap, komisi.

Satuan hasil: USD untuk lot dasar 0.01 per layer (1 oz). Dengan mode TAHAN 5000 pips,
lot 0.01 = balance 500 USD, jadi % = USD / 500 * 100.

Pemakaian:
  python3 pac_sim.py data.csv                       # setting default EA
  python3 pac_sim.py data.csv --set InpMinRange=20 --set InpTFList=M3,M5
"""
import argparse, sys, math, json
import numpy as np
import pandas as pd

DEF = dict(
    InpTFList="M1,M2,M3,M5", InpNearMaxPips=0.0, InpTrendSingleSide=True,
    InpZoneMaxDays=1, InpATRPeriod=14, InpBaseMin=1, InpBaseMax=6,
    InpBaseBodyRatio=0.5, InpBaseBodyATR=0.5, InpBaseMaxHeightATR=0.0,
    InpLegBodyATR=0.8, InpLegBodyRatio=0.55, InpLegMaxBars=3, InpLegOutATR=1.0,
    InpLegInATR=1.0, InpRequireBreakout=True, InpAllowReaction=False,
    InpPreferPivot=True, InpRequirePivot=False, InpMergeGapATR=0.5,
    InpZonePick=1, InpUpdateBetterZone=True,
    InpAreaWidePips=100.0, InpWideLotFactor=0.5, InpAreaMaxPips=200.0,
    InpAreaMaxDATRPct=20.0, InpTooWideMode=0, InpMaxTouches=3, InpReuseZone=True,
    InpEntryZonePct=25.0, InpTPPct=50.0, InpCLPct=7.5, InpSLPct=33.5, InpCLMode=0,
    InpSLExtra=0.0, InpMinRange=3.0, InpMaxRange=0.0, InpMinTPDistance=1.0,
    InpTradeSell=True, InpTradeBuy=True, InpLayers=5, InpLayerCoverPct=100.0,
    InpPipSize=0.10, InpDeleteSideOnClose=True, InpCancelAllOnSL=True,
    InpTPShiftEnable=True, InpTPShiftMinLayers=3, InpMaxSpread=0.40,
    InpBaseMaxRangeATR=0.0,   # (baru, belum ada di EA) range 1 candle base maks x ATR, 0 = off
    InpPivotMode=0,           # 0 = pivot dari kunjungan candle (EA v3.0), 1 = pivot dari titik ZigZag
    InpZZDepth=5, InpZZDeviation=2, InpZZBackstep=2,   # setting ZigZag EA asli
    InpPickLastPivot=True,    # mode ZigZag: pilih zona yang disentuh pivot terakhir
    InpSLRiskMult=0.0,
    InpZoneLegWick=False,     # zona ikut wick candle leg-out pertama (seperti EA asli)        # >0: SL = Entry + X * (CL - Entry), seperti EA asli (3.0)
)
TFMIN = {"M1": 1, "M2": 2, "M3": 3, "M4": 4, "M5": 5, "M6": 6, "M10": 10, "M15": 15}
INF = 1 << 60


def parse_val(v, ref):
    if isinstance(ref, bool):
        return v.lower() in ("1", "true", "yes")
    if isinstance(ref, int) and not isinstance(ref, bool):
        return int(float(v))
    if isinstance(ref, float):
        return float(v)
    return v


def load_csv(path):
    df = pd.read_csv(path, sep="\t")
    df.columns = [c.strip("<>").lower() for c in df.columns]
    t = pd.to_datetime(df["date"] + " " + df["time"], format="%Y.%m.%d %H:%M:%S")
    sec = t.to_numpy().astype("datetime64[s]").astype("int64")
    o = df["open"].to_numpy(float); h = df["high"].to_numpy(float)
    l = df["low"].to_numpy(float); c = df["close"].to_numpy(float)
    spr = df["spread"].to_numpy(float) * 0.01
    return sec, o, h, l, c, spr


def sma_atr(h, l, c, n):
    pc = np.concatenate([[c[0]], c[:-1]])
    tr = np.maximum(h, pc) - np.minimum(l, pc)
    tr[0] = h[0] - l[0]
    s = pd.Series(tr).rolling(n, min_periods=1).mean().to_numpy()
    return s


class TF:
    """Bar TF dibentuk dari M1 (selaras awal hari, seperti MT5)."""
    def __init__(self, name, sec, o, h, l, c, atrp):
        k = TFMIN[name]
        self.name, self.k = name, k
        day = sec - sec % 86400
        key = day + ((sec - day) // 60 // k) * k * 60
        brk = np.concatenate([[True], key[1:] != key[:-1]])
        idx = np.cumsum(brk) - 1                   # index bar TF untuk tiap M1
        starts = np.flatnonzero(brk)
        ends = np.concatenate([starts[1:], [len(sec)]])
        self.m1idx = idx
        self.m1start = starts                      # M1 pertama tiap bar TF
        self.T = key[starts]
        self.O = o[starts]
        self.H = np.maximum.reduceat(h, starts)
        self.L = np.minimum.reduceat(l, starts)
        self.C = c[ends - 1]
        self.N = len(starts)
        self.atr = sma_atr(self.H, self.L, self.C, atrp)


class Sim:
    def __init__(self, data, p):
        self.p = p
        sec, o, h, l, c, spr = data
        self.sec, self.o, self.h, self.l, self.c, self.spr = sec, o, h, l, c, spr
        self.n = len(sec)
        self.pip = p["InpPipSize"]
        names = [x.strip().upper() for x in p["InpTFList"].split(",") if x.strip()]
        names = sorted(set(names), key=lambda x: TFMIN[x])
        self.tfs = [TF(nm, sec, o, h, l, c, p["InpATRPeriod"]) for nm in names]
        # D1
        dkey = sec - sec % 86400
        brk = np.concatenate([[True], dkey[1:] != dkey[:-1]])
        self.dayidx = np.cumsum(brk) - 1
        ds = np.flatnonzero(brk); de = np.concatenate([ds[1:], [self.n]])
        self.dayT = dkey[ds]
        dH = np.maximum.reduceat(h, ds); dL = np.minimum.reduceat(l, ds); dC = c[de - 1]
        self.datr = sma_atr(dH, dL, dC, 14)
        self.dcount = np.arange(len(ds)) + 1
        for tf in self.tfs:
            zigzag(tf, p["InpZZDepth"], p["InpZZDeviation"] * 0.01, p["InpZZBackstep"])
        self._build_zones()

    # ------------------------------------------------------------------ deteksi
    def is_base(self, tf, j):
        a = tf.atr[j]
        if a <= 0:
            return False
        rng = tf.H[j] - tf.L[j]
        body = abs(tf.C[j] - tf.O[j])
        if rng <= 0:
            return True
        if self.p["InpBaseMaxRangeATR"] > 0 and rng > self.p["InpBaseMaxRangeATR"] * a:
            return False
        return body / rng <= self.p["InpBaseBodyRatio"] or body <= self.p["InpBaseBodyATR"] * a

    def is_leg(self, tf, j, a, d):
        rng = tf.H[j] - tf.L[j]
        if rng <= 0 or a <= 0:
            return False
        if d > 0 and tf.C[j] <= tf.O[j]:
            return False
        if d < 0 and tf.C[j] >= tf.O[j]:
            return False
        body = abs(tf.C[j] - tf.O[j])
        return body >= self.p["InpLegBodyATR"] * a and body / rng >= self.p["InpLegBodyRatio"]

    def _first_cross(self, m0, lvl, d):
        """index M1 pertama >= m0 yang menyentuh lvl (supply: high>=lvl, demand: low<=lvl)"""
        if m0 >= self.n:
            return INF
        step = 4096
        while m0 < self.n:
            seg = self.h[m0:m0 + step] >= lvl if d < 0 else self.l[m0:m0 + step] <= lvl
            if seg.any():
                return m0 + int(np.argmax(seg))
            m0 += step
            if step < 65536:
                step *= 2
        return INF

    def _build_zones(self):
        p = self.p
        LM = p["InpLegMaxBars"]
        self.cands = []
        for ti, tf in enumerate(self.tfs):
            lst = []
            for e in range(LM + 1, tf.N - 1):
                a = tf.atr[e]
                if a <= 0 or not self.is_base(tf, e):
                    continue
                if self.is_leg(tf, e + 1, a, +1):
                    d = +1
                elif self.is_leg(tf, e + 1, a, -1):
                    d = -1
                else:
                    continue
                s = e
                while e - s + 1 < p["InpBaseMax"] and s - 1 >= 1 and self.is_base(tf, s - 1):
                    s -= 1
                if e - s + 1 < p["InpBaseMin"]:
                    continue
                hi = tf.H[s:e + 1].max(); lo = tf.L[s:e + 1].min()
                if p["InpBaseMaxHeightATR"] > 0 and hi - lo > p["InpBaseMaxHeightATR"] * a:
                    continue
                # leg-out: ambang pertama tercapai pada bar kstar; legEnd per 'last'
                best, legEnd, kstar, legEnds = -1e18, e + 1, None, {}
                for k in range(e + 1, min(tf.N - 1, e + LM) + 1):
                    mv = tf.C[k] - hi if d > 0 else lo - tf.C[k]
                    if mv > best:
                        best, legEnd = mv, k
                    ok = best >= p["InpLegOutATR"] * a and (not p["InpRequireBreakout"] or best > 0)
                    if kstar is None and ok:
                        kstar = k
                    if kstar is not None:
                        legEnds[k] = legEnd
                if kstar is None:
                    continue
                if p["InpZoneLegWick"]:
                    if d > 0:
                        lo = min(lo, tf.L[e + 1])
                    else:
                        hi = max(hi, tf.H[e + 1])
                ls = max(0, s - LM)
                if ls >= s:
                    continue
                up = lo - tf.L[ls:s].min()
                dn = tf.H[ls:s].max() - hi
                if up >= p["InpLegInATR"] * a and up > dn:
                    ind = +1
                elif dn >= p["InpLegInATR"] * a and dn > up:
                    ind = -1
                else:
                    continue
                z = dict(ti=ti, dir=d, hi=hi, lo=lo, s=s, e=e, kstar=kstar, orig=(ind == d),
                         tStart=tf.T[s], tForm=tf.T[e + 1], tBaseEnd=tf.T[e], var={})
                for L, le in legEnds.items():
                    if le not in z["var"]:
                        z["var"][le] = None   # dihitung malas
                z["legEnds"] = legEnds
                lst.append(z)
            lst.sort(key=lambda z: z["kstar"])
            self.cands.append(lst)

    def _variant(self, z, le):
        v = z["var"].get(le)
        if v is not None:
            return v
        tf = self.tfs[z["ti"]]
        if le + 1 < tf.N:
            m0 = tf.m1start[le + 1]
            tAfter = tf.T[le + 1]
        else:
            m0 = self.n; tAfter = tf.T[-1]
        lvl = z["hi"] if z["dir"] < 0 else z["lo"]
        death = self._first_cross(m0, lvl, z["dir"])
        # pivot: kunjungan selesai ke base (bar TF tertutup sebelum bar mati)
        jd = tf.m1idx[death] if death < self.n else tf.N
        j0, j1 = le + 1, min(jd, tf.N)
        piv = np.array([], dtype=int)
        if j1 > j0:
            if z["dir"] < 0:
                inn = tf.H[j0:j1] >= z["lo"]
            else:
                inn = tf.L[j0:j1] <= z["hi"]
            out = ~inn
            if out.any():
                f = int(np.argmax(out))
                tr = np.flatnonzero(inn[:-1] & out[1:]) + 1
                tr = tr[tr > f]
                piv = tr + j0
        # pivot ZigZag: titik swing (Λ untuk supply, V untuk demand) setelah leg-out yang
        # menyentuh base tanpa menembus distal
        if z["dir"] < 0:
            ix, vv, fx = tf.zzH
            m = (ix > le) & (ix < j1) & (vv >= z["lo"]) & (vv < z["hi"])
        else:
            ix, vv, fx = tf.zzL
            m = (ix > le) & (ix < j1) & (vv <= z["hi"]) & (vv > z["lo"])
        v = dict(death=death, tAfter=tAfter, piv=piv, zzi=ix[m], zzf=fx[m])
        z["var"][le] = v
        return v

    # ------------------------------------------------------------------ util harga
    def norm(self, x):
        return round(x * 100) / 100.0



def zigzag(tf, depth, dev, backstep):
    """ZigZag bawaan MT5 (Examples/ZigZag.mq5). Hasil: titik swing high/low beserta bar
    saat titik itu menjadi final (tidak bisa digeser lagi = saat swing lawan pertama muncul)."""
    H, L, N = tf.H, tf.L, tf.N
    hmap = np.zeros(N); lmap = np.zeros(N)
    lastlow = lasthigh = 0.0
    for sh in range(depth - 1, N):
        val = L[sh - depth + 1:sh + 1].min()
        if val == lastlow:
            val = 0.0
        else:
            lastlow = val
            if L[sh] - val > dev:
                val = 0.0
            else:
                for b in range(1, backstep + 1):
                    r = lmap[sh - b]
                    if r != 0 and r > val:
                        lmap[sh - b] = 0.0
        lmap[sh] = val if L[sh] == val else 0.0
        val = H[sh - depth + 1:sh + 1].max()
        if val == lasthigh:
            val = 0.0
        else:
            lasthigh = val
            if val - H[sh] > dev:
                val = 0.0
            else:
                for b in range(1, backstep + 1):
                    r = hmap[sh - b]
                    if r != 0 and r < val:
                        hmap[sh - b] = 0.0
        hmap[sh] = val if H[sh] == val else 0.0
    # pemotongan akhir: selang-seling high / low
    verts = []          # [idx, val, kind(+1 high/-1 low), fixbar]
    state = 0
    for sh in range(N):
        hm, lm = hmap[sh], lmap[sh]
        if state == 0:
            if hm != 0:
                verts.append([sh, H[sh], 1, INF]); state = -1
            if lm != 0:
                verts.append([sh, L[sh], -1, INF]); state = 1
        elif state == 1:     # cari puncak
            if lm != 0 and lm < verts[-1][1] and hm == 0:
                verts[-1] = [sh, lm, -1, INF]
            if hm != 0 and lm == 0:
                verts[-1][3] = sh
                verts.append([sh, hm, 1, INF]); state = -1
        else:                # cari lembah
            if hm != 0 and hm > verts[-1][1] and lm == 0:
                verts[-1] = [sh, hm, 1, INF]
            if lm != 0 and hm == 0:
                verts[-1][3] = sh
                verts.append([sh, lm, -1, INF]); state = 1
    a = np.array(verts, dtype=float).reshape(-1, 4)
    def pick(k):
        m = a[:, 2] == k
        return a[m, 0].astype(int), a[m, 1], np.minimum(a[m, 3], 1e15).astype(np.int64)
    tf.zzH = pick(1); tf.zzL = pick(-1)


def run(data, p, verbose=False):
    S = Sim(data, p)
    sec, O, H, L, C, SPR = S.sec, S.o, S.h, S.l, S.c, S.spr
    pip = S.pip
    nt = len(S.tfs)
    ptr = [0] * nt
    active = [[] for _ in range(nt)]
    used = {-1: set(), 1: set()}
    st = dict(sup=None, dem=None, trend=0, zoneTF=0, far=False, zones=[], force=True,
              needSel=True, detOK=False)
    entryPct, tpPct, clPct, slPct = p["InpEntryZonePct"], p["InpTPPct"], p["InpCLPct"], p["InpSLPct"]
    layers = p["InpLayers"]
    lv = {}
    pend = {-1: {}, 1: {}}          # layer -> order
    pos = []                         # dict(side, px, tp, sl, lot, layer)
    placed = {-1: [False] * layers, 1: [False] * layers}
    done = {-1: False, 1: False}
    sig_placed = None
    plc = {-1: dict(n=0, last=0, entry=0, cl=0, tf=0), 1: dict(n=0, last=0, entry=0, cl=0, tf=0)}
    tpshift = {-1: False, 1: False}
    evt = {-1: False, 1: False}; evtLoss = {-1: False, 1: False}; clHit = {-1: False, 1: False}
    clBar = [None]
    touch = dict(keyS=None, keyB=None, S=0, B=0, blockS=False, blockB=False)
    plans = []; cur_plan = {-1: None, 1: None}
    equity_closed = 0.0
    eq_curve = []
    closes = []

    def tmin(i):
        di = S.dayidx[i]
        mz = p["InpZoneMaxDays"]
        if mz <= 0:
            return 0
        return S.dayT[di - mz] if di - mz >= 0 else 0

    def daily_atr(i):
        di = S.dayidx[i]
        if di - 1 < 0 or S.dcount[di - 1] < 14:
            return 0.0
        return S.datr[di - 1]

    def area_too_wide(aw, i):
        if p["InpAreaMaxPips"] > 0 and aw / pip > p["InpAreaMaxPips"]:
            return True
        d = daily_atr(i)
        if p["InpAreaMaxDATRPct"] > 0 and d > 0 and aw > d * p["InpAreaMaxDATRPct"] / 100.0:
            return True
        return False

    def range_ok(c, f):
        if c <= 0 or f <= 0:
            return True
        r = c - f
        if r <= 0:
            return False
        if p["InpMinRange"] > 0 and r < p["InpMinRange"]:
            return False
        if p["InpMaxRange"] > 0 and r > p["InpMaxRange"]:
            return False
        return True

    # ---------------- deteksi semua TF pada tick (i, harga bid/ask, ekstrem candle berjalan)
    def detect(i, bid, ask, bhi, blo):
        res = []
        tm = tmin(i)
        for ti, tf in enumerate(S.tfs):
            last = tf.m1idx[i] - 1
            lst = S.cands[ti]
            while ptr[ti] < len(lst) and lst[ptr[ti]]["kstar"] <= last:
                active[ti].append(lst[ptr[ti]]); ptr[ti] += 1
            keep = []
            for z in active[ti]:
                if z["tBaseEnd"] < tm:
                    continue
                le = z["legEnds"][min(last, max(z["legEnds"]))]
                v = S._variant(z, le)
                dth = v["death"]
                if dth < i:
                    if max(z["legEnds"]) <= last:
                        continue          # mati permanen
                    keep.append(z); continue
                keep.append(z)
                if dth == i:
                    if (z["dir"] < 0 and bhi >= z["hi"]) or (z["dir"] > 0 and blo <= z["lo"]):
                        continue
                if z["dir"] < 0 and z["hi"] <= ask:
                    continue
                if z["dir"] > 0 and z["lo"] >= bid:
                    continue
                pv = int(np.searchsorted(v["piv"], last, side="right"))
                plast = 0
                if p["InpPivotMode"] == 1:
                    mk = v["zzf"] <= last
                    pv = int(mk.sum())
                    plast = int(v["zzi"][mk].max()) if pv else -1
                res.append(dict(ti=ti, tf=tf, dir=z["dir"], hi=z["hi"], lo=z["lo"], orig=z["orig"],
                                piv=pv, plast=plast, tForm=z["tForm"], tStart=z["tStart"], tAfter=v["tAfter"],
                                atr=tf.atr[last] if last >= 0 else 0))
            active[ti] = keep
        return res

    def zone_alive(z, i, bid, ask, bhi, blo):
        if z is None:
            return False
        if z["tForm"] in used[z["dir"]]:
            return False
        key = ("alive", z["ti"], z["tAfter"], z["hi"], z["lo"], z["dir"])
        dth = cache.get(key)
        if dth is None:
            tf = S.tfs[z["ti"]]
            jb = int(np.searchsorted(tf.T, z["tAfter"], side="right")) - 1
            m0 = tf.m1start[max(jb, 0)]
            dth = S._first_cross(m0, z["hi"] if z["dir"] < 0 else z["lo"], z["dir"])
            cache[key] = dth
        if dth < i:
            return False
        if dth == i and ((z["dir"] < 0 and bhi >= z["hi"]) or (z["dir"] > 0 and blo <= z["lo"])):
            return False
        if z["dir"] < 0 and bid >= z["hi"]:
            return False
        if z["dir"] > 0 and ask <= z["lo"]:
            return False
        return True

    def zdist(z, bid, ask):
        return (z["lo"] - ask) if z["dir"] < 0 else (bid - z["hi"])

    def pick_side(ti, d, bid, ask):
        zs = [z for z in st["zones"] if z["ti"] == ti and z["dir"] == d and
              (z["orig"] or p["InpAllowReaction"]) and z["tForm"] not in used[d]]
        anyPiv = any(z["piv"] > 0 for z in zs)
        needPiv = p["InpRequirePivot"] or (p["InpPreferPivot"] and anyPiv)
        best = None
        for z in zs:
            if needPiv and z["piv"] <= 0:
                continue
            if d < 0 and z["hi"] <= ask:
                continue
            if d > 0 and z["lo"] >= bid:
                continue
            if best is None:
                best = z; continue
            if p["InpPivotMode"] == 1 and p["InpPickLastPivot"] and z["plast"] != best["plast"]:
                if z["plast"] > best["plast"]:
                    best = z
                continue
            if p["InpZonePick"] == 1:
                if zdist(z, bid, ask) < zdist(best, bid, ask):
                    best = z
            elif z["tForm"] > best["tForm"]:
                best = z
        if best is None:
            return None
        out = dict(best)
        gap = p["InpMergeGapATR"] * best["atr"]
        if p["InpMergeGapATR"] > 0 and gap > 0:
            usedz = {id(best)}
            changed = True
            while changed:
                changed = False
                for z in zs:
                    if id(z) in usedz:
                        continue
                    if z["lo"] > out["hi"] + gap or z["hi"] < out["lo"] - gap:
                        continue
                    usedz.add(id(z)); changed = True
                    if d < 0 and z["hi"] > out["hi"]:
                        out["tAfter"] = z["tAfter"]
                    if d > 0 and z["lo"] < out["lo"]:
                        out["tAfter"] = z["tAfter"]
                    out["hi"] = max(out["hi"], z["hi"]); out["lo"] = min(out["lo"], z["lo"])
                    out["tStart"] = min(out["tStart"], z["tStart"]); out["piv"] = max(out["piv"], z["piv"])
        return out

    def pair_ok(c, f, bid, ask, i):
        if c <= 0 or f <= 0 or c <= f:
            return False
        if not range_ok(c, f):
            return False
        if bid >= c or ask <= f:
            return False
        if p["InpTooWideMode"] == 0 and area_too_wide((c - f) * entryPct / 100.0, i):
            return False
        return True

    def is_near(c, f, bid, ask):
        if p["InpNearMaxPips"] <= 0:
            return True
        depth = (c - f) * entryPct / 100.0
        dS = max(0.0, (c - depth) - ask); dB = max(0.0, bid - (f + depth))
        return min(dS, dB) / pip <= p["InpNearMaxPips"]

    def select_pair(i, bid, ask):
        best = first = None; trend = 0
        for ti in range(nt):
            s = pick_side(ti, -1, bid, ask); d = pick_side(ti, 1, bid, ask)
            c = s["hi"] if s else 0; f = d["lo"] if d else 0
            if not pair_ok(c, f, bid, ask, i):
                continue
            if first is None:
                first = (s, d, ti)
            if is_near(c, f, bid, ask):
                best = (s, d, ti); break
        near = True
        if best is None and first is not None:
            best = first; near = False
        if best is None and p["InpTrendSingleSide"]:
            for ti in range(nt):
                s = pick_side(ti, -1, bid, ask); d = pick_side(ti, 1, bid, ask)
                if (s is None) == (d is None):
                    continue
                z = s if s else d
                hgt = (z["hi"] - z["lo"]) * 100.0 / entryPct
                c = z["hi"] if s else z["lo"] + hgt
                f = z["hi"] - hgt if s else z["lo"]
                if not pair_ok(c, f, bid, ask, i):
                    continue
                best = (s, d, ti); trend = -1 if s else 1; near = is_near(c, f, bid, ask)
                break
        if best is None:
            st["sup"] = st["dem"] = None; st["trend"] = 0; st["far"] = False
            return
        st["sup"], st["dem"], st["zoneTF"] = best[0], best[1], best[2]
        st["trend"] = trend; st["far"] = not near

    def area_touches(z, level, side, last):
        tf = z["tf"]
        j0 = int(np.searchsorted(tf.T, z["tAfter"], side="right")) - 1
        j0 = max(j0, 0)
        if last < j0:
            return 0
        inn = tf.H[j0:last + 1] >= level if side < 0 else tf.L[j0:last + 1] <= level
        out = ~inn
        if not out.any():
            return 0
        f = int(np.argmax(out))
        tr = np.flatnonzero(inn[:-1] & out[1:]) + 1
        return int((tr > f).sum())

    def compute_levels(i, newbar):
        sup, dem = st["sup"], st["dem"]
        ceil_ = sup["hi"] if sup else 0.0
        floor_ = dem["lo"] if dem else 0.0
        virtC = virtF = False
        if st["trend"] > 0 and dem and floor_ > 0:
            ceil_ = S.norm(floor_ + (dem["hi"] - dem["lo"]) * 100.0 / entryPct); virtC = True
        if st["trend"] < 0 and sup and ceil_ > 0:
            floor_ = S.norm(ceil_ - (sup["hi"] - sup["lo"]) * 100.0 / entryPct); virtF = True
        trendEff = 1 if virtC else (-1 if virtF else 0)
        lv.clear()
        lv.update(valid=False, basic=False, trend=trendEff)
        if ceil_ <= 0 or floor_ <= 0 or ceil_ <= floor_:
            return
        rng = ceil_ - floor_
        depth = rng * entryPct / 100.0
        tooWide = area_too_wide(depth, i)
        half = tooWide and p["InpTooWideMode"] == 1
        wf = p["InpWideLotFactor"] if (p["InpAreaWidePips"] > 0 and p["InpWideLotFactor"] > 0 and depth / pip > p["InpAreaWidePips"]) else 1.0
        tpm = S.norm(floor_ + rng * tpPct / 100.0)
        startD = depth * (0.5 if half else 1.0)
        spreadD = startD * p["InpLayerCoverPct"] / 100.0
        sp, bp = [], []
        for k in range(layers):
            fr = 0.0 if layers == 1 else k / (layers - 1)
            sp.append(S.norm(ceil_ - startD + spreadD * fr)); bp.append(S.norm(floor_ + startD - spreadD * fr))
        lv.update(basic=True, ceil=ceil_, floor=floor_, rng=rng, depth=depth, tpS=tpm, tpB=tpm,
                  clS=S.norm(ceil_ + rng * clPct / 100), clB=S.norm(floor_ - rng * clPct / 100),
                  slS=S.norm(ceil_ + rng * slPct / 100 + p["InpSLExtra"]),
                  slB=S.norm(floor_ - rng * slPct / 100 - p["InpSLExtra"]),
                  sp=sp, bp=bp, wf=wf, half=half)
        if p["InpSLRiskMult"] > 0:
            lv["slS"] = S.norm(sp[0] + p["InpSLRiskMult"] * (lv["clS"] - sp[0]))
            lv["slB"] = S.norm(bp[0] - p["InpSLRiskMult"] * (bp[0] - lv["clB"]))
        # sentuhan
        if p["InpMaxTouches"] > 0:
            ks = (sup["ti"], sup["tAfter"], sp[0]) if sup else None
            kb = (dem["ti"], dem["tAfter"], bp[0]) if dem else None
            if ks != touch["keyS"] or newbar:
                touch["keyS"] = ks
                touch["S"] = area_touches(sup, sp[0], -1, sup["tf"].m1idx[i] - 1) if sup else 0
            if kb != touch["keyB"] or newbar:
                touch["keyB"] = kb
                touch["B"] = area_touches(dem, bp[0], 1, dem["tf"].m1idx[i] - 1) if dem else 0
            touch["blockS"] = touch["S"] >= p["InpMaxTouches"]
            touch["blockB"] = touch["B"] >= p["InpMaxTouches"]
        else:
            touch["blockS"] = touch["blockB"] = False
        if not range_ok(ceil_, floor_):
            return
        if tooWide and p["InpTooWideMode"] == 0:
            return
        if st["far"]:
            return
        chkS, chkB = trendEff <= 0, trendEff >= 0
        if (chkS and sp[0] - tpm < p["InpMinTPDistance"]) or (chkB and tpm - bp[0] < p["InpMinTPDistance"]):
            return
        lv["valid"] = True
        lv["sig"] = (ceil_, floor_, tpm, trendEff, half, wf)
        lv["type"] = "TREND" if trendEff else "NORMAL"
        lv["tfname"] = S.tfs[st["zoneTF"]].name

    def delete_pend(side):
        for sd in ([-1, 1] if side == 0 else [side]):
            pend[sd].clear()

    def mark_done(side):
        placed[side] = [True] * layers; done[side] = True

    def close_pos(pp, price, reason, i):
        nonlocal equity_closed
        pnl = (price - pp["px"]) * pp["side"] * pp["lot"]
        equity_closed += pnl
        pl = cur_plan[pp["side"]]
        if pl is not None:
            pl["pnl"] += pnl; pl["reason"] = reason; pl["mv"] += (price - pp["px"]) * pp["side"]
        closes.append((sec[i], pp["side"], pnl, reason))
        pos.remove(pp)
        evt[pp["side"]] = True
        if reason == "sl":
            evtLoss[pp["side"]] = True
        if not any(q["side"] == pp["side"] for q in pos):
            if pl is not None:
                pl["tclose"] = sec[i]
                plans.append(pl)
            cur_plan[pp["side"]] = None

    def side_closed(side, loss, shifted):
        z = st["sup"] if side < 0 else st["dem"]
        if loss or shifted or not p["InpReuseZone"]:
            if z is not None:
                used[side].add(z["tForm"])
            mark_done(side)
            if p["InpDeleteSideOnClose"]:
                delete_pend(side)
            if loss and p["InpCancelAllOnSL"]:
                delete_pend(0); mark_done(-side)
        else:
            delete_pend(side)
            placed[side] = [False] * layers; done[side] = False
        st["force"] = True

    def place_side(side, i, bid, ask):
        if not lv.get("basic"):
            return
        if side < 0 and not p["InpTradeSell"]:
            return
        if side > 0 and not p["InpTradeBuy"]:
            return
        if done[side]:
            return
        if (side < 0 and lv["trend"] > 0) or (side > 0 and lv["trend"] < 0):
            return
        if (side < 0 and touch["blockS"]) or (side > 0 and touch["blockB"]):
            return
        sl = lv["slS"] if side < 0 else lv["slB"]
        if p["InpCLMode"] == 2:
            sl = lv["clS"] if side < 0 else lv["clB"]
        tp = lv["tpS"] if side < 0 else lv["tpB"]
        pxs = lv["sp"] if side < 0 else lv["bp"]
        for k in range(layers):
            if placed[side][k]:
                continue
            px = pxs[k]
            if side < 0:
                if px - bid <= 0 or sl - px <= 0 or px - tp <= 0:
                    continue
            else:
                if ask - px <= 0 or px - sl <= 0 or tp - px <= 0:
                    continue
            pend[side][k] = dict(side=side, px=px, tp=tp, sl=sl, lot=lv["wf"], layer=k)
            placed[side][k] = True
            plc[side].update(n=layers, last=pxs[-1], entry=pxs[0],
                             cl=lv["clS"] if side < 0 else lv["clB"], tf=st["zoneTF"],
                             meta=dict(type=lv["type"], tf=lv["tfname"], rng=lv["rng"]))

    cache = {}
    for i in range(S.n):
        o, h, l, c, spr = O[i], H[i], L[i], C[i], SPR[i]
        path = (o, l, h, c) if c > o else (o, h, l, c)
        bhi = blo = o
        for k, bid in enumerate(path):
            ask = bid + spr
            bhi = max(bhi, bid); blo = min(blo, bid)
            # ---- eksekusi order & stop di tick ini
            if k > 0:
                for side in (-1, 1):
                    for lay in list(pend[side].keys()):
                        od = pend[side][lay]
                        hit = (bid >= od["px"]) if side < 0 else (ask <= od["px"])
                        if hit:
                            del pend[side][lay]
                            if cur_plan[side] is None:
                                m = plc[side].get("meta", {})
                                cur_plan[side] = dict(side=side, n=0, pnl=0.0, mv=0.0, reason="",
                                                      topen=sec[i], **m)
                            cur_plan[side]["n"] += 1
                            pos.append(dict(od, new=True))
                for pp in list(pos):
                    if pp.pop("new", False):
                        continue
                    if pp["side"] > 0:
                        if bid >= pp["tp"]:
                            close_pos(pp, pp["tp"], "tp", i)
                        elif bid <= pp["sl"]:
                            close_pos(pp, pp["sl"], "sl", i)
                    else:
                        if ask <= pp["tp"]:
                            close_pos(pp, pp["tp"], "tp", i)
                        elif ask >= pp["sl"]:
                            close_pos(pp, pp["sl"], "sl", i)
            else:
                for pp in pos:
                    pp.pop("new", None)
            newbar = (k == 0)
            posS = sum(1 for q in pos if q["side"] < 0); posB = len(pos) - posS
            # ---- CheckCutLoss (candle close di TF zona)
            if p["InpCLMode"] in (0, 1):
                for side in (-1, 1):
                    cnt = posS if side < 0 else posB
                    if cnt == 0 or plc[side]["cl"] <= 0:
                        continue
                    tf = S.tfs[plc[side]["tf"]]
                    hitcl = False
                    if p["InpCLMode"] == 1:
                        hitcl = (ask >= plc[side]["cl"]) if side < 0 else (bid <= plc[side]["cl"])
                    else:
                        j = tf.m1idx[i]
                        nb = (k == 0 and tf.m1start[j] == i)
                        if nb and j >= 1:
                            cl1 = tf.C[j - 1]
                            hitcl = cl1 > plc[side]["cl"] if side < 0 else cl1 < plc[side]["cl"]
                    if hitcl:
                        clHit[side] = True
                        for pp in [q for q in pos if q["side"] == side]:
                            close_pos(pp, ask if side < 0 else bid, "cl", i)
            posS = sum(1 for q in pos if q["side"] < 0); posB = len(pos) - posS
            # ---- ProcessEvents
            for side in (-1, 1):
                cnt = posS if side < 0 else posB
                if evt[side] and cnt == 0:
                    side_closed(side, evtLoss[side] or clHit[side], tpshift[side])
                    evt[side] = evtLoss[side] = clHit[side] = False
            # ---- TP shift
            if p["InpTPShiftEnable"]:
                for side in (-1, 1):
                    cnt = posS if side < 0 else posB
                    if cnt == 0:
                        tpshift[side] = False; continue
                    n_, last_, ent_ = plc[side]["n"], plc[side]["last"], plc[side]["entry"]
                    if n_ <= p["InpTPShiftMinLayers"] or n_ < 2:
                        continue
                    if not tpshift[side]:
                        tol = max(abs(last_ - ent_) / (n_ - 1) * 0.5, 0.05)
                        if any(q["side"] == side and (q["layer"] == n_ - 1 or
                               (side < 0 and q["px"] >= last_ - tol) or (side > 0 and q["px"] <= last_ + tol))
                               for q in pos):
                            tpshift[side] = True
                        else:
                            continue
                    for pp in [q for q in pos if q["side"] == side]:
                        if abs(pp["tp"] - ent_) < 0.005:
                            continue
                        if (side < 0 and ask <= ent_) or (side > 0 and bid >= ent_):
                            close_pos(pp, ask if side < 0 else bid, "shift", i)
                        else:
                            pp["tp"] = ent_
                posS = sum(1 for q in pos if q["side"] < 0); posB = len(pos) - posS
            exposure = (posS + posB) > 0
            # ---- UpdateAutoZones
            if not exposure:
                dead = ((st["sup"] is not None and not zone_alive(st["sup"], i, bid, ask, bhi, blo)) or
                        (st["dem"] is not None and not zone_alive(st["dem"], i, bid, ask, bhi, blo)))
                if newbar or st["force"] or dead:
                    st["zones"] = detect(i, bid, ask, bhi, blo)
                    st["force"] = False; st["detOK"] = True; st["needSel"] = True
                if st["needSel"]:
                    st["needSel"] = False
                    if p["InpUpdateBetterZone"] or dead or (st["sup"] is None and st["dem"] is None):
                        select_pair(i, bid, ask)
            compute_levels(i, newbar)
            # ---- AutoEngine
            penS, penB = len(pend[-1]), len(pend[1])
            if not lv["valid"]:
                if not exposure and sig_placed is not None:
                    delete_pend(0); sig_placed = None
                continue
            if touch["blockS"] and posS == 0 and penS > 0:
                delete_pend(-1)
            if touch["blockB"] and posB == 0 and penB > 0:
                delete_pend(1)
            if lv["trend"] > 0 and posS == 0 and penS > 0:
                delete_pend(-1)
            if lv["trend"] < 0 and posB == 0 and penB > 0:
                delete_pend(1)
            if lv["sig"] != sig_placed:
                if exposure:
                    continue
                delete_pend(0)
                placed[-1] = [False] * layers; placed[1] = [False] * layers
                done[-1] = done[1] = False
                sig_placed = lv["sig"]
            if spr > p["InpMaxSpread"] > 0:
                continue
            if posS == 0:
                place_side(-1, i, bid, ask)
            if posB == 0:
                place_side(1, i, bid, ask)
        if i % 1440 == 0 or i == S.n - 1:
            fl = sum(((C[i] if q["side"] > 0 else C[i] + SPR[i]) - q["px"]) * q["side"] * q["lot"] for q in pos)
            eq_curve.append((sec[i], equity_closed, equity_closed + fl))
    # tutup posisi sisa di akhir data
    for pp in list(pos):
        close_pos(pp, C[-1] if pp["side"] > 0 else C[-1] + SPR[-1], "end", S.n - 1)
    return dict(plans=plans, closes=closes, eq=eq_curve, net=equity_closed)


def summarize(res, label="", bal_per_unit=500.0):
    pl = res["plans"]; cl = res["closes"]
    pnl = np.array([x[2] for x in cl]) if cl else np.zeros(1)
    gp = pnl[pnl > 0].sum(); gl = -pnl[pnl < 0].sum()
    eq = np.cumsum(pnl)
    dd = (np.maximum.accumulate(np.concatenate([[0], eq])) - np.concatenate([[0], eq])).max()
    wins = [x for x in pl if x["pnl"] > 0]
    out = dict(label=label, trades=len(cl), plans=len(pl),
               plan_win=(len(wins) / len(pl) * 100 if pl else 0),
               net_usd=float(pnl.sum()), pf=(gp / gl if gl > 0 else float("inf")),
               maxdd_usd=float(dd),
               net_pct=float(pnl.sum() / bal_per_unit * 100), maxdd_pct=float(dd / bal_per_unit * 100))
    return out


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("csv")
    ap.add_argument("--set", action="append", default=[], help="Input=Nilai")
    ap.add_argument("--from", dest="dfrom", default=None)
    ap.add_argument("--to", dest="dto", default=None)
    ap.add_argument("--label", default="")
    ap.add_argument("--json", default=None)
    a = ap.parse_args()
    p = dict(DEF)
    for kv in a.set:
        k, v = kv.split("=", 1)
        if k not in p:
            sys.exit("Input tidak dikenal: " + k)
        p[k] = parse_val(v, DEF[k])
    data = load_csv(a.csv)
    if a.dfrom or a.dto:
        sec = data[0]
        m = np.ones(len(sec), bool)
        if a.dfrom:
            m &= sec >= int(pd.Timestamp(a.dfrom).timestamp())
        if a.dto:
            m &= sec < int(pd.Timestamp(a.dto).timestamp())
        data = tuple(x[m] for x in data)
    res = run(data, p)
    s = summarize(res, a.label)
    print(json.dumps(s))
    if a.json:
        json.dump(dict(summary=s, params=p, plans=res["plans"], eq=res["eq"]), open(a.json, "w"),
                  default=lambda o: o.item() if hasattr(o, "item") else str(o))
