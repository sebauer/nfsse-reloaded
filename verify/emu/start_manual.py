"""Manual standing start in the EXE (Unicorn): revving in N, then shift-up key presses at a given rpm.
Prints 0-60 / 0-100 mph, quarter mile and the first shifts for shift points 5600 / 5900 / 5970 rpm."""
from harness import *
MPH=2.23694
def run(shift_at=5900,rev_ticks=60,n=900):
    s=Sim(auto=False); mu=s.mu
    w32(mu,D+0x65c94,1000)
    s.p(0x3ed,-1); s.p(0x3f1,0)
    key=lambda k: emu.call(mu,0x48714,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:k})
    for i in range(rev_ticks): s.tick(255)
    s.p(0x3b1,255); key(0); key(2)
    t0=s.t; res={}; dist=0; gears=[]
    for i in range(n):
        s.p(0x3b1,255)
        key(0)
        if s.g(0x3c1)>=shift_at and s.g(0x3f1)==1 and s.g(0x3ed)<5: key(2); gears.append((s.t-t0,s.g(0x3ed)))
        s.tick(255); st=s.state(); v=st['v']; dist+=v/30; t=(s.t-t0)/30
        for k,thr in (('0-60',60/MPH),('0-100',100/MPH)):
            if k not in res and v>=thr: res[k]=round(t,2)
        if 'qm' not in res and dist>=402.336: res['qm']=(round(t,2),round(v*MPH,1))
    res['shifts']=gears[:4]
    return res
if __name__=='__main__':
    for sa in (5600,5900,5970): print('manual shift at',sa,run(sa))
