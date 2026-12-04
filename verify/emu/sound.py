"""Car sound, EXE (Unicorn) vs CarSound (res://verify/sound_cmp.gd), tick by tick, on flat ground in the cockpit view.
The EXE side runs the car tick 0x408e0 plus the sound pass 0x53338 (engine / wind) and 0x7fcbc (skids); the sound
library calls are hooked and played into a small model of the 16 mixer channels (slot headers from
cars/sounds/<bank>/<bank>.json, so the banks must be exported: python3 toolkit/nfsse/bnk.py export ...).
usage: sound.py [scenario ...] [-vA:B]   (-v prints both rows for ticks A..B)
Per scenario: one-shots and squeal ticks, slide differences, the ticks where rpm / gear / pedal / one-shots /
channels differ, and channels that differ by only one step of vol / pitch / pan.
Two more scenarios (also run by default):
  oneshots  the crash one-shots as the game calls them, with random camera / car positions (0x7fb58 distance and
            angle): wall 0x52e40(2, 9) in the cockpit and outside, roadside object 0x52d2c(2, 10), landing
            0x52ea8(4, 1), crash-mode impact 0x52e40(2 / 4, 1) over a range of impulses -> slot, volume, pan of the
            start call, against CarSound._events with the same event and camera (sound_cmp.gd --oneshots)
  landing   the landing sound 0x52ea8 (from 0x38b44) on AL1 jumps, both sides driving with drive.py's controller on
            their own state (jumps.py --cases): ticks and |vy| of the EXE's calls vs CarModel.landed / landing
  ambient   the track-section sounds of 0x53338 on three tracks (tr6 = track 5, tr7 = track 7 with COLLSWMT, al =
            track 2): node modes set the car flags through the real 0x4008c, speed / surface / camera / front slide
            and the rand() values (0x91e04) given per tick; one-shots started (slot, channel, vol, pan), number of
            rand() calls and every active channel per tick vs CarSound.sound_pass (sound_cmp.gd --ambient)"""
import sys,json,os,random,math
from harness import *
NAMES={0x8169b:'vol',0x8179e:'pitch',0x8171b:'pan',0x95a7a:'start',0x8193c:'busy',0x81814:'stop',0x5c6d4:'shake',0x91e04:'rand'}
class SSim(Sim):
    """Sim with the sound code reachable: player 0 is the car, cockpit camera, effects volume 127."""
    def __init__(s,**kw):
        Sim.__init__(s,**kw)
        mu=s.mu; s.log=[]; s.nexth=100
        w32(mu,D+0x4dd54,0); w32(mu,D+0x4dd58,0); w32(mu,D+0x5c24c,CAR)
        w32(mu,D+0x4da67,127)          # sound fx volume of player 0
        w32(mu,D+0x4da6f,0)
        w32(mu,D+0xded4,1); w32(mu,D+0xded0,0); w32(mu,D+0xa814,0)
        w32(mu,D+0x4da12,1)            # track number
        CAM=0x330000; mu.mem_write(CAM,b'\0'*64); w32(mu,D+0x63df4,CAM)   # camera struct, mode 0
        w32(mu,D+0x17768,0xffffffff)
        w32(mu,D+0x49ecc,0)
        for i in range(16): w32(mu,D+0x5c2dc+8*i,0xffffffff); w32(mu,D+0x5c2e0+8*i,0xffffffff)
        # voices as 0x52670 leaves them
        for v,slot in ((7,1),(1,2),(5,0x29)): w32(mu,D+0x5c2dc+8*v,v); w32(mu,D+0x5c2e0+8*v,slot)
        def hook(mu,addr,size,ud):
            if addr in NAMES:
                r=lambda x: mu.reg_read(x)
                eax,edx,ebx,ecx=(r(UC_X86_REG_EAX),r(UC_X86_REG_EDX),r(UC_X86_REG_EBX),r(UC_X86_REG_ECX))
                n=NAMES[addr]; ret=0
                if n=='start': ret=s.nexth; s.nexth+=1; s.log.append((n,eax,edx,ebx,ecx,ret))   # slot, pan, vol, pitch
                elif n in('vol','pitch','pan'): s.log.append((n,eax,edx))
                elif n=='stop': s.log.append((n,eax))
                elif n=='busy': ret=1 if eax in s.busy else 0
                elif n=='rand': ret=0x4000
                esp=r(UC_X86_REG_ESP); ra=struct.unpack('<I',mu.mem_read(esp,4))[0]
                mu.reg_write(UC_X86_REG_ESP,esp+4); mu.reg_write(UC_X86_REG_EAX,ret); mu.reg_write(UC_X86_REG_EIP,ra)
        s.busy=set()
        s.hk=mu.hook_add(UC_HOOK_CODE,hook,begin=0x5c6d4,end=0x95a7b)
    def voices(s):
        return {i:(r32(s.mu,D+0x5c2dc+8*i),r32(s.mu,D+0x5c2e0+8*i)) for i in range(16) if r32(s.mu,D+0x5c2dc+8*i)!=-1}
    def sound(s,dist=1,pan=0):
        s.log=[]
        emu.call(s.mu,0x53338,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:pan,UC_X86_REG_EBX:dist})
        emu.call(s.mu,0x7fcbc)
        return s.log

SND=os.path.join(ROOT,'cars','sounds')
META={}
def load_meta():
    for b in ('VIPERSW','COLLSWWT'):
        for k,v in json.load(open(os.path.join(SND,b,b+'.json')))['slots'].items(): META[int(k)]=v
SC={ # name: (rpm0, [(ticks, throttle, brake, steer in game units, positive = right)])
 'accel':  (None,[(330,255,0,0),(60,0,0,0),(60,128,0,0),(60,0,0,0)]),
 'launch': (5500,[(200,255,0,0)]),
 'corner': (None,[(250,255,0,0),(60,255,0,20),(100,0,128,-20),(60,255,0,25)]),
 'brake':  (None,[(300,255,0,0),(150,0,255,0)]),
 'slalom': (None,[(200,255,0,0),(40,255,0,12),(40,128,0,-12),(40,0,0,12),(40,255,0,-27),(40,0,60,27)]),
}
class Lib:
    """the sound library's channels, as far as the game code can see them"""
    def __init__(s): s.ch={}
    def start(s,slot,pan,vol,pitch):
        m=META.get(slot)
        if m is None: return -8
        c=None
        for i in range(16):
            if m['flags']>>i&1 and not s.active(i): c=i; break
        if c is None:
            for i in range(16):
                if m['flags']>>i&1 and m['priority']>=s.ch[i]['prio']: c=i; break
        if c is None: return -9
        s.ch[c]=dict(slot=slot,vol=vol,pitch=pitch,pan=pan,prio=m['priority'],loop=m['loop'],left=0 if m['loop'] else m['samples']/m['rate']*30)
        return c
    def active(s,i):
        c=s.ch.get(i); return bool(c) and (c['loop'] or c['left']>0)
    def tick(s):
        for c in s.ch.values():
            if not c['loop'] and c['left']>0: c['left']-=1
def emu_run(name):
    rpm0,sched=SC[name]
    s=SSim(); mu=s.mu; lib=Lib()
    if rpm0: s.p(0x3c1,rpm0)
    for i in range(16): w32(mu,D+0x5c2dc+8*i,0xffffffff); w32(mu,D+0x5c2e0+8*i,0xffffffff)
    for v,slot in ((7,1),(1,2),(5,0x29)): w32(mu,D+0x5c2dc+8*v,lib.start(slot,64,0,64)); w32(mu,D+0x5c2e0+8*v,slot)
    ev=[]
    def hook(mu,addr,size,ud):
        if addr in NAMES:
            r=lambda x: mu.reg_read(x)
            eax,edx,ebx,ecx=(r(UC_X86_REG_EAX),r(UC_X86_REG_EDX),r(UC_X86_REG_EBX),r(UC_X86_REG_ECX))
            sg=lambda x: x-(1<<32) if x>>31 else x
            n=NAMES[addr]; ret=0
            if n=='start':
                ret=lib.start(eax,edx,ebx,ecx)
                if eax in range(0x20,0x26): ev.append((eax,ret,ebx,edx))
            elif n in('vol','pitch','pan'):
                c=lib.ch.get(eax)
                if c is not None and (n!='pitch' or 0<=sg(edx)<=127): c[n]=edx
            elif n=='stop':
                if eax in lib.ch: lib.ch[eax]['slot']=-1; lib.ch[eax]['loop']=False; lib.ch[eax]['left']=0
            elif n=='busy': ret=0 if lib.active(eax) else 1
            elif n=='rand': ret=0x4000
            esp=r(UC_X86_REG_ESP); ra=struct.unpack('<I',mu.mem_read(esp,4))[0]
            mu.reg_write(UC_X86_REG_ESP,esp+4); mu.reg_write(UC_X86_REG_EAX,ret&0xffffffff); mu.reg_write(UC_X86_REG_EIP,ra)
    mu.hook_del(s.hk); mu.hook_add(UC_HOOK_CODE,hook,begin=0x5c6d4,end=0x95a7b)
    rows=[]
    for n,th,br,st in sched:
        for i in range(n):
            del ev[:]; lib.tick()
            s.p(0x18,st<<16); s.tick(th,br); s.sound()
            row=dict(rpm=s.g(0x3c1),gear=s.g(0x3ed),pedal=s.g(0x3b1),sf=s.g(0x405)/65536,sr=s.g(0x409)/65536,ev=[list(e[:2]) for e in ev],ch={})
            for i,c in lib.ch.items():
                if lib.active(i): row['ch'][i]=[c['slot'],c['vol'],c['pitch'],c['pan']]
            rows.append(row)
    return rows
def gd_run(name):
    rpm0,sched=SC[name]
    src=out('snd_in.json'); dst=out('snd_out.txt')
    json.dump(dict(rpm0=rpm0 or 0,sched=sched),open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('sound_cmp.gd','--in='+src,'--out='+dst,quiet=True)
    return [json.loads(l) for l in open(dst)]

OUTP=0x3c0000      # scratch: 0x7fb58's outputs (angle, distance)
def oneshot_cases(n=400,seed=1):
    rnd=random.Random(seed); cases=[]
    q=lambda v:int(v*65536)/65536.0        # on the game's 16.16 grid
    for i in range(n):
        cam=[q(rnd.uniform(-1500,1500)),q(rnd.uniform(-50,50)),q(rnd.uniform(-1500,1500))]
        r=rnd.uniform(0.3,40.0); a=rnd.uniform(0,6.2832)
        car=[q(cam[0]+r*math.sin(a)),q(cam[1]+rnd.uniform(-6,6)),q(cam[2]+r*math.cos(a))]
        ev=('wall','wall','prop','land','crash','crash')[i%6]
        c=dict(ev=ev,in_car=ev=='wall' and i%12==0,side=rnd.choice((-1,1)),typ=rnd.choice((2,4)),car=car,cam=cam,
               yaw=q(rnd.uniform(0,256)))
        c['force']=int(rnd.uniform(0.4,6.0 if ev=='crash' else 40.0)*65536)
        cases.append(c)
    return cases
def emu_oneshots(cases):
    s=SSim(); mu=s.mu; res=[]
    R=lambda v:int(round(v*65536))
    def geo():
        emu.call(mu,0x7fb58,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:OUTP,UC_X86_REG_EBX:OUTP+4})
        return r32(mu,OUTP+4),r32(mu,OUTP)
    for c in cases:
        s.log=[]
        for k in range(3): s.p(4*k,R(c['car'][k])); w32(mu,D+0x49edc+4*k,R(c['cam'][k]))
        w32(mu,D+0x49f10,int(c['yaw']*65536))
        ev=c['ev']; f=c['force']
        if ev=='wall':
            d,a=(1,0xd70000 if c['side']>0 else 0x280000) if c['in_car'] else geo()
            emu.call(mu,0x52e40,{UC_X86_REG_EAX:-1,UC_X86_REG_EDX:2,UC_X86_REG_EBX:9,UC_X86_REG_ECX:f},stack=(d,a))
        elif ev=='prop':
            d,a=geo(); emu.call(mu,0x52d2c,{UC_X86_REG_EAX:-1,UC_X86_REG_EDX:2,UC_X86_REG_EBX:10,UC_X86_REG_ECX:0x10000},stack=(d,a))
        elif ev=='land':
            emu.call(mu,0x52ea8,{UC_X86_REG_EAX:-1,UC_X86_REG_EDX:4,UC_X86_REG_EBX:1,UC_X86_REG_ECX:f},stack=(1,0))   # as 0x38b22
        elif ev=='crash':
            d,a=geo(); emu.call(mu,0x52e40,{UC_X86_REG_EAX:-1,UC_X86_REG_EDX:c['typ'],UC_X86_REG_EBX:1,UC_X86_REG_ECX:f},stack=(d,a))
        st=[l for l in s.log if l[0]=='start']
        assert all(l[4]==64 for l in st),st
        res.append([st[-1][1],st[-1][3],st[-1][2]] if st else [])
    return res
def oneshots():
    cases=oneshot_cases()
    e=emu_oneshots(cases)
    src=out('snd_in.json'); dst=out('snd_out.txt')
    json.dump(dict(oneshots=cases),open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('sound_cmp.gd','--in='+src,'--out='+dst,quiet=True)
    g=[json.loads(l) for l in open(dst)]
    assert len(g)==len(e),(len(g),len(e))
    stat={}
    for c,a,b in zip(cases,e,g):
        k='%s%s'%(c['ev'],' cockpit' if c['in_car'] else '')
        st=stat.setdefault(k,dict(n=0,same=0,off1=0,bad=[],slots=set()))
        st['n']+=1
        if a: st['slots'].add(a[0])
        if a==b: st['same']+=1
        elif a and b and a[0]==b[0] and abs(a[1]-b[1])<=1 and abs(a[2]-b[2])<=1: st['off1']+=1
        else: st['bad'].append((a,b,c['force']/65536.0))
    for k,st in stat.items():
        print('oneshots %-13s %3d cases, slots %s: same %d, vol / pan off by 1: %d, differ: %d %s'%(k,st['n'],sorted(st['slots']),st['same'],st['off1'],len(st['bad']),st['bad'][:4]))
# --- ambient: the track-section sounds of 0x53338 (node modes -> car flags by the real 0x4008c) ---
AMB_TRACKS={'tr6':5,'tr7':7,'al':2}     # track number [0x4da12] per scenario
def amb_ticks(name,seed=7):
    """per tick: node mode, speed (16.16 m/s), surface, slide front (16.16), cockpit or camera (dist, angle),
    three rand() values (32 bit; the third one often below 2185 so that slot 80 fires)"""
    rnd=random.Random(seed); ticks=[]
    def seg(n,mode,v0,v1,surf=0,sf=0.0,outside=None):
        for i in range(n):
            v=v0+(v1-v0)*i/max(n-1,1)
            r=[rnd.getrandbits(32) for _ in range(3)]
            if rnd.random()<0.3: r[2]=(r[2]&0xffff0000)|rnd.choice((0,1,2184,2185,rnd.randrange(2185)))
            d,a=(1,0) if outside is None else outside
            ticks.append(dict(mode=mode,v=int(v*65536),surf=surf,sf=int(sf*65536),in_car=outside is None,dist=d,angle=a,rand=r))
    if name=='tr6':    # TR6: tunnel 4, bridge 18 (= bridge + roadside right), road
        seg(20,3,20,25); seg(150,4,25,45); seg(40,4,45,30,outside=(0x80000,0x30))
        seg(150,18,0,70.9); seg(20,18,30,30,sf=3.5); seg(30,18,40,40,outside=(0x120000,0xc8))
        seg(40,3,40,40); seg(20,3,30,30,sf=2.0); seg(20,4,30,30,sf=2.0)
    elif name=='tr7':  # TR7 (COLLSWMT): roadside left 17 = slot 61 at pitch 0, 62 refused, bridge 5, tunnel 4, right 15
        seg(40,17,0,30); seg(40,3,30,30); seg(60,5,30,50); seg(30,17,50,50); seg(30,15,50,50); seg(40,3,50,20)
        seg(30,4,20,20); seg(30,14,20,20)
    elif name=='al':   # AL2/AL3-like (track 2): bridge 5 swings the wind pitch, tunnel 4 / 9, roadside 14 / 15, canopy 8
        seg(20,3,10,30); seg(80,5,30,60); seg(30,5,60,60,outside=(0x60000,0xa0)); seg(40,4,40,40); seg(20,9,40,40,outside=(0x30000,0x10))
        seg(30,14,40,40); seg(30,15,40,40); seg(40,3,40,40); seg(30,8,40,40); seg(30,3,30,30,surf=2)
    return ticks
def load_meta_bank(coll):
    meta={}
    for b in ('VIPERSW',coll):
        for k,v in json.load(open(os.path.join(SND,b,b+'.json')))['slots'].items(): meta[int(k)]=v
    return meta
def emu_ambient(name,ticks):
    track=AMB_TRACKS[name]
    META.clear(); META.update(load_meta_bank('COLLSWMT' if track==7 else 'COLLSWWT'))
    s=SSim(); mu=s.mu; lib=Lib()
    w32(mu,D+0x4da12,track)
    s.p(0x3c1,4000); s.p(0x3b1,200); s.p(0x409,0); s.p(0x411,0)
    for i in range(16): w32(mu,D+0x5c2dc+8*i,0xffffffff); w32(mu,D+0x5c2e0+8*i,0xffffffff)
    for v,slot in ((7,1),(1,2),(5,0x29)): w32(mu,D+0x5c2dc+8*v,lib.start(slot,64,0,64)); w32(mu,D+0x5c2e0+8*v,slot)
    ev=[]; feed=[]; nr=[0]
    def hook(mu,addr,size,ud):
        if addr in NAMES:
            r=lambda x: mu.reg_read(x)
            eax,edx,ebx,ecx=(r(UC_X86_REG_EAX),r(UC_X86_REG_EDX),r(UC_X86_REG_EBX),r(UC_X86_REG_ECX))
            sg=lambda x: x-(1<<32) if x>>31 else x
            n=NAMES[addr]; ret=0
            if n=='start':
                ret=lib.start(eax,edx,ebx,ecx)
                if 0x20<=eax<=0x25 or eax==0x50: ev.append([eax,ret,ebx,edx])
            elif n in('vol','pitch','pan'):
                c=lib.ch.get(eax)
                if c is not None and (n!='pitch' or 0<=sg(edx)<=127): c[n]=edx
            elif n=='stop':
                if eax in lib.ch: lib.ch[eax]['slot']=-1; lib.ch[eax]['loop']=False; lib.ch[eax]['left']=0
            elif n=='busy': ret=0 if lib.active(eax) else 1
            elif n=='rand': ret=feed.pop(0) if feed else 0x4000; nr[0]+=1
            esp=r(UC_X86_REG_ESP); ra=struct.unpack('<I',mu.mem_read(esp,4))[0]
            mu.reg_write(UC_X86_REG_ESP,esp+4); mu.reg_write(UC_X86_REG_EAX,ret&0xffffffff); mu.reg_write(UC_X86_REG_EIP,ra)
    mu.hook_del(s.hk); mu.hook_add(UC_HOOK_CODE,hook,begin=0x5c6d4,end=0x95a7b)
    rows=[]
    for t in ticks:
        del ev[:]; feed[:]=t['rand']; nr[0]=0; lib.tick()
        mu.mem_write(TRK+7,bytes([t['mode']]))
        emu.call(mu,0x4008c,{UC_X86_REG_EAX:CAR})                    # node mode -> +0x4aa / +0x4c6 / +0x4ca / +0x4ce
        s.p(0x70,t['v']); s.p(0x4a2,t['surf']); s.p(0x405,t['sf'])
        emu.call(mu,0x53338,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:t['angle']<<16,UC_X86_REG_EBX:t['dist']})
        emu.call(mu,0x7fcbc)
        row=dict(ev=[list(e) for e in ev],nrand=nr[0],ch={},flags=[s.g(o) for o in (0x4aa,0x4c6,0x4ca,0x4ce)])
        for i,c in lib.ch.items():
            if lib.active(i): row['ch'][i]=[c['slot'],c['vol'],c['pitch'],c['pan']]
        rows.append(row)
    return rows
def ambient(names=None):
    for name in names or AMB_TRACKS:
        ticks=amb_ticks(name)
        e=emu_ambient(name,ticks)
        src=out('snd_in.json'); dst=out('snd_out.txt')
        json.dump(dict(ambient=ticks,track=AMB_TRACKS[name]),open(src,'w'))
        if os.path.exists(dst): os.remove(dst)
        godot('sound_cmp.gd','--in='+src,'--out='+dst,quiet=True)
        g=[json.loads(l) for l in open(dst)]
        assert len(g)==len(e),(len(g),len(e))
        bad={}; slots={}; n80=0; n33=0
        for i,(a,b) in enumerate(zip(e,g)):
            bch={int(k):v for k,v in b['ch'].items()}
            if a['ev']!=b['ev']: bad.setdefault('events',[]).append(i)
            if a['nrand']!=b['nrand']: bad.setdefault('rand calls',[]).append(i)
            for x in a['ev']: n80+=x[0]==0x50; n33+=x[0]==0x21
            for c in set(a['ch'])|set(bch):
                if a['ch'].get(c)!=bch.get(c): bad.setdefault('ch%d'%c,[]).append(i)
            for c,v in a['ch'].items(): slots.setdefault(c,set()).add(v[0])
            if V and V[0]<=i<V[1]: print(i,ticks[i]['mode'],ticks[i]['v']>>16,'EMU',a,'\n   GD ',b)
        print('ambient %-4s track %d: %d ticks, slot 33 starts %d, slot 80 starts %d, channels/slots %s | mismatching ticks:'%(
              name,AMB_TRACKS[name],len(e),n33,n80,{c:sorted(v) for c,v in sorted(slots.items())}),
              {k:(len(v),v[:6]) for k,v in bad.items()} or 'none')
    META.clear(); load_meta()
LAND_CASES=((340,67.0),(295,66.0),(160,60.0),(340,50.0),(340,40.0))
def landing(full=False):
    import cmp_trk
    runs=[(18,0.0,6600)] if full else [(s_,v,150) for s_,v in LAND_CASES]
    for seg,v0,n in runs:
        o,g=cmp_trk.run(n,seg=seg,v0=v0,every=0,closed=True,verbose=False)
        e=[(t+1,round(ecx/65536.0,2)) for t,a,_,ecx in cmp_trk.LAST.calls if a==0x52ea8]
        gl=[(i+1,round(r[16],2)) for i,r in enumerate(g) if r[15]]
        print('landing seg %4d v0 %4.1f: EXE (tick, |vy|) %s | Reloaded %s'%(seg,v0,e,gl))
if __name__=='__main__':
    V=None
    TOL=1
    args=[]
    for a in sys.argv[1:]:
        if a.startswith('-v'): V=[int(x) for x in a[2:].split(':')]
        else: args.append(a)
    load_meta()
    if not args or 'oneshots' in args: oneshots()
    if not args or 'landing' in args: landing()
    if not args or 'ambient' in args: ambient()
    if 'landing-full' in args: landing(True)
    for name in (args or SC):
        if name not in SC: continue
        e=emu_run(name); g=gd_run(name)
        assert len(e)==len(g),(len(e),len(g))
        bad={}; close={}; mx={'sf':0,'sr':0}; n_ev=0; n_sk=[0,0]
        for i,(a,b) in enumerate(zip(e,g)):
            bch={int(k):v for k,v in b['ch'].items()}
            for k in ('rpm','gear','pedal'):
                if abs(a[k]-b[k])>(3 if k=='rpm' else 0): bad.setdefault(k,[]).append(i)
            for k in ('sf','sr'): mx[k]=max(mx[k],abs(a[k]-b[k]))
            if a['ev']!=b['ev']: bad.setdefault('events',[]).append(i)
            n_ev+=len(a['ev']); n_sk[0]+=4 in a['ch'] and a['ch'][4][0]>37; n_sk[1]+=12 in a['ch']
            for c in set(a['ch'])|set(bch):
                x=a['ch'].get(c); y=bch.get(c)
                if x==y: continue
                if x and y and x[0]==y[0] and all(abs(p-q)<=TOL for p,q in zip(x[1:],y[1:])): close[c]=close.get(c,0)+1
                else: bad.setdefault('ch%d'%c,[]).append(i)
            if V and V[0]<=i<V[1]: print(i,'EMU',a,'\n   GD ',b)
        print('%-7s %d ticks, %d one-shots, squeal ticks front %d rear %d | max slide diff front %.3f rear %.3f | mismatching ticks:'%(name,len(e),n_ev,n_sk[0],n_sk[1],mx['sf'],mx['sr']),
              {k:(len(v),v[:6]) for k,v in bad.items()} or 'none','| off by one step:',close or 'none')
