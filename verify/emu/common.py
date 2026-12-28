"""Paths and the Godot runner shared by the emulation scripts.

Environment:
  NFSSE_GAME        game folder with NFS.EXE and SIMDATA (required, read only)
  NFSSE_VERIFY_OUT  scratch folder for exchange files and traces (default verify/emu/out, not committed)
  GODOT             Godot 4.5 binary (default /Applications/Godot.app/Contents/MacOS/Godot)
"""
import os,sys,json,subprocess
HERE=os.path.dirname(os.path.abspath(__file__))
ROOT=os.path.dirname(os.path.dirname(HERE))
TOOLKIT=os.path.join(ROOT,'toolkit')    # git submodule nfsse-toolkit
if not os.environ.get('NFSSE_GAME'):
    sys.exit('error: set NFSSE_GAME to your NFS SE game folder (read only)')
GAME=os.environ['NFSSE_GAME']
OUT=os.path.abspath(os.environ.get('NFSSE_VERIFY_OUT',os.path.join(HERE,'out')))
os.makedirs(OUT,exist_ok=True)
GODOT=os.environ.get('GODOT','/Applications/Godot.app/Contents/MacOS/Godot')
sys.path.insert(0,os.path.join(TOOLKIT,'nfsse'))      # emu.py / le.py (le reads NFSSE_GAME at import)

def out(name):
    return os.path.join(OUT,name)

def car_json(name='DVIPER'):
    return json.load(open(os.path.join(ROOT,'gamedata','cars','%s.json'%name)))

def godot(script,*args,timeout=240,quiet=False):
    """Runs res://verify/<script> headless with the user args; returns stdout. Script errors are printed
    (the caller then fails on a missing or short output file)."""
    r=subprocess.run([GODOT,'--headless','--path',ROOT,'-s','res://verify/'+script,'--']+list(args),
                     capture_output=True,text=True,timeout=timeout)
    txt=r.stdout+r.stderr
    if 'ERROR' in txt: print(txt[-3000:])
    elif not quiet: print('\n'.join(l for l in r.stdout.splitlines() if l and not l.startswith('Godot Engine')))
    return r.stdout
