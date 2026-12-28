"""Builds the live engine extension (docs/SOUND.md "Live engine") into native/engine_sim/bin/ (ignored by git).

  python native/engine_sim/build.py        needs: pip install ziglang (the compiler, in any venv), GODOT = the Godot binary

The C interface header comes from that Godot binary. Windows x86_64 only so far. Close the game first: a running game
locks the DLL. Without the build the game plays the engine from the game's samples."""
import os, subprocess, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent; BIN = HERE / "bin"; DLL = "engine_sim.windows.x86_64.dll"

def main():
    if sys.platform != "win32": sys.exit("only Windows x86_64 is supported so far")
    BIN.mkdir(exist_ok=True)
    if not (BIN / "gdextension_interface.h").exists():
        godot = os.environ.get("GODOT") or sys.exit("set GODOT to the Godot 4.7 binary")
        subprocess.run([godot, "--headless", "--dump-gdextension-interface", "--quit"], cwd=BIN, check=True, stdout=subprocess.DEVNULL)
    subprocess.run([sys.executable, "-m", "ziglang", "c++", "-target", "x86_64-windows-gnu", "-O2", "-std=c++17", "-shared", "-s",
        "-Wall", "-Wno-unused-function", "-I", str(BIN), str(HERE / "engine_sim.cpp"), "-o", str(BIN / DLL)], check=True)
    (BIN / "engine_sim.gdextension").write_text('[configuration]\nentry_symbol = "engine_sim_init"\ncompatibility_minimum = "4.7"\n\n'
        f'[libraries]\nwindows.x86_64 = "{DLL}"\n', encoding="utf8")
    print("built", BIN / DLL)

if __name__ == "__main__": main()
