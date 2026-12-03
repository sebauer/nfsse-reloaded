"""Car sound, EXE (Unicorn) vs CarSound (res://verify/sound_cmp.gd), tick by tick, on flat ground in the cockpit view.
The EXE side runs the car tick 0x408e0 plus the sound pass 0x53338 (engine / wind) and 0x7fcbc (skids); the sound
library calls are hooked and played into a small model of the 16 mixer channels (slot headers from
sandbox/cars/sounds/<bank>/<bank>.json, so the banks must be exported: python3 nfsse/bnk.py export ...).
usage: sound.py [scenario ...] [-vA:B]   (-v prints both rows for ticks A..B)
Per scenario: one-shots and squeal ticks, slide differences, the ticks where rpm / gear / pedal / one-shots /
channels differ, and channels that differ by only one step of vol / pitch / pan."""
import sys,json,os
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

SND=os.path.join(SANDBOX,'cars','sounds')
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
if __name__=='__main__':
    load_meta()
    V=None
    TOL=1
    args=[]
    for a in sys.argv[1:]:
        if a.startswith('-v'): V=[int(x) for x in a[2:].split(':')]
        else: args.append(a)
    for name in (args or SC):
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
