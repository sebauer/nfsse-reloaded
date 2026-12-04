"""Driving aids and handbrake, EXE (Unicorn) vs car_model.gd (res://verify/aids.gd): ABS (car +0x492 / +0x4b6),
traction control (+0x48e / +0x4b2), the handbrake +0x3f5 (control word bit 0x8000) and the rpm clamp that sets the
same field. Flat ground, start in gear (harness), the real input before every tick: keyboard steering 0x483e4, then
the pedal / shift / handbrake input 0x48990 (keys) or 0x48a80 (analog brake). The tick flags [0x4f1bc] = 4 (input and
rpm every tick, as the port assumes) | 0x10 on every 4th tick (0x6348c: race clock % 8 == 0), which switches the aids
on (0x409e5). The aids are set on the car as the loader does (option on and PBS 0x334 / 0x338 > 0).
Prints per case the largest differences (v, v_lat, yaw, rpm, slide amounts), the ticks where gear / pedals / axle
flags / handbrake / ABS / TC differ, and the end speeds and the yaw sum (turn angle).
usage: aids.py [case ...] [-v]"""
import sys,json
from harness import *
CTRL={0:0x20,1:0x3f,-1:0}          # steering key (1 = right in the game's sense) -> control byte of 0x483e4
ANALOG=23                          # analog brake: control value 0x1e + 23 -> pedal (23 + 1) x 0x889 >> 8 = 204
def word(th,br,key,hb):
    """control word: bits 6..11 pedal (0 = throttle, 0x3f = brake, 30 = none; analog 0x1e + n), bit 12 up, bit 13
    down, bit 15 handbrake"""
    if br and br<1: ped=0x1e+ANALOG
    else: ped=0 if th else (0x3f if br else 30)
    return (ped<<6)|(0x1000 if key==2 else 0)|(0x2000 if key==1 else 0)|(0x8000 if hb else 0)
def exe_run(c):
    s=Sim(car=c['car'],auto=c['auto'],rally=c.get('rally',False)); mu=s.mu
    j=car_json(c['car']); raw=bytes.fromhex(j['_raw'])
    has=lambda o: struct.unpack_from('<i',raw,o)[0]>0
    s.p(0x492,int(c.get('abs',False) and has(0x334))); s.p(0x48e,int(c.get('tc',False) and has(0x338)))
    w32(mu,D+0x65c94,1000)                         # past the start countdown: 0x48714 acts on the keys
    s.p(0x3b1,0); s.p(0x3b9,0)
    out=[]; t=0
    for n,th,br,key,hb,shift in c['sched']:
        for i in range(n):
            w32(mu,D+0x4f1bc,4|(0x10 if t%4==0 else 0)); t+=1
            emu.call(mu,0x483e4,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:CTRL[key],UC_X86_REG_EBX:0})
            fn=0x48a80 if (br and br<1) else 0x48990
            emu.call(mu,fn,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:word(th,br,shift,hb)})
            emu.call(mu,0x408e0,{UC_X86_REG_EAX:CAR})
            f=65536.0
            out.append((s.g(0x68)/f,s.g(0x60)/f,s.g(0x74)/f,s.g(0x3c1),s.g(0x3ed),s.g(0x3b1),s.g(0x3b9),s.g(0x405)/f,
                        s.g(0x409)/f,s.g(0x425)&0xff,s.g(0x426)&0xff,s.g(0x3f5),s.g(0x4b6),s.g(0x4b2)))
    return out
def gd_run(c):
    src=out('aids_in.json'); dst=out('aids_out.txt')
    json.dump(c,open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('aids.gd','--in='+src,'--out='+dst,quiet=True)
    return [tuple(float(x) for x in l.split()) for l in open(dst)]
ACC=(1,1,0,0,0,0)                  # one tick of full throttle, straight
def acc(n): return (n,)+ACC[1:]
CASES={
 # ABS: full braking from about 170 km/h on keys, straight and with the right key held; with the option off for
 # comparison (wheels lock)
 'abs_brake':dict(car='ANSX',auto=True,abs=True,sched=[acc(300),(120,0,1,0,0,0)]),
 'abs_off_brake':dict(car='ANSX',auto=True,abs=False,sched=[acc(300),(120,0,1,0,0,0)]),
 'abs_brake_steer':dict(car='ANSX',auto=True,abs=True,sched=[acc(240),(90,0,1,1,0,0)]),
 # analog brake (pedal 204): with ABS the input sets the pedal at once (0x48b23)
 'abs_analog':dict(car='TSUPRA',auto=True,abs=True,sched=[acc(240),(90,0,0.8,0,0,0)]),
 # traction control: standing start in first gear, full throttle (and the same without it)
 'tc_launch':dict(car='ANSX',auto=True,abs=True,tc=True,sched=[acc(240)]),
 'tc_launch_supra':dict(car='TSUPRA',auto=True,abs=True,tc=True,sched=[acc(240)]),
 'tc_off_launch':dict(car='TSUPRA',auto=True,abs=True,tc=False,sched=[acc(240)]),
 'tc_launch_steer':dict(car='CZR1',auto=False,abs=True,tc=True,sched=[(40,1,0,1,0,0),(1,1,0,0,0,2),(80,1,0,-1,0,0)]),
 # handbrake turn: about 100 km/h, handbrake with the right key, then let go and drive on
 'handbrake_turn':dict(car='DVIPER',auto=True,sched=[acc(150),(25,0,0,1,1,0),(40,1,0,0,0,0)]),
 'handbrake_abs':dict(car='ANSX',auto=True,abs=True,tc=True,sched=[acc(150),(25,0,0,1,1,0),(40,1,0,0,0,0)]),
 'handbrake_brake':dict(car='ANSX',auto=True,abs=True,sched=[acc(150),(40,0,1,-1,1,0)]),
 'handbrake_throttle':dict(car='DVIPER',auto=True,sched=[acc(60),(60,1,0,-1,1,0),(30,1,0,0,0,0)]),
 # rally mode: the handbrake turns into brake 250 (0x40944)
 'rally_handbrake':dict(car='DVIPER',auto=True,rally=True,sched=[acc(150),(30,0,0,0,1,0),(30,1,0,0,0,0)]),
 # rpm clamp: manual, up to 4th, then down to 1st at speed: rpm passes 11000, +0x3f5 = 1 brakes the car
 'overrev':dict(car='DVIPER',auto=False,sched=[acc(70),(1,1,0,0,0,2),acc(90),(1,1,0,0,0,2),acc(120),(1,1,0,0,0,2),
                acc(240),(1,1,0,0,0,1),(4,1,0,0,0,0),(1,1,0,0,0,1),(4,1,0,0,0,0),(1,1,0,0,0,1),(60,1,0,0,0,0)]),
}
NAMES=('v','vlat','yaw','rpm','gear','pedal','brake','slide_f','slide_r','flags_f','flags_r','hb','abs','tc')
def compare(name,c):
    e=exe_run(c); g=gd_run(c)
    assert len(e)==len(g),(len(e),len(g))
    d=[max(abs(a[k]-b[k]) for a,b in zip(e,g)) for k in (0,1,2,3,7,8)]
    def differ(ks):
        return [i+1 for i,(a,b) in enumerate(zip(e,g)) if any(int(a[k])!=int(b[k]) for k in ks)]
    dp=differ((4,5,6)); df=differ((9,10)); da=differ((11,12,13))
    def first(l): return '%d%s'%(len(l),' (first %d)'%l[0] if l else '')
    yaw_e=sum(a[2] for a in e)/30.0; yaw_g=sum(b[2] for b in g)/30.0
    print('%-18s max|diff| v %.3f vlat %.3f yaw %.2f rpm %d slide f/r %.2f/%.2f | differ: gear/pedals %s, flags %s, hb/abs/tc %s | end v exe %.2f port %.2f | turn exe %.1f port %.1f'%(
        name,*d,first(dp),first(df),first(da),e[-1][0],g[-1][0],yaw_e,yaw_g))
    ne=sum(1 for a in e if a[11]); na=sum(1 for a in e if a[12]); nt=sum(1 for a in e if a[13])
    print('   exe ticks with handbrake %d, ABS active %d, TC active %d; port %d / %d / %d'%(
        ne,na,nt,sum(1 for b in g if b[11]),sum(1 for b in g if b[12]),sum(1 for b in g if b[13])))
    if '-v' in sys.argv:
        for i,(a,b) in enumerate(zip(e,g)):
            print('%4d exe '%(i+1)+' '.join('%s %.2f'%(n,x) for n,x in zip(NAMES,a)))
            print('     prt '+' '.join('%s %.2f'%(n,x) for n,x in zip(NAMES,b)))
if __name__=='__main__':
    names=[a for a in sys.argv[1:] if a in CASES] or list(CASES)
    for n in names: compare(n,CASES[n])
