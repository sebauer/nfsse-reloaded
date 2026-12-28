"""Crash mode (rigid body, car mode 4), EXE (Unicorn) vs car_model.gd (res://verify/crash.gd), AL1, Viper.
The car is put 3 m off the road centre at an angle towards a wall and coasts into it (throttle 0); the wall code
0x40461 -> 0x3fed4 starts the crash (0x78204 -> 0x1cb14), then 0x1cfe0 runs every tick until the car is back in
mode 2: it drives on (0x1ceb4: slow, upright, facing along the road) or the countdown body +0x80 runs out and it is
put back on the road (0x1d8a8). Body memory and the body init 0x1e9cc with the car's PDN (SIMDATA/CARFAMS/<car>.PDN)
as the loader does it (0x512f7); the lane width table 0x7d15c as the track loader builds it (0x7df41); the road frame
car +0x8c..+0xb0 (0x7dbd8) before every mode-2 tick as the traffic code 0x786d4 refreshes it. Camera / replay /
force feedback calls are stubbed, the impact sound 0x52e40 is logged. Reloaded gets the PDN values from the EXE.
Two comparisons per case:
  car   Reloaded starts from the EXE's car state one tick before the hit and runs its own trigger, kick and crash
  body  Reloaded's body starts from the EXE's body right after the trigger tick (rigid body, walls, end checks)
The body tumbles chaotically: a 1/65536 difference flips one of the game's 1/256 cuts sooner or later and the two
runs part. Printed per case: the trigger tick, the largest body differences over the first 10 ticks (car / body
start: position, velocity, angular velocity, up axis), then for EXE / car / body start how the crash ends (D =
drives on, R = put back on the road), after how many ticks, and the car's end position along / across the road.
usage: crash.py [case ...] [-v]   (-v: body start, tick by tick)"""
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
        # lane width table 0x7d15c (built at track load, 0x7df41): word [l][m] = m x 256 / l for 1..3 lanes
        for l in range(1,4):
            for m in range(40): mu.mem_write(D+0x7d15c+l*0x50+2*m,struct.pack('<H',m*256//l))
        s.sounds=[]; s.end=0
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
            s.sounds.append((s.t,mu.reg_read(UC_X86_REG_EDX)&0xff,
                             struct.unpack('<i',struct.pack('<I',mu.reg_read(UC_X86_REG_ECX)))[0]/F))
        stub(0x52e40,2,log=snd)
        def volpan(mu):          # 0x7fb58(car, &vol, &pan): writes both
            w32(mu,mu.reg_read(UC_X86_REG_EDX),64); w32(mu,mu.reg_read(UC_X86_REG_EBX),64)
        stub(0x7fb58,0,out=volpan)
        def ended(kind):
            def hk(mu,a,size,ud): s.end=kind
            return hk
        mu.hook_add(UC_HOOK_CODE,ended(1),begin=0x1ceb4,end=0x1ceb4)     # drive on
        mu.hook_add(UC_HOOK_CODE,ended(2),begin=0x1d8a8,end=0x1d8a8)     # countdown ran out: back on the road
    def pdn(s):
        g=lambda o:r32(s.mu,BODY+o)/F
        return dict(half=[g(0x74),g(0x78),g(0x7c)],inertia=g(0x64),mass=g(0x60))
    def tick(s,throttle=0,brake=0):
        mu=s.mu; s.end=0
        # the world step's countdown of the impact sound threshold (0x1c881, not called by this harness otherwise)
        if r32(mu,D+0xa5d0): w32(mu,D+0xa5d0,r32(mu,D+0xa5d0)-1)
        else: w32(mu,D+0xa5d4,0x6666)
        if s.g(0x512)==4:
            emu.call(mu,0x1cfe0,{UC_X86_REG_EAX:CAR})
            s.t+=1
        else:
            emu.call(mu,0x7dbd8,{UC_X86_REG_EAX:CAR})
            TSim.tick(s,throttle,brake)
    def bstate(s):
        g=lambda o:r32(s.mu,BODY+o)/F
        A=256.0/2**24
        return dict(t=s.t,mode=s.g(0x512),end=s.end,timer=r32(s.mu,BODY+0x80),
            pos=[g(0x24),g(0x28),g(0x2c)],vel=[g(0x30),g(0x34),g(0x38)],w=[g(0x3c),g(0x40),g(0x44)],
            m=[g(4*i) for i in range(9)],car=[s.g(0)/F,s.g(4)/F,s.g(8)/F],head=(s.g(0x10)&0xffffff)*A,
            pitch=s.g(0xc)*A,roll=s.g(0x14)*A,seg=s.g(0x48),v=s.g(0x68)/F,gear=s.g(0x3ed),sel=s.g(0x3e9))
    def cstate(s):
        """everything Reloaded needs to start from this car state"""
        f=F
        return dict(x=s.g(0)/f,y=s.g(4)/f,z=s.g(8)/f,head=(s.g(0x10)&0xffffff)/f,seg=s.g(0x48),
            vx=-s.g(0x54)/f,vz=s.g(0x5c)/f,vy=s.g(0x58)/f,yaw=s.g(0x74)/f,pitch=s.g(0xc)/f,roll=s.g(0x14)/f,
            ground=s.g(0x3fd),air=s.g(0x401),gear=s.g(0x3ed),sel=s.g(0x3e9),clutch=s.g(0x3f1),rpm=s.g(0x3c1),
            veng=s.g(0x6c)/f)
# cases: segment, offset to the right (m), angle towards the right wall (1/256 circle), speed (m/s)
CASES={
 'r150a':(150,3.0,24.0,45.0), 'r150b':(150,3.0,32.0,60.0), 'r150c':(150,9.0,22.0,55.0), 'r150d':(150,10.0,40.0,40.0),
 'l150a':(150,-3.0,-45.0,45.0),'l150b':(150,-3.0,-24.0,60.0),
 'r400a':(400,3.0,24.0,45.0), 'r400b':(400,3.0,45.0,60.0), 'l400a':(400,-3.0,-45.0,60.0),'l400b':(400,-8.0,-24.0,58.0),
 'r700a':(700,3.0,45.0,45.0), 'l700a':(700,-3.0,-32.0,60.0),'l700b':(700,-3.0,-18.0,60.0),
 'tunnel':(1598,3.0,40.0,60.0),
}
def exe_run(seg,off,ang,v,n=400):
    s=CSim(); s.place(seg,offset=off,v=v)
    h=(s.g(0x10)+int(ang*65536))&0xffffff; s.p(0x10,h)
    a=h*2*math.pi/2**24
    s.p(0x54,int(-math.sin(a)*v*F)); s.p(0x5c,int(math.cos(a)*v*F)); s.p(0x68,int(v*F))
    pre=[]; rows=[]
    stop=n
    for i in range(n):
        pre.append(s.cstate())
        s.tick(0)
        rows.append(s.bstate())
        if rows[-1]['end'] and stop==n: stop=i+40      # 40 more ticks after the crash ended
        if i>=stop: break
    return s,pre,rows
def span(rows,key='mode'):
    """index of the first crash tick and of the first tick back in mode 2 after it"""
    st=next((i for i,r in enumerate(rows) if r['mode']==4),None)
    en=next((i for i in range(st,len(rows)) if rows[i]['mode']!=4),None) if st is not None else None
    return st,en
def gd_runs(cfgs):
    src=out('crash_in.json'); dst=out('crash_out.txt')
    json.dump(dict(runs=cfgs),open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('crash.gd','--in='+src,'--out='+dst,quiet=True)
    res=[[] for _ in cfgs]
    for l in open(dst):
        d=json.loads(l); res[d['run']].append(d)
    return res
def vd(a,b): return math.sqrt(sum((x-y)**2 for x,y in zip(a,b)))
def maxdiff(rows,g,k):
    res=[]
    for key in ('pos','vel','w','up'):
        mx=0.0
        for e,r in list(zip(rows,g))[:k]:
            a,b=(e['m'][3:6],r['m'][3:6]) if key=='up' else (e[key],r[key])
            mx=max(mx,vd(a,b))
        res.append(mx)
    return '%.3f %.3f %.3f %.3f'%tuple(res)
_road=None
def road_xy(seg,car):
    """car [TRI x, y, TRI z] -> metres along / across (right +) the road from the node of segment seg"""
    global _road
    if _road is None: _road=json.load(open(os.path.join(ROOT,'gamedata','tracks','AL1','AL1_road.json')))
    d=_road; dx=car[0]-d['x'][seg]; dz=car[2]-d['z'][seg]
    rx,rz=d['right_x'][seg],d['right_z'][seg]
    return dx*-rz+dz*rx, dx*rx+dz*rz
def ending(rows,st):
    """(kind D / R / -, ticks, along, across) of a run from its crash start index"""
    if st is None: return ('no crash',)
    en=next((i for i in range(st,len(rows)) if rows[i]['mode']!=4),None)
    if en is None: return ('-',len(rows)-st,0.0,0.0)
    r=rows[en]; kind={1:'D',2:'R'}.get(r['end'],'?')
    al,ac=road_xy(r['seg'],r['car'])
    return (kind,en-st,al,ac)
def fmt_end(e):
    return e[0] if len(e)==1 else '%s %3d t %6.1f %5.1f'%e
if __name__=='__main__':
    names=[a for a in sys.argv[1:] if a in CASES] or list(CASES)
    verbose='-v' in sys.argv
    runs=[]; cfgs=[]
    for name in names:
        s,pre,rows=exe_run(*CASES[name])
        st,en=span(rows)
        runs.append((name,s,pre,rows,st,en))
        if st is None: continue
        n=(en if en is not None else len(rows))-st+40
        cfgs.append(dict(track='AL1',car='DVIPER',start='car',state=pre[st],ticks=n,pdn=s.pdn()))
        cfgs.append(dict(track='AL1',car='DVIPER',start='body',body=rows[st],state=pre[st+1],ticks=n-1,pdn=s.pdn()))
    res=gd_runs(cfgs) if cfgs else []
    print('case    hit | max |diff| 10 ticks: pos vel w up  (car start | body start) | end: EXE | car start | body start'
          '  (D/R, ticks, m along / across the road)')
    k=0; same=0; total=0
    for name,s,pre,rows,st,en in runs:
        if st is None: print('%-7s no crash in the EXE'%name); continue
        gc,gb=res[k],res[k+1]; k+=2
        e_exe=ending(rows,st); gs,_=span(gc); e_car=ending(gc,gs) if gs is not None else ('no crash',)
        e_body=ending([rows[st]]+gb,0)
        print('%-7s %3d | %s | %s | %s | %s | %s'%(name,st+1,maxdiff(rows[st:],gc[gs:] if gs is not None else [],10),
            maxdiff(rows[st+1:],gb,10),fmt_end(e_exe),fmt_end(e_car),fmt_end(e_body)))
        total+=2; same+=(e_car[0]==e_exe[0])+(e_body[0]==e_exe[0])
        # impact sounds 0x52e40 (type 4 = wheels down: slot 37; 2: slot by impulse) over the first 15 crash ticks,
        # ticks counted from the crash start; the runs part after ~10 ticks, so later sounds differ anyway
        se=[(t-st,ty,round(imp,2)) for t,ty,imp in s.sounds if 0<=t-st<15]
        sc=[(i-gs,r['sound'],round(r['impact'],2)) for i,r in enumerate(gc) if gs is not None and 0<=i-gs<15 and r['sound']]
        sb=[(i+1,r['sound'],round(r['impact'],2)) for i,r in enumerate(gb) if i+1<15 and r['sound']]
        print('        impact sounds (tick, type, impulse): EXE %s | car start %s | body start %s'%(se,sc,sb))
        if verbose:
            for i in range(st,min(len(rows),st+1+len(gb))):
                e=rows[i]; r=gb[i-st-1] if i>st else None
                print('%4d m%d t%3d pos %7.2f %6.2f %8.2f vel %6.2f %6.2f %6.2f w %6.2f %6.2f %6.2f up %5.2f %5.2f %5.2f'%((i+1,e['mode'],e['timer'])+tuple(e['pos']+e['vel']+e['w']+e['m'][3:6])))
                if r: print('       m%d t%3d pos %7.2f %6.2f %8.2f vel %6.2f %6.2f %6.2f w %6.2f %6.2f %6.2f up %5.2f %5.2f %5.2f'%((r['mode'],r['timer'])+tuple(r['pos']+r['vel']+r['w']+r['m'][3:6])))
    print('same ending (D/R) as the EXE: %d of %d runs'%(same,total))
