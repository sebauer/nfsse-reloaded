// The live engine without Godot: targets in, stereo blocks out. Shared by the extension (engine_sim.cpp) and the offline
// renderer used for tuning, so that what is tuned is what the game plays. One thread only; see Core for the hand-over.
#pragma once
#define FIRING_ORDER_NO_APP
#include "firing-order/firing-order.cpp"

constexpr int BLOCK = 256;                    // frames per simulation step (5.3 ms)

constexpr double OPEN_HZ = 20000;             // a low-pass here is off

// What is tuned by measurement and by ear (docs/SOUND.md "Live engine").
struct LiveTuning {
    double overrunRasp = 0.10;                // share of the wave steepening left when nothing burns (gas shut, spark cut): its shock fronts rattle there
    double raspHz = OPEN_HZ, raspSteep = 1;   // the silencer: a low-pass (12 dB/octave) on the exhaust; share of the wave steepening under load
    double bright = 0, brightHz = 1000;       // outside microphone: share of what the silencer's second 6 dB/octave takes out above brightHz that is heard all the same
    double bodyHz = 180, bodyQ = 0.6, bodyDb = 5;    // cabin microphone: a wide boost for body
    double level = 1.1;                       // level control of both microphones: 0 = natural dynamics, higher = idle and part load closer to full load
    double drive = 6;                         // soft saturation (dB): denser and louder without higher peaks
    double cutPeriod = 0.09, cutShare = 0.5, cutJitter = 0.25;   // rev limiter: spark off for a share of each period (s), uneven periods
    double cutDrop = 700;                     // the rpm sags this much in the cut and comes back: a fixed rpm is a held trumpet note
    double cutCatalyst = 60;                  // burns the cut cylinders' mixture before it can bang in the pipes
    double cutTopRasp = 0.35;                 // at most this share of the rasp is left near the redline while the limiter works
    double revSmooth = 0.25;                  // clutch open: the game's rpm climbs in steps of 23 (256 pedal positions); small steps are smoothed over this time (s), fast revs hardly
    double roomOut = 0, roomCab = 0, ground = 0.30;    // the simulator's own small room (off: the game has its reverb), its echo off the ground outside
    double freeRise = 6000, freeHold = 0.4;   // clutch open: rpm per second that needs full gas; share of the pedal that holds a speed
    // Idle. At the Viper's 700 rpm the firings lie at 29 / 58 Hz, little of it above 100 Hz: hard to hear on speakers. So up
    // to idleTo rpm it gets brighter pulses, more level above 100 Hz and less below 60 Hz. idleRpm: the simulation does not
    // go below it (450 = off: what one hears is the car's rpm; it was 850 while the game idled at 500).
    double idleRpm = 450, idleFrom = 900, idleTo = 2000;
    double idleGas = 0.08, idleAir = 0.03, idleDrive = 0.3;                 // a little gas (even burns), share of the air noise, share of the saturation
    double cabIntake = 0.16, cabBlock = 0.2;                           // cabin microphone: share of the intake and of the block's (combustion and valve) noise
    double idleEdge = 0.8, idleLow = -6;                             // upper harmonics of the pulses; dB below 60 Hz
    double floorOut = -20, floorCab = -20, floorMax = 14;            // the tone at toneLo ... toneHi does not fall below this (dB per microphone), raised by at most floorMax
    double idleTrimOut = 0;                   // dB at idle on top of the trim, outside
    double idleLowHz = 60, toneLo = 180, toneHi = 400;                // the edges of the two bands above (Hz)
    double idleVolume = 1;                    // linear, on top of all that
    double bodyOutDb = 0;                     // the same wide boost for the outside microphone
    double trimOut = 0, trimCab = 0;          // level of each microphone (dB): the variants equally loud at full load
};

// The sources one can hear apart (Engine::share); levels are factors, Out / Cab per microphone (0 = not heard there).
enum Source { EX_PULSE, EX_AIR, IN_TONE, IN_AIR, KNOCK, VALVES, POPS, SOURCES };
struct LiveExtra {
    double src[SOURCES] = {1, 1, 1, 1, 1, 1, 1}, out[SOURCES] = {1, 1, 1, 1, 1, 1, 1}, cab[SOURCES] = {1, 1, 1, 1, 1, 1, 1};
    double hdrLen = 0.5, hdrSpread = 0, oddFire = 90, crossAfter = -1;       // see fitCar()
};
struct LiveCar { EngineSpec spec; LiveTuning tuning; LiveExtra extra; };

#include "params.h"
#include "engines.h"

// One block of the engine's signals, so that every microphone hears the same engine.
struct Tap {
    struct Step { double a, b, c, d, road, wind, h[3], blend; Engine::Shares share; };
    std::array<Step, BLOCK * 2> rec; bool split = false;
    void record(Engine& e) {
        split = e.split;
        for (Step& s : rec) {
            e.step(s.a, s.b, s.c, s.d); s.road = e.road; s.wind = e.wind; s.blend = e.hissBlend;
            for (int i = 0; i < 3; ++i) s.h[i] = e.hissDelta[i];
            if (split) s.share = e.share;
        }
    }
};
// What one microphone takes from it.
struct Ear {
    const EngineSpec& spec; const Tap& tap;
    double intake = 1, block = 1, bright = 0; // shares of the two, and of the exhaust's muffled highs
    bool sources = false;                     // weigh the sources by lev, else the sum as it is
    std::array<double, SOURCES> lev, lev0;    // their levels at the end and the start of the block
    bool inCabin = false;                     // Studio sets it; the engine's own flag follows the view instead
    double road = 0, wind = 0, hissDelta[3]{}, hissBlend = 0;
    int at = 0;
    bool muffled = false; OnePole lp[4][2], hp[2];     // the silencer: exhaust left / right, their hiss; the highs its second half takes out
    void silencer(double hz) { muffled = hz < 0.999 * OPEN_HZ; for (auto& p : lp) for (OnePole& q : p) q.set(hz); }
    Ear(const EngineSpec& s, const Tap& t) : spec(s), tap(t) { lev.fill(1); lev0.fill(1); }
    void step(double& a, double& b, double& c, double& d) {
        const Tap::Step& s = tap.rec[at++]; a = s.a; b = s.b; c = s.c; d = s.d; road = s.road; wind = s.wind; hissBlend = s.blend;
        double h[3] = {s.h[0], s.h[1], s.h[2]};
        if (sources) {
            const double u = static_cast<double>(at) / tap.rec.size(); double g[SOURCES]; const Engine::Shares& p = s.share;
            for (int i = 0; i < SOURCES; ++i) g[i] = lev0[i] + (lev[i] - lev0[i]) * u;
            a = g[EX_PULSE] * (a - p.air[0] - p.pop[0]) + g[EX_AIR] * p.air[0] + g[POPS] * p.pop[0];
            b = g[EX_PULSE] * (b - p.air[1] - p.pop[1]) + g[EX_AIR] * p.air[1] + g[POPS] * p.pop[1];
            c = g[IN_TONE] * (c - p.inAir) + g[IN_AIR] * p.inAir; d = g[KNOCK] * (d - p.valves) + g[VALVES] * p.valves;
            h[0] *= g[EX_AIR]; h[1] *= g[EX_AIR]; h[2] *= g[IN_AIR];
        }
        if (muffled) {
            const double one[2] = {lp[0][0].lp(a), lp[1][0].lp(b)};       // after the first 6 dB/octave
            a = lp[0][1].lp(one[0]); b = lp[1][1].lp(one[1]);
            const double top[2] = {hp[0].hp(one[0] - a), hp[1].hp(one[1] - b)};
            for (int i = 0; i < 2; ++i) h[i] = lp[2 + i][1].lp(lp[2 + i][0].lp(h[i]));
            a += bright * top[0]; b += bright * top[1];
        }
        c *= intake; d *= block; h[2] *= intake;
        for (int i = 0; i < 3; ++i) hissDelta[i] = h[i];
    }
    bool startSounds() const { return false; }
    void airflow(int, double& l, double& r) { l = r = 0; }      // the game has its own wind
};

class LiveEngine {
public:
    Values want;                                                     // the parameters (params.h); those that need a rebuild are the car's
    double damping = 1;                                              // how much the cabin muffles (the panel's Cabin damping / 100)
    double viewFade = 0.15, gainOut = 1, gainCab = 1, cabin = 0;     // targets of the microphones
    bool raw = false;                                                // checks only: no saturation, so sources add up exactly
    double rpmNow() const { return e.rpm(); }

    // `base`: the car as it is built (its levels are calibrated so); `live`: the values of the parameters that act at once.
    explicit LiveEngine(const LiveCar& base, const Values& live) : want(live), car(base), t(car.tuning), e(car.spec) {
        out.mic = 0; cab.mic = 2;
        for (Studio* s : {&out, &cab, &out2, &cab2}) { s->volume = 0.6; s->levelControl = t.level; }
        out2.mic = 0; cab2.mic = 2; out.gainTap = gains[0].data(); out2.gainUse = gains[0].data(); cab.gainTap = gains[1].data(); cab2.gainUse = gains[1].data();
        now = want; for (int i = 0; i < PARAMS; ++i) apply(i);
        turn(); period = t.cutPeriod; e.warmStart();
    }
    explicit LiveEngine(const LiveCar& base) : LiveEngine(base, valuesOf(base)) {}
    // The next state, reached over `glide` seconds. free: the clutch is open, the rpm runs without the car.
    void target(double rpm, double gas, bool cut, double glide, bool free) {
        opened = free && !cut && t.revSmooth > 0; revs = opened && gas > 0;
        if (opened) gas *= t.freeHold;                                   // the rise is added in block(), from the smoothed rpm
        else if (free && !cut && gas >= 0.05)                                 // the gas such a rise (or fall) of the rpm takes, not the pedal
            gas = clampd(t.freeHold * gas + (glide > 0 ? (rpm - r1) / TICK / t.freeRise : 0), 0, 1);
        r1 = rpm; g1 = gas; c = cut; left = glide;
        if (glide <= 0) { r = r1; g = g1; }
    }
    void snap() { r = rs0 = r1; g = g1; rise = 0; left = 0; mix = cabin; go = gainOut; gc = gainCab; full0 = std::pow(10, t.drive / 20); kOut0 = std::pow(10, t.trimOut / 20); kCab0 = std::pow(10, t.trimCab / 20); }

    void block(float* o) {                                               // BLOCK stereo frames
        const double step = static_cast<double>(BLOCK) / RATE;
        for (Ear* q : {&ears[2], &ears[3]}) q->lev0 = q->lev;
        if (now != want) {
            // the sources' own signals run beside the sum for a moment before the levels move (their pipes fill)
            if (!e.split) for (int i = 0; i < PARAMS; ++i) if (PARAM[i].kind == 'L' && now[i] != want[i]) { e.split = true; break; }
            for (int i = 0; i < PARAMS; ++i) if (now[i] != want[i] && !(PARAM[i].kind == 'L' && splitFor < SPLIT_FILL)) {
                now[i] = std::fabs(want[i] - now[i]) < 0.002 * (PARAM[i].hi - PARAM[i].lo) ? want[i] : now[i] + 0.15 * (want[i] - now[i]); apply(i);
            }
            turn();
        }
        if (damp != damping) {
            damp = std::fabs(damping - damp) < 0.002 ? damping : damp + 0.15 * (damping - damp); cab.muffle(damp); cab2.muffle(damp);
            // the level stays about the same (LUFS at full load, measured at 0, 25 ... 200 %)
            static constexpr double DB[9] = {0, 0, 0, 0, 0, 0.4, 0.8, 0.8, 0.8};
            const double p = clampd(damp * 4, 0, 7.999); const int i = static_cast<int>(p); kDampTo = std::pow(10, (DB[i] + (DB[i + 1] - DB[i]) * (p - i)) / 20);
        }
        if (left > 0) { const double k = std::min(1.0, step / left); r += (r1 - r) * k; g += (g1 - g) * k; left -= step; }
        else { r = r1; g = g1; }
        const double raw_r = r, raw_g = g;                               // (r, g go on below as the engine gets them)
        if (t.revSmooth > 0) {
            const double err = r - rs0, tau = opened ? t.revSmooth / (1 + err * err / 3600) : 0.01, was = rs0;
            rs0 = std::fabs(err) < 0.01 ? r : rs0 + err * (1 - std::exp(-step / tau)); r = rs0;
            rise += ((revs ? (rs0 - was) / step / t.freeRise : 0) - rise) * (1 - std::exp(-step / 0.02));
            g = clampd(g + (opened ? rise : 0), 0, 1);                    // the gas such a rise (or fall) of the rpm takes
        } else rs0 = r;
        cutT = c ? cutT + step : 0;
        if (cutT >= period) { cutT -= period; period = t.cutPeriod * (1 + t.cutJitter * dice.bi()); }
        const bool cut = c && cutT < period * t.cutShare;
        sag = clampd(sag + (cut ? step / (period * t.cutShare) : -step / (period * (1 - t.cutShare))), 0, 1);
        e.spec.catalyst = c ? t.cutCatalyst : car.spec.catalyst;
        e.spec.topRasp += ((c ? std::min(car.spec.topRasp, t.cutTopRasp) : car.spec.topRasp) - e.spec.topRasp) * (1 - std::exp(-step / 0.008));
        // a soft lower bound for the rpm; it lets go below 450 rpm (crash mode runs the engine down to 0)
        const double floor = t.idleRpm * smooth01((r - IGNITION_RPM) / 150), rs = floor > 0 ? std::max(r, floor + 60 * std::log1p(std::exp((r - floor) / 60))) : r;
        const double idle1 = 1 - smooth01((rs - t.idleFrom) / std::max(50.0, t.idleTo - t.idleFrom));
        e.spec.idleEdge = t.idleEdge * idle1;
        const double air = 1 - (1 - t.idleAir) * idle1;
        e.spec.exNoise = car.spec.exNoise * air; e.spec.intakeHiss = car.spec.intakeHiss * air;
        e.hold(rs - t.cutDrop * sag, std::max(g, t.idleGas * idle1), cut, r >= IGNITION_RPM, step);
        soft += (g - soft) * (1 - std::exp(-step / 0.04)); burn += ((cut ? 0 : 1) - burn) * (1 - std::exp(-step / 0.008));
        const double orasp = clampd(t.overrunRasp, 0, 1);
        const double steep = t.raspSteep;
        e.raspScale = orasp + (std::max(orasp, steep) - orasp) * smooth01(soft / 0.35) * burn;       // the rasp follows the combustion
        const double dm = step / std::max(1e-3, viewFade), mix1 = clampd(cabin, mix - dm, mix + dm);
        e.inCabin = cabin > 0.5;
        tap.record(e);
        r = raw_r; g = raw_g;
        for (Studio* s : {&out, &cab, &out2, &cab2}) { s->roomOut = t.roomOut; s->roomCab = t.roomCab; s->ground = t.ground; }
        auto hear = [&](Studio& mic, Ear& q, bool in, float* o) {
            q.at = 0; q.intake = in ? t.cabIntake : 1; q.block = in ? t.cabBlock : 1; q.bright = in ? 0 : t.bright * (1 - 0.7 * idle1); mic.render(q, o, BLOCK);
        };
        hear(out, ears[0], false, x.data()); hear(cab, ears[1], true, y.data());
        // With the sources apart: two more recorders hear them at their levels, with the gain the level control gives the
        // whole engine, so that a source alone is as loud as it is in the mix.
        const bool apart = e.split && splitFor >= SPLIT_FILL;
        if (e.split) {
            for (int k = 0; k < 2; ++k) { Ear& q = ears[2 + k]; const double* m = k ? car.extra.cab : car.extra.out; for (int i = 0; i < SOURCES; ++i) q.lev[i] = car.extra.src[i] * m[i]; q.sources = true; }
            hear(out2, ears[2], false, x2.data()); hear(cab2, ears[3], true, y2.data());
            if (splitFor < SPLIT_FILL) ++splitFor;
        }
        const double full1 = std::pow(10, t.drive / 20), kOut1 = std::pow(10, t.trimOut / 20), kCab1 = std::pow(10, t.trimCab / 20), kDamp1 = kDampTo, kIdleOut = std::pow(10, t.idleTrimOut / 20);
        const double blend0 = apartMix, blend1 = apart ? 1 : 0; apartMix = blend1;
        for (int i = 0; i < BLOCK; ++i) {
            const double u = (i + 1.0) / BLOCK, m = (mix + (mix1 - mix) * u) * PI / 2;
            const double w = idle + (idle1 - idle) * u, soften = 1 - (1 - t.idleDrive) * w, full = full0 + (full1 - full0) * u, drive = full * soften, vol = 1 + (t.idleVolume - 1) * w;
            const double kOut = kOut0 + (kOut1 - kOut0) * u, kCab = kCab0 + (kCab1 - kCab0) * u, kDamp = kDamp0 + (kDamp1 - kDamp0) * u, blend = blend0 + (blend1 - blend0) * u;
            const double a = vol * (1 + (kIdleOut - 1) * w) * kOut * std::cos(m) * (go + (gainOut - go) * u), b = vol * kCab * kDamp * std::sin(m) * (gc + (gainCab - gc) * u);
            double u0[2] = {bodyOut(0, x[2 * i]), bodyOut(1, x[2 * i + 1])}, u1[2] = {body[0].run(y[2 * i]), body[1].run(y[2 * i + 1])};
            lift(0, u0, w, liftGain[0]); lift(1, u1, w, liftGain[1]);
            if (e.split) {
                double v0[2] = {bodyOut(2, x2[2 * i]), bodyOut(3, x2[2 * i + 1])}, v1[2] = {body[2].run(y2[2 * i]), body[3].run(y2[2 * i + 1])};
                lift(2, v0, w, liftGain[0]); lift(3, v1, w, liftGain[1]);
                for (int k = 0; k < 2; ++k) { u0[k] += blend * (v0[k] - u0[k]); u1[k] += blend * (v1[k] - u1[k]); }
            }
            if (raw) for (int k = 0; k < 2; ++k) o[2 * i + k] = static_cast<float>(a * u0[k] + b * u1[k]);
            else for (int k = 0; k < 2; ++k) o[2 * i + k] = static_cast<float>(a / soften * std::tanh(drive * u0[k]) + b / soften * std::tanh(drive * u1[k]));
        }
        idle = idle1; mix = mix1; go = gainOut; gc = gainCab; full0 = full1; kOut0 = kOut1; kCab0 = kCab1; kDamp0 = kDamp1;
    }

private:
    // One live parameter's value into the car, and into the running engine unless block() works it out itself.
    void apply(int i) {
        const Param& p = PARAM[i]; if (p.rebuild) return;
        p.at(car.spec, car.tuning, car.extra) = now[i];
        if (p.kind == 'S') p.at(e.spec, car.tuning, car.extra) = now[i];
        if (p.kind == 'X') e.spec.crossAfter = static_cast<int>(std::lround(car.extra.crossAfter));
    }
    void turn() {                                                        // filters that follow the parameters
        const double shut = std::log(150.0), hz = std::exp(shut + (std::log(t.raspHz) - shut));      // (the detour keeps the build of 818109a to the bit)
        for (Ear& q : ears) { q.silencer(hz); for (OnePole& h : q.hp) h.set(t.brightHz); }
        for (Studio* s : {&out, &cab, &out2, &cab2}) s->levelControl = t.level;
        peak(body, t.bodyDb); peak(bodyO, t.bodyOutDb);
        for (int m = 0; m < 4; ++m) for (int k = 0; k < 2; ++k) for (int q = 0; q < 2; ++q) { hi[m][k][q].set(t.toneLo, RATE); top[m][k][q].set(t.toneHi, RATE); lo[m][k].set(t.idleLowHz, RATE); }
        gLow = std::pow(10, t.idleLow / 20) - 1;
    }
    void peak(Biquad (&f)[4], double db) const {                         // RBJ peaking filter
        const double A = std::pow(10, db / 40), w = 2 * PI * t.bodyHz / RATE, al = std::sin(w) / (2 * t.bodyQ), a0 = 1 + al / A;
        for (Biquad& b : f) { b.b0 = (1 + al * A) / a0; b.b1 = b.a1 = -2 * std::cos(w) / a0; b.b2 = (1 - al * A) / a0; b.a2 = (1 - al / A) / a0; }
    }
    double bodyOut(int k, double v) { return t.bodyOutDb == 0 ? v : bodyO[k].run(v); }
    // Below idleTo rpm: raises the tone at toneLo ... toneHi to its floor (a gain that follows its level over 0.05 s), lowers
    // what is below idleLowHz. Lanes 2, 3 (the sources apart) take the gain of the whole engine.
    void lift(int m, double* v, double w, double& gain) {
        double p = 0, b[2];
        for (int k = 0; k < 2; ++k) { b[k] = top[m][k][1].lp(top[m][k][0].lp(hi[m][k][0].hp(v[k]))); p += 0.5 * b[k] * b[k]; }
        if (m < 2) {
            env[m] += (p - env[m]) * (1 - std::exp(-1.0 / (0.05 * RATE)));
            gain = clampd(std::pow(10, (m ? t.floorCab : t.floorOut) / 20) / std::sqrt(env[m] + 1e-9), 1, std::pow(10, t.floorMax / 20));
        }
        for (int k = 0; k < 2; ++k) v[k] += w * ((gain - 1) * b[k] + gLow * lo[m][k].lp(v[k]));
    }
    static constexpr double IGNITION_RPM = 300;          // below it the engine is off (crash mode lets it run down to 0)
    static constexpr double TICK = 1.0 / 30;             // the game's physics tick: the time between two targets
    static constexpr int SPLIT_FILL = 24;                // blocks (128 ms) the sources' own recorders run before they are heard
    LiveCar car; LiveTuning& t; Engine e; Values now; Tap tap; Ear ears[4] = {{e.spec, tap}, {e.spec, tap}, {e.spec, tap}, {e.spec, tap}};
    Studio out, cab, out2, cab2; Biquad body[4], bodyO[4]; std::array<double, BLOCK> gains[2]{}; int splitFor = 0; double apartMix = 0;
    std::array<float, BLOCK * 2> x{}, y{}, x2{}, y2{};
    double r = 700, g = 0, r1 = 700, g1 = 0, left = 0, soft = 0, burn = 1, cutT = 0, period = 0, sag = 0, mix = 0, go = 1, gc = 1, idle = 0, gLow = 0, env[2] = {}, liftGain[2] = {1, 1};
    double damp = 1, kDampTo = 1, kDamp0 = 1, kOut0 = 1, kCab0 = 1, full0 = 1;
    OnePole hi[4][2][2], lo[4][2], top[4][2][2];
    double rs0 = 700, rise = 0; bool opened = false, revs = false;       // the smoothed rpm with the clutch open, the gas its rise takes
    bool c = false; Rng dice;
};
