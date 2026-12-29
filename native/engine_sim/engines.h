// The cars' engines for the live simulation. Pipe sizes and levels are tuned by ear and by measurement, not measured on
// a real car: docs/SOUND.md "Live engine".
#pragma once

// Dodge Viper RT/10 1992-95, 8.0 L pushrod V10. Firing order 1-10-9-4-3-6-5-8-7-2 (odd = left, even = right bank),
// alternately 90 and 54 degrees apart: each bank on its own fires evenly every 144 degrees. One side pipe per bank.
static EngineSpec viperBase() {
    EngineSpec s; s.name = "Viper RT/10"; s.blurb = "8.0 L odd-firing V10, side pipes";
    s.litres = 7.99; s.boreStroke = 101.6 / 98.6; s.compression = 9.1; s.rodRatio = 1.61;
    s.idle = 700; s.redline = 6000; s.inertia = 0.45;
    s.breath = 0.85;                                       // two valves per cylinder
    s.evo = 120; s.evc = 380; s.ivo = 342; s.ivc = 600; s.burnVar = 0.035;
    s.crossAfter = -1; s.crackle = 0.25; s.catalyst = 0.4;
    s.runnerLen = 0.34; s.plenum = 6; s.mechLevel = 0.18;
    s.mass = 1490; s.vmax = 266; s.gears = 6;
    return s;
}
static void viperHeaders(EngineSpec& s, const std::vector<double>& len, double dia) {
    std::vector<double> deg; double a = 0;
    for (int i = 0; i < 10; ++i) { deg.push_back(a); a += i % 2 ? 54 : 90; }      // LiveExtra::oddFire
    s.cyl = layout(deg, {0, 1}, len); s.headerDia = dia;
}

// TEMPORARY tuning aid (branch engine-sound): the characters the owner compares by ear while driving. Once he has chosen,
// keep that one and remove the others, the "variant" argument and the panel's option button.
//   1 first listening demo   2 second (unequal headers, more body)   3 second with little intake and hiss
//   4 the build of 2026-12-28 (equal headers, other pipe lengths)    5 pipes of 1, intake and hiss of 3, bass of 2
constexpr int VIPER_VARIANTS = 5;
static LiveCar viper(int variant) {
    LiveCar c{viperBase(), {}, {}}; EngineSpec& s = c.spec; LiveTuning& t = c.tuning;
    if (variant == 1 || variant == 5) {
        viperHeaders(s, {0.53, 0.55, 0.54, 0.52, 0.56, 0.54, 0.52, 0.55, 0.56, 0.53}, 0.046);
        s.exhaust = {{0.70, 0.070, 8500, 0.97}, {0.55, 0.125, 3200, 0.94}, {0.45, 0.066, 8000, 0.97}};
        s.steep = 0.9; s.deep = variant == 1 ? 1 : 1.69;
    } else if (variant == 2 || variant == 3) {
        viperHeaders(s, {0.451, 0.468, 0.671, 0.646, 0.566, 0.546, 0.745, 0.788, 0.655, 0.620}, 0.0474);
        s.exhaust = {{1.534, 0.070, 8500, 0.938}, {0.556, 0.1106, 3200, 0.828}, {0.25, 0.066, 8000, 0.907}};
        s.steep = 0.863; s.deep = 1.69;
    } else {
        viperHeaders(s, {0.614, 0.622, 0.620, 0.612, 0.626, 0.620, 0.615, 0.626, 0.618, 0.612}, 0.045);
        s.exhaust = {{1.034, 0.070, 8500, 0.953}, {1.055, 0.107, 3200, 0.856}, {0.725, 0.066, 8000, 0.936}};
        s.steep = 0.746; s.topRasp = 0.35; s.deep = 2.10;
    }
    if (variant <= 2) { s.inLevel = 0.32; } else { s.inLevel = 0.19; s.intakeHiss = 0.35; s.exNoise = 0.6; }
    if (variant == 1) t.bodyDb = 0;
    if (variant == 5) { s.inLevel = 0.03; s.mechLevel = 0.07; t.cabIntake = 1; t.cabBlock = 0.5; t.raspHz = 450; t.raspSteep = 0.3; t.bright = 1.2; t.idleTrimOut = -3.4; }
    // 5 is the base the owner chose: intake and block noise far down, a real silencer (raspHz): deep and smooth, no sports exhaust
    static constexpr double TRIM[VIPER_VARIANTS][2] = {{0, 3.65}, {1.45, 0.6}, {1.5, 0.55}, {0, 0.1}, {3.45, 0.35}};      // outside, cabin
    t.trimOut = TRIM[variant - 1][0]; t.trimCab = TRIM[variant - 1][1];        // equally loud at full load (LUFS, 3000 ... 6000 rpm)
    double sum = 0; for (const CylSpec& y : s.cyl) sum += y.headerLen;
    c.extra.hdrLen = sum / s.cyl.size();
    return c;
}
