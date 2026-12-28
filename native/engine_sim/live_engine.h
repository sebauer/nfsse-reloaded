// The live engine without Godot: targets in, stereo blocks out. Shared by the extension (engine_sim.cpp) and the offline
// renderer used for tuning, so that what is tuned is what the game plays. One thread only; see Core for the hand-over.
#pragma once
#define FIRING_ORDER_NO_APP
#include "firing-order/firing-order.cpp"

constexpr int BLOCK = 256;                    // frames per simulation step (5.3 ms)

// What is tuned by measurement and by ear (docs/SOUND.md "Live engine").
struct LiveTuning {
    double overrunRasp = 0.10;                // share of the wave steepening left when nothing burns (gas shut, spark cut): its shock fronts rattle there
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
    double idleRpm = 700, idleFrom = 800, idleTo = 2000;
    double idleEdge = 4, idleOut = 0, idleCab = 0, idleLow = -6;      // upper harmonics of the pulses; dB above 100 Hz per microphone; dB below 60 Hz
    double trimOut = 0, trimCab = 0;          // level of each microphone (dB): the variants equally loud at full load
};

#include "engines.h"

// One block of the engine's signals, so that both microphones hear the same engine.
struct Tap {
    const EngineSpec& spec;
    bool inCabin = false;                     // Studio sets it; the engine's own flag follows the view instead
    double road = 0, wind = 0, hissDelta[3]{}, hissBlend = 0;
    struct Step { double a, b, c, d, road, wind, h[3], blend; };
    std::array<Step, BLOCK * 2> rec; int at = 0;
    explicit Tap(const EngineSpec& s) : spec(s) {}
    void record(Engine& e) {
        for (Step& s : rec) {
            e.step(s.a, s.b, s.c, s.d); s.road = e.road; s.wind = e.wind; s.blend = e.hissBlend;
            for (int i = 0; i < 3; ++i) s.h[i] = e.hissDelta[i];
        }
    }
    void step(double& a, double& b, double& c, double& d) {
        const Step& s = rec[at++]; a = s.a; b = s.b; c = s.c; d = s.d; road = s.road; wind = s.wind; hissBlend = s.blend;
        for (int i = 0; i < 3; ++i) hissDelta[i] = s.h[i];
    }
    bool startSounds() const { return false; }
    void airflow(int, double& l, double& r) { l = r = 0; }      // the game has its own wind
};

class LiveEngine {
public:
    double viewFade = 0.15, gainOut = 1, gainCab = 1, cabin = 0;     // targets of the microphones
    double rpmNow() const { return e.rpm(); }

    explicit LiveEngine(const EngineSpec& spec, const LiveTuning& tuning = {}) : t(tuning), e(spec), tap(std::make_unique<Tap>(e.spec)) {
        out.mic = 0; cab.mic = 2;
        for (Studio* s : {&out, &cab}) { s->volume = 0.6; s->levelControl = t.level; }
        for (Biquad& b : body) {                                         // RBJ peaking filter
            const double A = std::pow(10, t.bodyDb / 40), w = 2 * PI * t.bodyHz / RATE, al = std::sin(w) / (2 * t.bodyQ), a0 = 1 + al / A;
            b.b0 = (1 + al * A) / a0; b.b1 = b.a1 = -2 * std::cos(w) / a0; b.b2 = (1 - al * A) / a0; b.a2 = (1 - al / A) / a0;
        }
        for (int k = 0; k < 2; ++k) for (int q = 0; q < 2; ++q) { hi[k][q].set(100, RATE); lo[k][q].set(60, RATE); }
        catalyst = e.spec.catalyst; topRasp = e.spec.topRasp; kOut = std::pow(10, t.trimOut / 20); kCab = std::pow(10, t.trimCab / 20);
        gOut = std::pow(10, t.idleOut / 20) - 1; gCab = std::pow(10, t.idleCab / 20) - 1; gLow = std::pow(10, t.idleLow / 20) - 1; period = t.cutPeriod; e.warmStart();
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
        e.spec.idleEdge = t.idleEdge * idle1;
        e.hold(rs - t.cutDrop * sag, g, cut, r >= IGNITION_RPM, step);
        soft += (g - soft) * (1 - std::exp(-step / 0.04)); burn += ((cut ? 0 : 1) - burn) * (1 - std::exp(-step / 0.008));
        e.raspScale = t.overrunRasp + (1 - t.overrunRasp) * smooth01(soft / 0.35) * burn;       // the rasp follows the combustion
        const double dm = step / std::max(1e-3, viewFade), mix1 = clampd(cabin, mix - dm, mix + dm);
        e.inCabin = cabin > 0.5;
        tap->record(e);
        tap->at = 0; out.render(*tap, x.data(), BLOCK);
        tap->at = 0; cab.render(*tap, y.data(), BLOCK);
        const double drive = std::pow(10, t.drive / 20);
        for (int i = 0; i < BLOCK; ++i) {
            const double u = (i + 1.0) / BLOCK, m = (mix + (mix1 - mix) * u) * PI / 2;
            const double a = kOut * std::cos(m) * (go + (gainOut - go) * u), b = kCab * std::sin(m) * (gc + (gainCab - gc) * u);
            const double w = idle + (idle1 - idle) * u;
            for (int k = 0; k < 2; ++k) o[2 * i + k] = static_cast<float>(a * std::tanh(drive * lift(0, k, x[2 * i + k], w * gOut, w * gLow))
                                                                        + b * std::tanh(drive * lift(1, k, body[k].run(y[2 * i + k]), w * gCab, w * gLow)));
        }
        idle = idle1; mix = mix1; go = gainOut; gc = gainCab;
    }

private:
    double lift(int m, int ch, double v, double high, double low) {      // adds shares of the part above 100 Hz and below 60 Hz
        return v + high * hi[m][ch].hp(v) + low * lo[m][ch].lp(v);
    }
    static constexpr double IGNITION_RPM = 300;          // below it the engine is off (crash mode lets it run down to 0)
    static constexpr double TICK = 1.0 / 30;             // the game's physics tick: the time between two targets
    LiveTuning t; Engine e; std::unique_ptr<Tap> tap; Studio out, cab; Biquad body[2];
    std::array<float, BLOCK * 2> x{}, y{};
    double r = 700, g = 0, r1 = 700, g1 = 0, left = 0, soft = 0, burn = 1, cutT = 0, period = 0, sag = 0, mix = 0, go = 1, gc = 1, catalyst = 0, topRasp = 1, kOut = 1, kCab = 1, idle = 0, gOut = 0, gCab = 0, gLow = 0;
    OnePole hi[2][2], lo[2][2];
    bool c = false; Rng dice;
};
