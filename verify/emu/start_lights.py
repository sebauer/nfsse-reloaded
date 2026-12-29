"""Race start countdown in the EXE (Unicorn), the reference for race_start.gd (`verify/race_start.gd`):
- start lights 0x2dbbc (640x480 branch, [0x4c308] = 1) at every even clock value 0 ... 358: which shape it draws
  where (0x81214 hooked), and the cue calls 0x5257c (an empty `ret` in the EXE: no countdown sound);
- the bar's caller 0x3114a: lights only while [0x65c94] < 360 (0x168);
- shift keys 0x48714: ignored while [0x65c94] < 300, the key state +0x3d5 still follows the key; the same calls through
  Reloaded's rule (src/input/shift_keys.gd) and the car's gearbox part (`verify/race_start.gd --keys=...`) must give the
  same selector, key state and gear;
- the clock format 0x2d3ac: shown time = clock - 300 (0 before), mm:ss.t at 60 per second.
Prints the schedule and PASS / FAIL against the values race_start.gd uses."""
import struct
from harness import *
from unicorn import UC_HOOK_CODE
SHAPES={0x65768:'srdd',0x6576c:'srdl',0x65770:'syld',0x65774:'syll',0x65778:'sgrn'}
FLAGS=(0x65c9c,0x65c9e,0x65ca0,0x65ca2,0x65ca4,0x65ca6)

def lights():
    mu,_=emu.load()
    for i,a in enumerate(SHAPES): w32(mu,D+a,0x7000+i)          # sentinel shape pointers
    names={0x7000+i:n for i,n in enumerate(SHAPES.values())}
    w32(mu,D+0x4c308,1)                                       # 640x480 branch
    for f in FLAGS: mu.mem_write(D+f,struct.pack('<H',1))     # race init 0x6356c
    log=[]
    def hook(mu,addr,size,ud):
        sp=mu.reg_read(UC_X86_REG_ESP)
        if addr==0x81214:
            shp,x,y=struct.unpack('<III',mu.mem_read(sp+4,12)); log.append(('draw',names.get(shp,hex(shp)),x,y))
        elif addr==0x5257c:
            log.append(('cue',mu.reg_read(UC_X86_REG_EAX)))
    mu.hook_add(UC_HOOK_CODE,hook,begin=0x81214,end=0x81214)
    mu.hook_add(UC_HOOK_CODE,hook,begin=0x5257c,end=0x5257c)
    assert bytes(mu.mem_read(0x5257c,1))==b'\xc3'               # the cue routine is an empty stub
    for a in (0x81214,0x8a2a0): mu.mem_write(a,b'\xc3')        # draw shape / fill rect: log only
    res={}
    for clock in range(0,360,2):
        w32(mu,D+0x65c94,clock); log.clear()
        emu.call(mu,0x2dbbc)
        res[clock]=list(log)
    return res

KEY_CALLS=((296,2),(298,2),(300,2),(300,0),(300,2))   # up held through the countdown: no new press at 300;
                                                       # released and pressed again: N -> D
def shift_keys():
    s=Sim(auto=True); mu=s.mu
    s.p(0x3e9,2); s.p(0x3ed,-1); s.p(0x3f1,0); s.p(0x3d5,0); s.p(0x3bd,-1)
    r=[]
    for clock,key in KEY_CALLS:
        w32(mu,D+0x65c94,clock)
        emu.call(mu,0x48714,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:key})
        r.append((clock,key,s.g(0x3e9),s.g(0x3d5),s.g(0x3ed)))
    return r

def clock_fmt():
    mu,_=emu.load(); r=[]
    for c in (0,298,300,301,390,3900,300+3600+61*60+7):
        emu.call(mu,0x2d3ac,{UC_X86_REG_EAX:c})
        r.append((c,r32(mu,D+0x4b8c4),r32(mu,D+0x4b8c0),r32(mu,D+0x4b8bc)))
    return r

if __name__=='__main__':
    ok=True
    res=lights()
    prev=None
    for clock,log in res.items():
        draws=[(e[1],e[2],e[3]) for e in log if e[0]=='draw']
        cues=[e[1] for e in log if e[0]=='cue']
        sig=(tuple(n for n,_,_ in draws),tuple(cues))
        if sig!=prev or cues: print('clock %3d: %s  x %s  y %d  cues %s'%(clock,' '.join(n for n,_,_ in draws),[x for _,x,_ in draws],draws[0][2],cues))
        prev=sig
        # race_start.gd: lamp i (red 0..2, yellow 3..4) lit from clock 60 i; all green from 300
        exp=['sgrn']*5 if clock>=300 else [('srdl' if i<3 else 'syll') if clock>=60*i else ('srdd' if i<3 else 'syld') for i in range(5)]
        if [n for n,_,_ in draws]!=exp or [x for _,x,_ in draws]!=[0,130,260,390,520] or any(y!=1 for _,_,y in draws): ok=False; print('  MISMATCH, expected',exp)
    print('shift keys 0x48714 (clock, key, selector +0x3e9, key state +0x3d5, gear):')
    sk=shift_keys()
    for r in sk: print('  ',r)
    if [x[2] for x in sk]!=[2,2,2,2,3] or [x[3] for x in sk]!=[2,2,2,0,2]: ok=False; print('  MISMATCH')
    gd=[tuple(int(v) for v in l.split()[1:]) for l in godot('race_start.gd','--keys='+','.join('%d:%d'%c for c in KEY_CALLS),
        quiet=True).splitlines() if l.startswith('keys ')]
    print('  Reloaded (ShiftKeys + CarModel._shift_keys):',gd)
    if gd!=[tuple(x) for x in sk]: ok=False; print('  MISMATCH against the EXE')
    print('clock format 0x2d3ac (clock, minutes, seconds, tenths):')
    cf=clock_fmt()
    for r in cf: print('  ',r)
    for c,m,s_,t in cf:
        v=max(c-300,0) if c>300 else 0
        if (m,s_,t)!=(v//3600,v%3600//60,v%60//6): ok=False; print('  MISMATCH at',c)
    print('start_lights.py: '+('PASS' if ok else 'FAIL'))
