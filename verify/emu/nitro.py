"""Nitro block 0x3ed8e..0x3eea8 of the engine force, EXE (Unicorn) vs car_model.gd (res://verify/nitro.gd).
Race start in N, the real pedal and shift-key input 0x48990 before every tick, flat ground, Viper.
- NITRO cheat ([0x4cca0] = 1, local player [0x4dd58] = car index, single machine [0x7d136] = 0): the keys N + Shift
  (key table [0x17ac8 + scancode]: N 0x31, LShift 0x2a) start a boost; the 100 Hz timer [0xd100] advances by
  10/3 per tick (1000 + floor(10 x tick / 3)).
- Without the cheat: the control word reader's flag [0x4ccac] (both shift bits, B + R + W with the automatic,
  0x48dfc / 0x49445) for human player 0 ([0x4da30] = 1 human).
Prints per case the largest differences (v, rpm), the ticks where gear / clutch / pedal / boost differ, the boost
ticks of both sides and the largest differences of v_engine (+0x6c) and the rear slide amount (+0x409).
usage: nitro.py [case ...]"""
import sys,json
from harness import *
# control word of 0x48990: bits 6..11 pedal (0 = throttle, 0x3f = brake, 30 = none), bit 12 up, bit 13 down
def word(th,br,key):
    ped=0 if th else (0x3f if br else 30)
    return (ped<<6)|(0x1000 if key==2 else 0)|(0x2000 if key==1 else 0)
KEYS=0x17ac8
def exe_run(auto,cheat,sched):
    s=Sim(auto=auto); mu=s.mu
    w32(mu,D+0x65c94,1000)                         # past the start countdown: 0x48714 acts on the keys
    s.p(0x3e9,2 if auto else 0); s.p(0x3ed,-1); s.p(0x3f1,0); s.p(0x3f9,0); s.p(0x3bd,-1); s.p(0x3d5,0)
    s.p(0x3b1,0); s.p(0x3b9,0); s.p(0x419,-1)
    w32(mu,D+0x4cca0,1 if cheat else 0); w32(mu,D+0x4dd58,s.g(0x47d)); mu.mem_write(D+0x7d136,b'\0\0')
    w32(mu,D+0x4da30,1); w32(mu,D+0xc31c,0)
    ebp=[0]
    def hk(mu,addr,size,ud): ebp[0]=mu.reg_read(UC_X86_REG_EBP)
    mu.hook_add(UC_HOOK_CODE,hk,begin=0x3eea8,end=0x3eea8)
    out=[]; t=0
    for n,th,br,key,nk,combo in sched:
        for i in range(n):
            t+=1
            w32(mu,D+0xd100,1000+t*10//3)
            mu.mem_write(D+KEYS+0x31,bytes([nk])); mu.mem_write(D+KEYS+0x2a,bytes([nk]))
            w32(mu,D+0x4ccac,combo)
            emu.call(mu,0x48990,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:word(th,br,0 if combo else key)})
            ebp[0]=0
            emu.call(mu,0x408e0,{UC_X86_REG_EAX:CAR})
            f=65536.0
            boost=int(ebp[0]==1)                   # ebp = 1 at 0x3eea8: the block forced this tick
            out.append((s.g(0x68)/f,s.g(0x3c1),s.g(0x3ed),s.g(0x3f1),s.g(0x3b1),s.g(0x6c)/f,s.g(0x409)/f,s.g(0x426)&0xff,boost))
    return out
def gd_run(auto,cheat,sched):
    src=out('nitro_in.json'); dst=out('nitro_out.txt')
    json.dump(dict(auto=auto,cheat=cheat,sched=sched),open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('nitro.gd','--in='+src,'--out='+dst,quiet=True)
    return [tuple(float(x) for x in l.split()) for l in open(dst)]
def runs(r,k):
    g=[]; start=None
    for i,x in enumerate(r+[(0,)*9]):
        if x[k] and start is None: start=i+1
        if not x[k] and start is not None: g.append((start,i)); start=None
    return g
CASES={
 # cheat: D and full throttle, N + Shift on ticks 20..29 (boost from standstill in first gear), again during the
 # lockout (tick 100) and after it (tick 170)
 'cheat_launch':(True,True,[(1,1,0,2,0,0),(18,1,0,0,0,0),(10,1,0,0,1,0),(70,1,0,0,0,0),(5,1,0,0,1,0),(65,1,0,0,0,0),
                            (5,1,0,0,1,0),(126,1,0,0,0,0)]),
 # cheat at speed in third gear, throttle released during the boost (the pedal stays forced)
 'cheat_speed':(True,True,[(1,1,0,2,0,0),(239,1,0,0,0,0),(2,1,0,0,1,0),(20,1,0,0,0,0),(60,0,0,0,0,0),(60,1,0,0,0,0)]),
 # cheat with the keys pressed while the clutch is open (in N): nothing, then in first gear of the manual
 'cheat_manual':(False,True,[(20,1,0,0,1,0),(1,1,0,2,1,0),(80,1,0,0,0,0),(1,1,0,2,0,0),(60,1,0,0,0,0),(2,1,0,0,1,0),
                             (60,1,0,0,0,0)]),
 # no cheat: B + R + W with the automatic, held from the launch for 60 ticks, then at speed for 30
 'combo':(True,False,[(1,1,0,2,0,0),(60,1,0,0,0,1),(120,1,0,0,0,0),(30,1,0,0,0,1),(60,0,0,0,0,0)]),
}
def compare(name,auto,cheat,sched):
    e=exe_run(auto,cheat,sched); g=gd_run(auto,cheat,sched)
    assert len(e)==len(g),(len(e),len(g))
    dv=max(abs(a[0]-b[0]) for a,b in zip(e,g)); dr=max(abs(a[1]-b[1]) for a,b in zip(e,g))
    de=max(abs(a[5]-b[5]) for a,b in zip(e,g)); ds=max(abs(a[6]-b[6]) for a,b in zip(e,g))
    diff=[i+1 for i,(a,b) in enumerate(zip(e,g)) if (a[2],a[3],a[4],a[8])!=(int(b[2]),int(b[3]),int(b[4]),int(b[8]))]
    print('%-13s max|diff| v %.3f m/s rpm %d v_engine %.3f slide_r %.2f | gear/clutch/pedal/boost differ on %d ticks%s | end v exe %.2f port %.2f'%(
        name,dv,dr,de,ds,len(diff),' (first %d)'%diff[0] if diff else '',e[-1][0],g[-1][0]))
    be,bg=runs(e,8),runs(g,8)
    print('   boost ticks exe %s%s'%(be,'' if be==bg else ' port %s'%bg))
    if '-v' in sys.argv:
        for i,(a,b) in enumerate(zip(e,g)):
            print('%4d exe v %6.2f rpm %5d g %2d cl %d p %3d ve %6.2f sr %6.2f fl %d b %d | port v %6.2f rpm %5d g %2d cl %d p %3d ve %6.2f sr %6.2f fl %d b %d'%((i+1,)+a+b))
if __name__=='__main__':
    names=[a for a in sys.argv[1:] if a in CASES] or list(CASES)
    for n in names: compare(n,*CASES[n])
