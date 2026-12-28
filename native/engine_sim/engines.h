// The cars' engines for the live simulation. Pipe sizes and levels are tuned by ear and by measurement, not measured on
// a real car: docs/SOUND.md "Live engine".
#pragma once

// Dodge Viper RT/10 1992-95, 8.0 L pushrod V10. Firing order 1-10-9-4-3-6-5-8-7-2 (odd = left, even = right bank),
// alternately 90 and 54 degrees apart: each bank on its own fires evenly every 144 degrees. One side pipe per bank.
static EngineSpec viperSpec() {
    EngineSpec s; s.name = "Viper RT/10"; s.blurb = "8.0 L odd-firing V10, side pipes";
    std::vector<double> deg; double a = 0;
    for (int i = 0; i < 10; ++i) { deg.push_back(a); a += i % 2 ? 54 : 90; }
    s.cyl = layout(deg, {0, 1}, {0.451, 0.468, 0.671, 0.646, 0.566, 0.546, 0.745, 0.788, 0.655, 0.620});
    s.litres = 7.99; s.boreStroke = 101.6 / 98.6; s.compression = 9.1; s.rodRatio = 1.61;
    s.idle = 700; s.redline = 6000; s.inertia = 0.45;
    s.breath = 0.85;                                       // two valves per cylinder
    s.evo = 120; s.evc = 380; s.ivo = 342; s.ivc = 600; s.burnVar = 0.035;
    // Unequal lengths on purpose: headers, muffler and tailpipe of one length share their resonances and sound like a
    // trumpet on the overrun.
    s.headerDia = 0.0474;
    s.exhaust = {{1.534, 0.070, 8500, 0.938}, {0.556, 0.1106, 3200, 0.828}, {0.25, 0.066, 8000, 0.907}};
    s.crossAfter = -1; s.steep = 0.863; s.deep = 1.69; s.crackle = 0.25; s.catalyst = 0.4;
    s.runnerLen = 0.34; s.plenum = 6; s.inLevel = 0.19; s.mechLevel = 0.18;
    s.intakeHiss = 0.35; s.exNoise = 0.6;                  // little air noise
    s.mass = 1490; s.vmax = 266; s.gears = 6;
    return s;
}
