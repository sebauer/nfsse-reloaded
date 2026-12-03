"""Full-throttle run, EXE vs a sandbox trace from accel.gd (pedals without ramp, as the emulator sets them):
  Godot --headless --path sandbox -s res://verify/accel.gd -- --raw --trace=$PWD/out/accel_gd.txt
  python cmp_accel.py out/accel_gd.txt [--manual]       (with --manual on both sides for the manual gearbox)
Prints the largest |dv|, |drpm|, |ddrive|, |dz| and the first tick with a big difference."""
import sys
from harness import *
def emu_trace(n=1500,**kw):
    s=Sim(**kw); out=[]
    for i in range(n):
        s.tick(); st=s.state(); out.append((s.t,st['v'],st['rpm'],st['rrpm'],st['gear'],st['drive'],abs(st['z'])))
    return out
if __name__=='__main__':
    auto='--manual' not in sys.argv
    e=emu_trace(auto=auto)
    g=[l.split() for l in open(sys.argv[1])]
    mx=[0,0,0,0]; first=None
    for a,b in zip(e,g):
        dv=abs(a[1]-float(b[1])); dr=abs(a[2]-int(b[2])); dg=a[4]!=int(b[4]); dd=abs(a[5]-float(b[5])); dz=abs(a[6]-float(b[6]))
        mx=[max(mx[0],dv),max(mx[1],dr),max(mx[2],dd),max(mx[3],dz)]
        if first is None and (dv>0.05 or dr>60 or dg): first=(a,b)
    print('max |dv| %.4f m/s  |drpm| %d  |ddrive| %.4f  |dz| %.2f m over %d ticks'%(*mx,len(g)),' first big diff:',first)
