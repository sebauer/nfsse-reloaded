"""Keyboard steering, EXE (Unicorn) vs car_model.gd (res://verify/steer_keys.gd): the real key input 0x483e4 is
called before every tick, on flat ground, automatic gearbox.
  speed cases: accelerate at full throttle to the target speed, then tap (3 ticks) or hold (45 ticks) the right
               key, full throttle kept
  named cases: standing start (wheelspin), full braking from speed, braking while steering
Prints the largest differences, the ticks where the axle flags (+0x425 / +0x426) differ, and the skid mark
axle-ticks (slide >= 60 with flag 1 or 2) on both sides.
usage: drive_keys.py [kmh ...] [--named]   (default: 50 100 150 200 km/h and the named cases)"""
import sys,json
from harness import *
CTRL={0:0x20,1:0x3f,-1:0}          # key -> control byte: j = ctrl - 0x20 (31 = full right, -32 = full left)
def exe_run(sched):
    s=Sim(auto=True); out=[]
    for th,br,key in sched:
        emu.call(s.mu,0x483e4,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:CTRL[key],UC_X86_REG_EBX:0})
        s.tick(th,br); f=65536.0
        out.append((s.g(0x68)/f,s.g(0x60)/f,s.g(0x74)/f,s.g(0x18)/f,s.g(0x405)/f,s.g(0x409)/f,s.g(0x425)&0xff,s.g(0x426)&0xff))
    return out
def gd_run(sched):
    src=out('keys_in.json'); dst=out('keys_out.txt')
    json.dump(dict(sched=sched),open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('steer_keys.gd','--in='+src,'--out='+dst,quiet=True)
    return [tuple(float(x) for x in l.split()) for l in open(dst)]
def ticks_to(kmh):
    """full-throttle ticks until the EXE car reaches kmh (keys centred)"""
    s=Sim(auto=True); n=0
    while s.g(0x68)/65536.0<kmh/3.6:
        emu.call(s.mu,0x483e4,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:0x20,UC_X86_REG_EBX:0}); s.tick(255); n+=1
    return n
def compare(name,sched):
    e=exe_run(sched); g=gd_run(sched)
    assert len(e)==len(g),(len(e),len(g))
    dmax=[0]*6; fd=0; se=sg=0; first=None
    for i,(a,b) in enumerate(zip(e,g)):
        for k in range(6): dmax[k]=max(dmax[k],abs(a[k]-b[k]))
        if (a[6],a[7])!=(int(b[6]),int(b[7])):
            fd+=1
            if first is None: first=i+1
        se+=(a[4]>=60 and a[6]&3!=0)+(a[5]>=60 and a[7]&3!=0)
        sg+=(b[4]>=60 and int(b[6])&3!=0)+(b[5]>=60 and int(b[7])&3!=0)
    print('%-15s max|diff| v %.3f vlat %.3f yaw %.3f steer %.4f slide_f %.2f slide_r %.2f | flag ticks differing %d%s | skid axle-ticks exe %d port %d | max steer exe %.2f'%(
        name,*dmax,fd,' (first %d)'%first if first else '',se,sg,max(a[3] for a in e)))
NAMED={
 'start':[(255,0,0)]*90,
 'brake150':[(255,0,0)]*291+[(0,255,0)]*90,
 'brake100_steer':[(255,0,0)]*155+[(0,255,1)]*60,
 'brake100_200':[(255,0,0)]*155+[(0,200,1)]*60,
}
if __name__=='__main__':
    speeds=[float(a) for a in sys.argv[1:] if not a.startswith('-')]
    named='--named' in sys.argv
    if not speeds and not named: speeds=[50,100,150,200]; named=True
    for kmh in speeds:
        n=ticks_to(kmh)
        for name,k,rest in (('tap',3,57),('hold',45,45)):
            compare('%3d km/h %s'%(kmh,name),[(255,0,0)]*n+[(255,0,1)]*k+[(255,0,0)]*rest)
    if named:
        for name,sched in NAMED.items(): compare(name,sched)
