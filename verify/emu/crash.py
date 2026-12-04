"""Crash mode (rigid body, car mode 4), EXE (Unicorn) vs car_model.gd (res://verify/crash.gd), AL1.
The car is put next to a wall at an angle and coasts into it; the wall code 0x40461 -> 0x3fed4 starts the crash
(0x78204 -> 0x1cb14), then 0x1cfe0 runs every tick until the car is back in mode 2 (drive-on 0x1ceb4 or the reset
onto the road when the countdown body +0x80 runs out). Body memory and the body init 0x1e9cc with the car's PDN
(SIMDATA/CARFAMS/<car>.PDN) as the loader does it (0x512f7); the road frame car +0x8c..+0xb0 (0x7dbd8) before every
mode-2 tick as the traffic code 0x786d4 refreshes it. Camera / sound / replay calls are stubbed (the impact sound
0x52e40 is logged).
Two comparisons per case:
  car   Reloaded starts from the EXE's car state one tick before the hit and runs its own trigger, kick and crash
  body  Reloaded's body starts from the EXE's body right after the trigger tick (rigid body and walls alone)
Printed: crash start / end tick and how it ended on both sides, the largest differences of the body position,
velocity, angular velocity and up / forward axes over the first 15 and 45 ticks, and the end positions.
usage: crash.py [case ...] [-v]"""
import sys,json,math
from trk import *
BODY=0x338000; PDNB=0x339000
F=65536.0
def pdn_bytes(car):
    d=open(os.path.join(GAME,'SIMDATA','CARFAMS','%s.PDN'%car),'rb').read()
    return emu.huff_decode(d)          # own emulator instance: the decoder's buffers would overwrite the PBS
class CSim(TSim):
    def __init__(s,car='DVIPER',**kw):
        TSim.__init__(s,car=car,**kw)
        mu=s.mu
        mu.mem_write(BODY,b'\0'*0x100)
        mu.mem_write(PDNB,pdn_bytes(car))
        s.p(0x88,CAR); s.p(0xc0,BODY); s.p(0x47d,0); s.p(0x516,0); s.p(0x20,0)
        w32(mu,D+0x4da30,1); w32(mu,D+0x4dd58,0); w32(mu,D+0x4da2c,1); w32(mu,D+0x5c24c,CAR)
        emu.call(mu,0x1e9cc,{UC_X86_REG_EAX:PDNB,UC_X86_REG_EDX:CAR})
        s.p(0x512,2)
        s.sounds=[]
        def stub(addr,nargs=0,log=None,out=None):
            def hk(mu,a,size,ud):
                if log is not None: log(mu)
                if out is not None: out(mu)
                sp=mu.reg_read(UC_X86_REG_ESP); ra=struct.unpack('<I',mu.mem_read(sp,4))[0]
                mu.reg_write(UC_X86_REG_ESP,sp+4+4*nargs); mu.reg_write(UC_X86_REG_EIP,ra)
            mu.hook_add(UC_HOOK_CODE,hk,begin=addr,end=addr)
        for a in (0x64588,0x64978,0x64804,0x531dc,0x53214,0x7c030,0x781ac,0x7daec,0x7bf94):
            stub(a)
        def snd(mu):
            s.sounds.append((s.t,mu.reg_read(UC_X86_REG_EDX)&0xff,mu.reg_read(UC_X86_REG_EBX)&0xff,
                             struct.unpack('<i',struct.pack('<I',mu.reg_read(UC_X86_REG_ECX)))[0]/F))
        stub(0x52e40,2,log=snd)
        def volpan(mu):          # 0x7fb58(car, &vol, &pan): writes both
            w32(mu,mu.reg_read(UC_X86_REG_EDX),64); w32(mu,mu.reg_read(UC_X86_REG_EBX),64)
        stub(0x7fb58,0,out=volpan)
    def tick(s,throttle=0,brake=0):
        mu=s.mu
        if s.g(0x512)==4:
            emu.call(mu,0x1cfe0,{UC_X86_REG_EAX:CAR})
            s.t+=1
        else:
            emu.call(mu,0x7dbd8,{UC_X86_REG_EAX:CAR})
            TSim.tick(s,throttle,brake)
    def bstate(s):
        g=lambda o:r32(s.mu,BODY+o)/F
        return dict(t=s.t,mode=s.g(0x512),crash=s.g(0x4f2),timer=r32(s.mu,BODY+0x80),
            pos=[g(0x24),g(0x28),g(0x2c)],vel=[g(0x30),g(0x34),g(0x38)],w=[g(0x3c),g(0x40),g(0x44)],
            m=[g(4*i) for i in range(9)],car=[s.g(0)/F,s.g(4)/F,s.g(8)/F],head=(s.g(0x10)&0xffffff)*256.0/2**24,
            seg=s.g(0x48),v=s.g(0x68)/F,vy=s.g(0x58)/F,gear=s.g(0x3ed),sel=s.g(0x3e9),rpm=s.g(0x3c1),
            slide=s.g(0x405)/F,pitch=s.g(0xc)*256.0/2**24,roll=s.g(0x14)*256.0/2**24,yaw=s.g(0x74)/F)
    def cstate(s):
        """everything Reloaded needs to start from this car state"""
        f=F
        return dict(x=s.g(0)/f,y=s.g(4)/f,z=s.g(8)/f,head=(s.g(0x10)&0xffffff)/f,seg=s.g(0x48),
            vx=-s.g(0x54)/f,vz=s.g(0x5c)/f,vy=s.g(0x58)/f,yaw=s.g(0x74)/f,pitch=s.g(0xc)/f,roll=s.g(0x14)/f,
            ground=s.g(0x3fd),air=s.g(0x401),gear=s.g(0x3ed),sel=s.g(0x3e9),clutch=s.g(0x3f1),rpm=s.g(0x3c1),
            veng=s.g(0x6c)/f,limf=s.g(0x3d1)/f,limr=s.g(0x3cd)/f,surf=s.g(0x4a2))
# cases: segment, offset to the right (m), angle towards the right wall (1/256 circle), speed (m/s)
CASES={
 'right30':(150,9.0,22.0,55.0),
 'right45':(150,8.0,32.0,50.0),
 'left30':(400,-8.0,-24.0,58.0),
 'slow':(150,10.0,40.0,40.0),
}
def exe_run(seg,off,ang,v,n=700):
    s=CSim(); s.place(seg,offset=off,v=v)
    h=(s.g(0x10)+int(ang*65536))&0xffffff; s.p(0x10,h)
    a=h*2*math.pi/2**24
    s.p(0x54,int(-math.sin(a)*v*F)); s.p(0x5c,int(math.cos(a)*v*F)); s.p(0x68,int(v*F))
    pre=[]; rows=[]
    for i in range(n):
        pre.append(s.cstate())
        s.tick(0)
        rows.append(s.bstate())
    return s,pre,rows
def summary(rows):
    start=next((i for i,r in enumerate(rows) if r['mode']==4),None)
    end=None
    if start is not None: end=next((i for i in range(start,len(rows)) if rows[i]['mode']!=4),None)
    return start,end
def gd_run(cfg):
    src=out('crash_in.json'); dst=out('crash_out.txt')
    json.dump(cfg,open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('crash.gd','--in='+src,'--out='+dst,quiet=True)
    return [json.loads(l) for l in open(dst)]
def vd(a,b): return math.sqrt(sum((x-y)**2 for x,y in zip(a,b)))
def compare(name,rows,g,first,k):
    """rows: EXE body states, g: Reloaded's, both from the tick after the trigger on"""
    n=min(len(rows)-first,len(g))
    res={}
    for key in ('pos','vel','w','up','fwd'):
        mx=0.0
        for i in range(min(n,k)):
            e=rows[first+i]; r=g[i]
            if key=='up': a,b=e['m'][3:6],r['m'][3:6]
            elif key=='fwd': a,b=e['m'][6:9],r['m'][6:9]
            else: a,b=e[key],r[key]
            mx=max(mx,vd(a,b))
        res[key]=round(mx,3)
    return res
def run_case(name,verbose=False):
    seg,off,ang,v=CASES[name]
    s,pre,rows=exe_run(seg,off,ang,v)
    st,en=summary(rows)
    if st is None:
        print('%-8s no crash in the EXE'%name); return
    how='reset' if en is not None and rows[en]['v']==0 and rows[en]['crash']==0 and rows[en-1]['timer']<=1 else 'drive-on'
    print('%-8s EXE: crash on tick %d, back in mode 2 on tick %s (%s; %.1f s), sounds %s'%(name,st+1,en+1 if en is not None else '-',
        how if en is not None else '-',((en-st) if en is not None else 0)/30.0,[(t-st,a,b,round(c,2)) for t,a,b,c in s.sounds][:8]))
    stop=(en if en is not None else len(rows))+30
    # Reloaded from the car state of the tick before the hit
    cfg=dict(track='AL1',car='DVIPER',start='car',state=pre[st],ticks=stop-st)
    g=gd_run(cfg)
    gs=next((i for i,r in enumerate(g) if r['mode']==4),None)
    ge=next((i for i in range(gs,len(g)) if g[i]['mode']!=4),None) if gs is not None else None
    print('   car start : Reloaded crash on tick %s, back in mode 2 after %s ticks (EXE %s)'%(
        st+1+gs if gs is not None else '-',ge-gs if ge is not None else '-',en-st if en is not None else '-'))
    if gs is not None:
        print('   max |diff| first 15 / 45 ticks:',compare(name,rows,g,st,15),compare(name,rows,g,st,45))
    # Reloaded's body from the EXE's body after the trigger tick
    b=rows[st]
    cfg=dict(track='AL1',car='DVIPER',start='body',body=b,state=pre[st+1],ticks=stop-st-1)
    gb=gd_run(cfg)
    ge=next((i for i,r in enumerate(gb) if r['mode']!=4),None)
    print('   body start: back in mode 2 after %s ticks (EXE %s)'%(ge+1 if ge is not None else '-',en-st if en is not None else '-'))
    print('   max |diff| first 15 / 45 ticks:',compare(name,rows,gb,st+1,15),compare(name,rows,gb,st+1,45))
    if en is not None:
        e=rows[en]; print('   EXE end: car x %.2f z %.2f head %.1f v %.2f gear %d sel %d'%(e['car'][0],e['car'][2],e['head'],e['v'],e['gear'],e['sel']))
        if ge is not None:
            r=gb[ge]; print('   Reloaded end (body start): car x %.2f z %.2f head %.1f v %.2f gear %d sel %d'%(r['car'][0],r['car'][2],r['head'],r['v'],r['gear'],r['sel']))
    if verbose:
        for i in range(st,min(stop,len(rows))):
            e=rows[i]; j=i-st-1
            r=gb[j] if 0<=j<len(gb) else None
            print('%4d m%d t%3d pos %7.2f %6.2f %8.2f vel %6.2f %6.2f %6.2f w %6.2f %6.2f %6.2f up %5.2f %5.2f %5.2f'%((i+1,e['mode'],e['timer'])+tuple(e['pos']+e['vel']+e['w']+e['m'][3:6])))
            if r: print('       m%d t%3d pos %7.2f %6.2f %8.2f vel %6.2f %6.2f %6.2f w %6.2f %6.2f %6.2f up %5.2f %5.2f %5.2f'%((r['mode'],r['timer'])+tuple(r['pos']+r['vel']+r['w']+r['m'][3:6])))
if __name__=='__main__':
    names=[a for a in sys.argv[1:] if a in CASES] or list(CASES)
    for n in names: run_case(n,'-v' in sys.argv)
