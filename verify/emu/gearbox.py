"""Gearbox, EXE (Unicorn) vs car_model.gd (res://verify/gearbox.gd): race start in N (0x50901), the real pedal and
shift-key input 0x48990 (which calls 0x48714) before every tick, flat ground. Automatic: N -> D launch, launch
from revs, R and back, D -> N -> D at speed; manual: N -> 1st and up shifts, down shifts, N -> R.
Prints per case the largest differences (v, rpm), the ticks where gear / clutch / pedal differ, and both
sides' gear sequences.
usage: gearbox.py [case ...]"""
import sys,json
from harness import *
# control word of 0x48990: bits 6..11 pedal (0 = throttle, 0x3f = brake, 30 = none), bit 12 up, bit 13 down
def word(th,br,key):
    ped=0 if th else (0x3f if br else 30)
    return (ped<<6)|(0x1000 if key==2 else 0)|(0x2000 if key==1 else 0)
def exe_run(auto,sched):
    s=Sim(auto=auto); mu=s.mu
    w32(mu,D+0x65c94,1000)                         # past the start countdown: 0x48714 acts on the keys
    s.p(0x3e9,2 if auto else 0); s.p(0x3ed,-1); s.p(0x3f1,0); s.p(0x3f9,0); s.p(0x3bd,-1); s.p(0x3d5,0)
    s.p(0x3b1,0); s.p(0x3b9,0); s.p(0x419,-1)
    out=[]
    for n,th,br,key in sched:
        for i in range(n):
            emu.call(mu,0x48990,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:word(th,br,key)})
            emu.call(mu,0x408e0,{UC_X86_REG_EAX:CAR})
            out.append((s.g(0x68)/65536.0,s.g(0x3c1),s.g(0x3ed),s.g(0x3f1),s.g(0x3b1)))
    return out
def gd_run(auto,sched):
    src=out('gear_in.json'); dst=out('gear_out.txt')
    json.dump(dict(auto=auto,sched=sched),open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('gearbox.gd','--in='+src,'--out='+dst,quiet=True)
    return [tuple(float(x) for x in l.split()) for l in open(dst)]
def seq(r):
    g=[];
    for i,x in enumerate(r):
        if not g or g[-1][1]!=int(x[2]): g.append((i+1,int(x[2])))
    return g
CASES={
 # automatic
 'auto_start':(True,[(1,1,0,2),(299,1,0,0)]),                       # throttle and D on the same tick
 'auto_rev_start':(True,[(30,1,0,0),(1,1,0,2),(269,1,0,0)]),         # revving in N, then D
 'auto_reverse':(True,[(1,0,0,1),(5,0,0,0),(60,1,0,0),(30,0,1,0),(1,0,0,2),(1,0,0,0),(1,0,0,2),(90,1,0,0)]),
 'auto_neutral':(True,[(1,1,0,2),(200,1,0,0),(1,1,0,1),(40,1,0,0),(1,1,0,2),(120,1,0,0)]),
 # manual: up on every 60th tick, then down twice, then to N and R
 'manual_up':(False,[(1,1,0,2)]+[(59,1,0,0),(1,1,0,2)]*4+[(60,1,0,0)]),
 'manual_down':(False,[(1,1,0,2),(59,1,0,0),(1,1,0,2),(89,1,0,0),(1,0,0,1),(30,0,0,0),(1,0,0,1),(30,0,0,0),
                      (1,0,0,1),(150,0,1,0),(60,1,0,0)]),
}
def compare(name,auto,sched):
    e=exe_run(auto,sched); g=gd_run(auto,sched)
    assert len(e)==len(g),(len(e),len(g))
    dv=max(abs(a[0]-b[0]) for a,b in zip(e,g)); dr=max(abs(a[1]-b[1]) for a,b in zip(e,g))
    diff=[i+1 for i,(a,b) in enumerate(zip(e,g)) if (a[2],a[3],a[4])!=(int(b[2]),int(b[3]),int(b[4]))]
    print('%-13s max|diff| v %.3f m/s rpm %d | gear/clutch/pedal differ on %d ticks%s | min v exe %.2f port %.2f | end v exe %.2f port %.2f'%(
        name,dv,dr,len(diff),' (first %d)'%diff[0] if diff else '',min(a[0] for a in e),min(b[0] for b in g),e[-1][0],g[-1][0]))
    se,sg=seq(e),seq(g)
    if se!=sg: print('   gears exe ',se,'\n   gears port',sg)
if __name__=='__main__':
    names=[a for a in sys.argv[1:] if a in CASES] or list(CASES)
    for n in names: compare(n,*CASES[n])
