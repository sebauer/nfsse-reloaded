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
    double freeRise = 6000, freeHold = 0.4;   // clutch open: rpm per second that needs full gas; share of the pedal that holds a speed
    // Idle. The game idles at 500 rpm in neutral (700 in gear): the firings lie at 21 / 42 Hz, hardly anything above 100 Hz,
    // next to inaudible on speakers. So the simulation does not go below idleRpm (the tachometer does), and up to idleTo
    // rpm it gets brighter pulses, more level above 100 Hz and less below 60 Hz.
    double idleRpm = 850, idleFrom = 900, idleTo = 2000;
    double idleGas = 0.08, idleAir = 0.03, idleDrive = 0.3;                 // a little gas (even burns), share of the air noise, share of the saturation
    double cabIntake = 0.16, cabBlock = 0.2;                           // cabin microphone: share of the intake and of the block's (combustion and valve) noise
    double idleEdge = 0.8, idleLow = -6;                             // upper harmonics of the pulses; dB below 60 Hz
    double floorOut = -21, floorCab = -21, floorMax = 14;            // the tone at 80 ... 400 Hz does not fall below this (dB per microphone), raised by at most floorMax
    double idleTrimOut = 0;                   // dB at idle on top of the trim, outside
    double trimOut = 0, trimCab = 0;          // level of each microphone (dB): the variants equally loud at full load
};

// TEMPORARY tuning aid (branch engine-sound): the panel's sliders, 1 = the variant's own value, 0 = off, 2 = twice (body: twice the dB; the last two sliders with an exponent, 2 = 5.7 times, twice would hardly be heard).
enum Knob { INTAKE, AIR, IDLE_VOLUME, IDLE_SHARP, BASS, RASP, OVERRUN_RASP, OUT_BRIGHT, KNOBS };

#include "engines.h"

// One block of the engine's signals, so that both microphones hear the same engine.
struct Tap {
    const EngineSpec& spec;
    double intake = 1, block = 1, bright = 0; // shares of the two, and of the exhaust's muffled highs, for the microphone that listens
    bool inCabin = false;                     // Studio sets it; the engine's own flag follows the view instead
    double road = 0, wind = 0, hissDelta[3]{}, hissBlend = 0;
    struct Step { double a, b, c, d, road, wind, h[3], blend, top[2]; };
    std::array<Step, BLOCK * 2> rec; int at = 0;
    bool muffled = false; OnePole lp[4][2], hp[2];     // the silencer: exhaust left / right, their hiss; the highs its second half takes out
    void silencer(double hz) { muffled = hz < 0.999 * OPEN_HZ; for (auto& p : lp) for (OnePole& q : p) q.set(hz); }
    explicit Tap(const EngineSpec& s) : spec(s) {}
    void record(Engine& e) {
        for (Step& s : rec) {
            e.step(s.a, s.b, s.c, s.d); s.road = e.road; s.wind = e.wind; s.blend = e.hissBlend;
            for (int i = 0; i < 3; ++i) s.h[i] = e.hissDelta[i];
            s.top[0] = s.top[1] = 0;
            if (muffled) {
                const double one[2] = {lp[0][0].lp(s.a), lp[1][0].lp(s.b)};       // after the first 6 dB/octave
                s.a = lp[0][1].lp(one[0]); s.b = lp[1][1].lp(one[1]);
                for (int i = 0; i < 2; ++i) s.top[i] = hp[i].hp(one[i] - (i ? s.b : s.a));
                for (int i = 0; i < 2; ++i) s.h[i] = lp[2 + i][1].lp(lp[2 + i][0].lp(s.h[i]));
            }
        }
    }
    void step(double& a, double& b, double& c, double& d) {
        const Step& s = rec[at++]; a = s.a + bright * s.top[0]; b = s.b + bright * s.top[1]; c = s.c * intake; d = s.d * block; road = s.road; wind = s.wind; hissBlend = s.blend;
        for (int i = 0; i < 3; ++i) hissDelta[i] = s.h[i] * (i == 2 ? intake : 1);
    }
    bool startSounds() const { return false; }
    void airflow(int, double& l, double& r) { l = r = 0; }      // the game has its own wind
};

class LiveEngine {
public:
    std::array<double, KNOBS> knob;
    double damping = 1;                                              // how much the cabin muffles (the panel's Cabin damping / 100)
    double viewFade = 0.15, gainOut = 1, gainCab = 1, cabin = 0;     // targets of the microphones
    double rpmNow() const { return e.rpm(); }

    explicit LiveEngine(const EngineSpec& spec, const LiveTuning& tuning = {}) : t(tuning), e(spec), tap(std::make_unique<Tap>(e.spec)) {
        out.mic = 0; cab.mic = 2; knob.fill(1); own = e.spec;
        for (Studio* s : {&out, &cab}) { s->volume = 0.6; s->levelControl = t.level; }
        for (int k = 0; k < 2; ++k) for (int q = 0; q < 2; ++q) { hi[k][q].set(80, RATE); top[k][q].set(400, RATE); top2[k][q].set(400, RATE); lo[k][q].set(60, RATE); }
        for (OnePole& q : tap->hp) q.set(t.brightHz);
        catalyst = e.spec.catalyst; topRasp = e.spec.topRasp; kOut = std::pow(10, t.trimOut / 20); kCab = std::pow(10, t.trimCab / 20); kIdleOut = std::pow(10, t.idleTrimOut / 20); gLow = std::pow(10, t.idleLow / 20) - 1; now = knob; turn(); period = t.cutPeriod; e.warmStart();
    }
    // The next state, reached over `glide` seconds. free: the clutch is open, the rpm runs without the car.
    void target(double rpm, double gas, bool cut, double glide, bool free) {
        if (free && !cut && gas >= 0.05)                                 // the gas such a rise (or fall) of the rpm takes, not the pedal
            gas = clampd(t.freeHold * gas + (glide > 0 ? (rpm - r1) / TICK / t.freeRise : 0), 0, 1);
        r1 = rpm; g1 = gas; c = cut; left = glide;
        if (glide <= 0) { r = r1; g = g1; }
    }
    void snap() { r = r1; g = g1; left = 0; mix = cabin; go = gainOut; gc = gainCab; }

    void block(float* o) {                                               // BLOCK stereo frames
        const double step = static_cast<double>(BLOCK) / RATE;
        if (now != knob) { for (int i = 0; i < KNOBS; ++i) now[i] = std::fabs(knob[i] - now[i]) < 0.002 ? knob[i] : now[i] + 0.15 * (knob[i] - now[i]); turn(); }
        if (damp != damping) {
            damp = std::fabs(damping - damp) < 0.002 ? damping : damp + 0.15 * (damping - damp); cab.muffle(damp);
            // the level stays about the same (LUFS at full load, measured at 0, 25 ... 200 %)
            static constexpr double DB[9] = {0, 0, 0, 0, 0, 0.4, 0.8, 0.8, 0.8};
            const double p = clampd(damp * 4, 0, 7.999); const int i = static_cast<int>(p); kDamp = std::pow(10, (DB[i] + (DB[i + 1] - DB[i]) * (p - i)) / 20);
        }
        if (left > 0) { const double k = std::min(1.0, step / left); r += (r1 - r) * k; g += (g1 - g) * k; left -= step; }
        else { r = r1; g = g1; }
        cutT = c ? cutT + step : 0;
        if (cutT >= period) { cutT -= period; period = t.cutPeriod * (1 + t.cutJitter * dice.bi()); }
        const bool cut = c && cutT < period * t.cutShare;
        sag = clampd(sag + (cut ? step / (period * t.cutShare) : -step / (period * (1 - t.cutShare))), 0, 1);
        e.spec.catalyst = c ? t.cutCatalyst : catalyst;
        e.spec.topRasp += ((c ? std::min(topRasp, t.cutTopRasp) : topRasp) - e.spec.topRasp) * (1 - std::exp(-step / 0.008));
        // a soft lower bound for the rpm; it lets go below 450 rpm (crash mode runs the engine down to 0)
        const double floor = t.idleRpm * smooth01((r - IGNITION_RPM) / 150), rs = floor > 0 ? std::max(r, floor + 60 * std::log1p(std::exp((r - floor) / 60))) : r;
        const double idle1 = 1 - smooth01((rs - t.idleFrom) / (t.idleTo - t.idleFrom));
        e.spec.idleEdge = t.idleEdge * idle1 * std::pow(now[IDLE_SHARP], 2.5);
        const double air = now[AIR] * (1 - (1 - t.idleAir) * idle1);
        e.spec.exNoise = own.exNoise * air; e.spec.intakeHiss = own.intakeHiss * air;
        e.hold(rs - t.cutDrop * sag, std::max(g, t.idleGas * idle1), cut, r >= IGNITION_RPM, step);
        soft += (g - soft) * (1 - std::exp(-step / 0.04)); burn += ((cut ? 0 : 1) - burn) * (1 - std::exp(-step / 0.008));
        const double orasp = clampd(t.overrunRasp * std::pow(now[OVERRUN_RASP], 2.5), 0, 1);
        const double steep = now[RASP] <= 1 ? t.raspSteep * now[RASP] : t.raspSteep + (1 - t.raspSteep) * (now[RASP] - 1);
        e.raspScale = orasp + (std::max(orasp, steep) - orasp) * smooth01(soft / 0.35) * burn;       // the rasp follows the combustion
        const double dm = step / std::max(1e-3, viewFade), mix1 = clampd(cabin, mix - dm, mix + dm);
        e.inCabin = cabin > 0.5;
        tap->record(e);
        tap->at = 0; tap->intake = tap->block = 1; tap->bright = t.bright * now[OUT_BRIGHT] * std::min(1.0, now[RASP]) * (1 - 0.7 * idle1); out.render(*tap, x.data(), BLOCK);
        tap->at = 0; tap->bright = 0; tap->intake = t.cabIntake; tap->block = t.cabBlock; cab.render(*tap, y.data(), BLOCK);
        const double full = std::pow(10, t.drive / 20);
        for (int i = 0; i < BLOCK; ++i) {
            const double u = (i + 1.0) / BLOCK, m = (mix + (mix1 - mix) * u) * PI / 2;
            const double w = idle + (idle1 - idle) * u, soften = 1 - (1 - t.idleDrive) * w, drive = full * soften, vol = 1 + (now[IDLE_VOLUME] - 1) * w;
            const double a = vol * (1 + (kIdleOut - 1) * w) * kOut * std::cos(m) * (go + (gainOut - go) * u), b = vol * kCab * kDamp * std::sin(m) * (gc + (gainCab - gc) * u);
            double u0[2] = {x[2 * i], x[2 * i + 1]}, u1[2] = {body[0].run(y[2 * i]), body[1].run(y[2 * i + 1])};
            lift(0, u0, w); lift(1, u1, w);
            for (int k = 0; k < 2; ++k) o[2 * i + k] = static_cast<float>(a / soften * std::tanh(drive * u0[k]) + b / soften * std::tanh(drive * u1[k]));
        }
        idle = idle1; mix = mix1; go = gainOut; gc = gainCab;
    }

private:
    void turn() {                                                        // the sliders' values into the engine
        e.spec.inLevel = own.inLevel * now[INTAKE]; e.spec.mechLevel = own.mechLevel * now[AIR];
        e.spec.deep = own.deep * now[BASS];
        const double k = now[RASP], shut = std::log(150.0), own1 = std::log(t.raspHz), open = std::log(OPEN_HZ);     // 0: 150 Hz, 1: the variant's own, 2: open
        tap->silencer(k <= 1 ? std::exp(shut + (own1 - shut) * k) : k >= 2 ? OPEN_HZ : std::exp(own1 + (open - own1) * (k - 1)));
        for (Biquad& b : body) {                                         // RBJ peaking filter
            const double A = std::pow(10, t.bodyDb * now[BASS] / 40), w = 2 * PI * t.bodyHz / RATE, al = std::sin(w) / (2 * t.bodyQ), a0 = 1 + al / A;
            b.b0 = (1 + al * A) / a0; b.b1 = b.a1 = -2 * std::cos(w) / a0; b.b2 = (1 - al * A) / a0; b.a2 = (1 - al / A) / a0;
        }
        
    }
    // Below idleTo rpm: raises the tone at 80 ... 400 Hz to its floor (a gain that follows its level over 0.05 s), lowers what is below 60 Hz.
    void lift(int m, double* v, double w) {
        double p = 0, b[2];
        for (int k = 0; k < 2; ++k) { b[k] = top2[m][k].lp(top[m][k].lp(hi[m][k].hp(v[k]))); p += 0.5 * b[k] * b[k]; }
        env[m] += (p - env[m]) * (1 - std::exp(-1.0 / (0.05 * RATE)));
        const double gain = clampd(std::pow(10, (m ? t.floorCab : t.floorOut) / 20) / std::sqrt(env[m] + 1e-9), 1, std::pow(10, t.floorMax / 20));
        for (int k = 0; k < 2; ++k) v[k] += w * ((gain - 1) * b[k] + gLow * lo[m][k].lp(v[k]));
    }
    static constexpr double IGNITION_RPM = 300;          // below it the engine is off (crash mode lets it run down to 0)
    static constexpr double TICK = 1.0 / 30;             // the game's physics tick: the time between two targets
    LiveTuning t; Engine e; EngineSpec own; std::array<double, KNOBS> now; std::unique_ptr<Tap> tap; Studio out, cab; Biquad body[2];
    std::array<float, BLOCK * 2> x{}, y{};
    double r = 700, g = 0, r1 = 700, g1 = 0, left = 0, soft = 0, burn = 1, cutT = 0, period = 0, sag = 0, mix = 0, go = 1, gc = 1, catalyst = 0, topRasp = 1, kOut = 1, kCab = 1, idle = 0, gLow = 0, env[2] = {};
    double damp = 1, kDamp = 1, kIdleOut = 1;
    OnePole hi[2][2], lo[2][2], top[2][2], top2[2][2];
    bool c = false; Rng dice;
};
