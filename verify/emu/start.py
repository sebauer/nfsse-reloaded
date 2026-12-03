"""Game-like standing start in the EXE (Unicorn): automatic in N, revving, shift-up key -> D (0x48714).
Prints 0-60 / 0-100 mph, quarter mile (by speed integral and x1.25 world distance), first motion, launch rpm.
Writes the trace of the first run to $NFSSE_VERIFY_OUT/start_emu.txt (v rpm gear drive ax per tick)."""
import sys
from harness import *
MPH=2.23694
def run(auto=True,rev_ticks=60,ramp=None,trace=None,n=900):
    s=Sim(auto=auto); mu=s.mu
    w32(mu,D+0x65c94,1000)
    if auto: s.p(0x3e9,2); s.p(0x3ed,-1); s.p(0x3f1,0)
    ped=0
    def pedal():
        nonlocal ped
        if ramp: ped=min(255,ped+ramp)
        else: ped=255
        return ped
    for i in range(rev_ticks): s.tick(pedal() if rev_ticks else 0)
    if auto:
        s.p(0x3b1,ped)
        emu.call(mu,0x48714,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:2})
    t0=s.t; res={}; dist=0; tm=None; out=[]
    for i in range(n):
        s.tick(pedal()); st=s.state(); v=st['v']; dist+=v/30; t=(s.t-t0)/30
        if tm is None and v>0: tm=t-1/30
        out.append((v,st['rpm'],st['gear'],st['drive'],st['ax']))
        for k,thr in (('0-60',60/MPH),('0-100',100/MPH)):
            if k not in res and v>=thr: res[k]=round(t,2)
        if 'qm' not in res and dist>=402.336: res['qm']=(round(t,2),round(v*MPH,1))
        if 'qm_world' not in res and dist*1.25>=402.336: res['qm_world']=(round(t,2),round(v*MPH,1))
    res['first_motion']=round(tm,2); res['launch_rpm']=out[int(tm*30)+1][1]
    if trace: open(trace,'w').write('\n'.join('%.5f %d %d %.5f %.5f'%o for o in out))
    return res
if __name__=='__main__':
    print('auto, N->D at full revs      ',run(trace=out('start_emu.txt')))
    print('auto, N->D, key ramp 25/tick ',run(ramp=25,rev_ticks=0))
