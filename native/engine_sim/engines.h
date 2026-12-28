// The cars' engines for the live simulation. Pipe sizes and levels are tuned by ear and by measurement, not measured on
// a real car: docs/SOUND.md "Live engine".
#pragma once

// Dodge Viper RT/10 1992-95, 8.0 L pushrod V10. Firing order 1-10-9-4-3-6-5-8-7-2 (odd = left, even = right bank),
// alternately 90 and 54 degrees apart: each bank on its own fires evenly every 144 degrees. One side pipe per bank.
static EngineSpec viperSpec() {
    EngineSpec s; s.name = "Viper RT/10"; s.blurb = "8.0 L odd-firing V10, side pipes";
    std::vector<double> deg; double a = 0;
    for (int i = 0; i < 10; ++i) { deg.push_back(a); a += i % 2 ? 54 : 90; }
    s.cyl = layout(deg, {0, 1}, {0.614, 0.622, 0.620, 0.612, 0.626, 0.620, 0.615, 0.626, 0.618, 0.612});
    s.litres = 7.99; s.boreStroke = 101.6 / 98.6; s.compression = 9.1; s.rodRatio = 1.61;
    s.idle = 700; s.redline = 6000; s.inertia = 0.45;
    s.breath = 0.85;                                       // two valves per cylinder
    s.evo = 120; s.evc = 380; s.ivo = 342; s.ivc = 600; s.burnVar = 0.035;
    // Pipe sizes: found by measurement. Equal headers keep the ten firings in step (unequal ones smear the V10 into noise);
    // headers, muffler and tailpipe of clearly different lengths do not share their resonances (a trumpet on the overrun).
    s.headerDia = 0.045;
    s.exhaust = {{1.034, 0.070, 8500, 0.953}, {1.055, 0.107, 3200, 0.856}, {0.725, 0.066, 8000, 0.936}};
    s.crossAfter = -1; s.steep = 0.746; s.topRasp = 0.35; s.deep = 2.10; s.crackle = 0.25; s.catalyst = 0.4;
    s.runnerLen = 0.34; s.plenum = 6; s.inLevel = 0.19; s.mechLevel = 0.18;
    s.intakeHiss = 0.35; s.exNoise = 0.6;                  // little air noise
    s.mass = 1490; s.vmax = 266; s.gears = 6;
    return s;
}
