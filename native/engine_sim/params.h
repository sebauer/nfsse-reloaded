// Every number the engine's sound can be tuned with, by name: one table for the game's sound lab (src/ui/engine_lab.gd),
// its presets, the offline renderer and the checks. What a name means to the ear: src/audio/engine_params.gd.
// Included by live_engine.h.
#pragma once

struct Param {
    const char* name; double lo, hi;
    bool rebuild;                             // fixed when the engine is built; the others act at once
    char kind;                                // S = EngineSpec, T = LiveTuning, L = a source's level, X = LiveExtra
    double& (*at)(EngineSpec&, LiveTuning&, LiveExtra&);
};
#define AT(expr) [](EngineSpec& s, LiveTuning& t, LiveExtra& x) -> double& { (void)s; (void)t; (void)x; return expr; }
#define SOURCE(name, k, hi) {#name, 0, hi, false, 'L', AT(x.src[k])}, {#name "Out", 0, 1, false, 'L', AT(x.out[k])}, {#name "Cab", 0, 1, false, 'L', AT(x.cab[k])}
#define SPEC(f, lo, hi) {#f, lo, hi, false, 'S', AT(s.f)}
#define BUILD(f, lo, hi) {#f, lo, hi, true, 'S', AT(s.f)}
#define TUNE(f, lo, hi) {#f, lo, hi, false, 'T', AT(t.f)}
#define PIPE(n, k) {#n "len", 0.05, 3, true, 'S', AT(s.exhaust[k].len)}, {#n "dia", 0.03, 0.25, true, 'S', AT(s.exhaust[k].dia)}, \
    {#n "hz", 500, 18000, true, 'S', AT(s.exhaust[k].lossHz)}, {#n "gain", 0.5, 0.995, true, 'S', AT(s.exhaust[k].gain)}
static const Param PARAM[] = {
    // the sources
    SOURCE(exPulse, EX_PULSE, 4), SOURCE(exAir, EX_AIR, 10), SOURCE(inTone, IN_TONE, 10), SOURCE(inAir, IN_AIR, 10),
    SOURCE(knock, KNOCK, 10), SOURCE(valves, VALVES, 10), SOURCE(pops, POPS, 10),
    // cylinders
    BUILD(litres, 3, 12), BUILD(boreStroke, 0.7, 1.5), BUILD(compression, 6, 14), BUILD(rodRatio, 1.3, 2.5), BUILD(breath, 0.4, 1.6),
    {"oddFire", 36, 108, true, 'X', AT(x.oddFire)}, SPEC(burnDur, 25, 100), SPEC(burnVar, 0, 0.4), SPEC(topVar, 0, 2), SPEC(walls, 0.3, 3),
    SPEC(evo, 90, 165), SPEC(evc, 350, 420), SPEC(ivo, 300, 365), SPEC(ivc, 560, 640), BUILD(idle, 400, 1200), BUILD(redline, 4500, 9000),
    // headers and exhaust
    {"hdrLen", 0.15, 1.5, true, 'X', AT(x.hdrLen)}, {"hdrSpread", 0, 0.6, true, 'X', AT(x.hdrSpread)}, BUILD(headerDia, 0.03, 0.07),
    BUILD(headerHz, 1000, 18000), BUILD(headerGain, 0.7, 0.995), PIPE(p1, 0), PIPE(p2, 1), PIPE(p3, 2),
    {"crossAfter", -1, 1, false, 'X', AT(x.crossAfter)}, SPEC(crossMix, 0, 1), BUILD(steep, 0, 2.5), SPEC(topRasp, 0, 1), SPEC(deep, 0, 6),
    BUILD(airHz, 1000, 20000), BUILD(bankPan, 0, 1), BUILD(stackSpacing, 0, 1), SPEC(exLevel, 0, 3),
    // air noise, pops
    SPEC(exNoise, 0, 4), SPEC(idleHiss, 0, 3), SPEC(puffs, 0, 1), SPEC(bare, 0, 1), SPEC(crackle, 0, 1), SPEC(catalyst, 0, 5),
    // intake
    SPEC(inLevel, 0, 1), SPEC(intakeHiss, 0, 4), BUILD(runnerLen, 0.08, 1), SPEC(runnerLoss, 0, 1), BUILD(plenum, 0.5, 20), BUILD(ductLen, 0.1, 1.5),
    // block
    SPEC(mechLevel, 0, 1), SPEC(chatter, 0, 0.1), {"block1", 200, 2000, true, 'S', AT(s.block[0])}, {"block2", 500, 5000, true, 'S', AT(s.block[1])},
    {"block3", 1000, 10000, true, 'S', AT(s.block[2])},
    // what the live engine adds (LiveTuning)
    TUNE(raspHz, 100, 20000), TUNE(raspSteep, 0, 1.5), TUNE(overrunRasp, 0, 1), TUNE(bright, 0, 5), TUNE(brightHz, 300, 6000),
    TUNE(bodyDb, -12, 18), TUNE(bodyOutDb, -12, 18), TUNE(bodyHz, 50, 600), TUNE(bodyQ, 0.2, 3), TUNE(level, 0, 1.6), TUNE(drive, 0, 24),
    TUNE(cutPeriod, 0.03, 0.3), TUNE(cutShare, 0.05, 0.95), TUNE(cutJitter, 0, 0.9), TUNE(cutDrop, 0, 2500), TUNE(cutCatalyst, 0, 60), TUNE(cutTopRasp, 0, 1),
    TUNE(freeRise, 1000, 20000), TUNE(freeHold, 0, 1), TUNE(revSmooth, 0, 0.6), TUNE(roomOut, 0, 0.6), TUNE(roomCab, 0, 0.6), TUNE(ground, 0, 0.8),
    TUNE(idleRpm, 450, 1400), TUNE(idleFrom, 500, 2500), TUNE(idleTo, 800, 5000), TUNE(idleVolume, 0, 4), TUNE(idleGas, 0, 0.6), TUNE(idleAir, 0, 3),
    TUNE(idleDrive, 0.05, 1), TUNE(idleEdge, 0, 8), TUNE(idleLow, -24, 12), TUNE(idleLowHz, 30, 200), TUNE(toneLo, 30, 400), TUNE(toneHi, 150, 2000),
    TUNE(floorOut, -50, -8), TUNE(floorCab, -50, -8), TUNE(floorMax, 0, 24), TUNE(idleTrimOut, -12, 12),
    TUNE(cabIntake, 0, 6), TUNE(cabBlock, 0, 6), TUNE(trimOut, -15, 15), TUNE(trimCab, -15, 15),
};
constexpr int PARAMS = sizeof PARAM / sizeof PARAM[0];
using Values = std::array<double, PARAMS>;

static Values valuesOf(const LiveCar& c) {
    LiveCar q = c; Values v; for (int i = 0; i < PARAMS; ++i) v[i] = PARAM[i].at(q.spec, q.tuning, q.extra);
    return v;
}
static double clampParam(int i, double v) { return clampd(v, PARAM[i].lo, PARAM[i].hi); }

// The car to build from `own` (a car as designed) with the values `v`: only what is fixed at the build is changed, so the
// levels an engine is calibrated to do not depend on the order in which one moved the sliders.
static LiveCar carWith(const LiveCar& own, const Values& v) {
    LiveCar c = own;
    for (int i = 0; i < PARAMS; ++i) if (PARAM[i].rebuild) PARAM[i].at(c.spec, c.tuning, c.extra) = v[i];
    if (c.extra.hdrLen == own.extra.hdrLen && c.extra.hdrSpread == own.extra.hdrSpread && c.extra.oddFire == own.extra.oddFire) return c;
    // header lengths: the design's, scaled to the mean hdrLen, made unequal within a bank by hdrSpread; firings: alternately
    // oddFire and 144 - oddFire degrees apart (72 = even)
    static constexpr double UNEQUAL[5] = {-1, .35, -.45, 1, .1}; double a = 0;
    for (size_t i = 0; i < c.spec.cyl.size(); ++i) {
        CylSpec& y = c.spec.cyl[i];
        y.headerLen *= c.extra.hdrLen / own.extra.hdrLen * (1 + c.extra.hdrSpread * UNEQUAL[i / 2 % 5]);
        y.fireDeg = a; a += i % 2 ? 144 - c.extra.oddFire : c.extra.oddFire;
    }
    return c;
}
