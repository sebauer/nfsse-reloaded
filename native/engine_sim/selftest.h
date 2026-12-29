// Checks on the live engine without a thread or a mixer, for verify/engine_sim.gd (the extension's method "check").
#pragma once
#include <cstring>
#include <future>

namespace selftest {
struct Run { uint32_t hash = 2166136261u; double rms = 0; bool finite = true; std::vector<float> x; };

// A fixed run: idle, a pull, the rev limiter, closed throttle, both microphones, a free rev. FNV-1a over the output's bits.
// `skip`: every how many blocks of it (shorter runs).
static Run run(LiveEngine& e, int skip = 1, bool keep = false) {
    Run u; double sum = 0; long n = 0; std::array<float, BLOCK * 2> x;
    e.target(500, 0, false, 0, true); e.snap();
    for (int i = 0; i < 480 / skip; ++i) {
        const int k = i * skip;
        if (k % 6 == 0) {
            const double t = k / 480.0; double rpm = 500, gas = 0; bool cut = false, free = true;
            if (t >= .15 && t < .5) { rpm = 1200 + (t - .15) / .35 * 4800; gas = 1; free = false; }
            else if (t >= .5 && t < .6) { rpm = 5976; gas = 1; cut = true; free = false; }
            else if (t >= .6 && t < .85) { rpm = 5900 - (t - .6) / .25 * 4400; free = false; }
            else if (t >= .85) { rpm = 1500 + (t - .85) / .15 * 3500; gas = 1; }
            e.target(rpm, gas, cut, 0.04, free); e.cabin = t > .3 && t < .7 ? 1 : 0; e.damping = 0.75;
        }
        e.block(x.data());
        for (float v : x) {
            uint32_t b; std::memcpy(&b, &v, 4); for (int q = 0; q < 4; ++q) { u.hash ^= (b >> (8 * q)) & 255; u.hash *= 16777619u; }
            if (!std::isfinite(v)) u.finite = false; sum += static_cast<double>(v) * v; ++n;
        }
        if (keep) u.x.insert(u.x.end(), x.begin(), x.end());
    }
    u.rms = std::sqrt(sum / n);
    return u;
}
static int find(const char* name) { for (int i = 0; i < PARAMS; ++i) if (!std::strcmp(PARAM[i].name, name)) return i; return -1; }

// Every parameter alone at its lowest and highest: how many of these runs are not finite; `worst` = the first one's 2 i (+ 1 = highest).
static int extremes(int variant, int* worst = nullptr) {
    std::atomic<int> next{0}, bad{0}, first{1 << 30}; std::vector<std::future<void>> jobs;
    const LiveCar own = viper(variant); const Values def = valuesOf(own);
    for (unsigned k = 0; k < std::max(1u, std::thread::hardware_concurrency()); ++k) jobs.push_back(std::async(std::launch::async, [&] {
        flushDenormals();
        for (int j; (j = next++) < 2 * PARAMS;) {
            Values v = def; v[j / 2] = j % 2 ? PARAM[j / 2].hi : PARAM[j / 2].lo;
            auto e = std::make_unique<LiveEngine>(carWith(own, v), v);
            if (!run(*e, 4).finite) { ++bad; int f = first; while (j < f && !first.compare_exchange_weak(f, j)) {} }
        }
    }));
    for (auto& j : jobs) j.get();
    if (worst) *worst = bad ? first.load() : -1;
    return bad;
}

// A source muted and the same source alone must add up to the whole, all muted must be silence. The loudest deviation in
// dB below the whole; alone[i] = how loud source i is in the whole (dB).
static double sources(int variant, double* alone = nullptr) {
    const LiveCar own = viper(variant); const Values def = valuesOf(own);
    auto play = [&](unsigned heard) {          // bit i: source i is heard
        Values v = def; for (int i = 0; i < SOURCES; ++i) v[3 * i] = heard >> i & 1;
        auto e = std::make_unique<LiveEngine>(carWith(own, def), def); e->raw = true; e->want = v; e->want[find("exPulseOut")] = 0.999999;      // (also with everything heard: the sources' own path)
        return std::async(std::launch::async, [p = e.release()] {
            flushDenormals(); std::unique_ptr<LiveEngine> q(p); std::array<float, BLOCK * 2> x;
            for (int i = 0; i < 400; ++i) q->block(x.data());                  // the levels have arrived, the room has gone quiet
            return run(*q, 3, true); });
    };
    const unsigned all = (1u << SOURCES) - 1; std::vector<std::future<Run>> mute, solo; auto whole = play(all), none = play(0);
    for (int i = 0; i < SOURCES; ++i) { mute.push_back(play(all & ~(1u << i))); solo.push_back(play(1u << i)); }
    const Run w = whole.get(); double worst = none.get().rms / w.rms;
    for (int i = 0; i < SOURCES; ++i) {
        const Run m = mute[i].get(), s = solo[i].get(); double d = 0;
        for (size_t k = 0; k < w.x.size(); ++k) d += std::pow(static_cast<double>(m.x[k]) + s.x[k] - w.x[k], 2);
        worst = std::max(worst, std::sqrt(d / w.x.size()) / w.rms); if (alone) alone[i] = 20 * std::log10(s.rms / w.rms + 1e-9);
    }
    return 20 * std::log10(worst + 1e-12);
}
}  // namespace selftest
