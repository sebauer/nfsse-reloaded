"""Runs the EXE's car tick 0x408e0 in Unicorn on a prepared car struct (flat fake track: one wide flat node,
the road edge / wall call at 0x4169d NOPed). Base class of every emulation script here.
Run alone: prints a few PBS-derived values and the EXE's full-throttle run (0-60, 0-100, quarter mile, vmax)."""
import sys,json,struct
from common import *
import emu,le
from unicorn import *
from unicorn.x86_const import *
D=0xE0000
PBS=0x300000; CAR=0x310000; TRK=0x320000
def r32(mu,a): return struct.unpack('<i',mu.mem_read(a,4))[0]
def w32(mu,a,v): mu.mem_write(a,struct.pack('<I',v&0xffffffff))
class Sim:
    def __init__(s,car='DVIPER',auto=True,rally=False,log=False):
        s.mu,_=emu.load()
        mu=s.mu
        j=car_json(car)
        mu.mem_write(PBS,bytes.fromhex(j['_raw']))
        mu.mem_write(CAR,b'\0'*0x600)
        w32(mu,CAR+0x479,PBS); w32(mu,CAR+0x47d,0)
        # fake track: one node, wide road, flat; mask 0
        mu.mem_write(TRK,b'\0'*0x1000); mu.mem_write(TRK,bytes([0x7f,0x7f,0x7f,0x7f]))
        mu.mem_write(TRK+36,bytes([0x7f,0x7f,0x7f,0x7f]))
        w32(mu,D+0x57430,TRK); w32(mu,D+0x5bb88,0)
        w32(mu,D+0x4dd54,5)            # "camera/player" index != car: no sound calls
        w32(mu,D+0x4f1bc,4)            # race running: rpm update active
        if rally:
            w32(mu,D+0x4dd2c,1)
            mu.reg_write(UC_X86_REG_EBP,CAR); mu.reg_write(UC_X86_REG_ESP,0x3e0000); mu.emu_start(0x50e79,0x50fcd)   # loader: rally mode rescales the PBS
        emu.call(mu,0x18990,{UC_X86_REG_EAX:PBS,UC_X86_REG_EDX:1 if auto else 0})
        emu.call(mu,0x3fb90,{UC_X86_REG_EAX:CAR})
        w32(mu,CAR+0x3e9,3 if auto else 0); w32(mu,CAR+0x3ed,0); w32(mu,CAR+0x419,0)
        w32(mu,CAR+0x3f1,1); w32(mu,CAR+0x3bd,-1); w32(mu,CAR+0x3fd,1)
        w32(mu,CAR+0x3c1,r32(mu,PBS+0xb0))
        assert bytes(mu.mem_read(0x4169d,1))==b'\xe8'; mu.mem_write(0x4169d,b'\x90'*5)   # no road edges / walls (0x40230)
        s.t=0
        if log:
            def bad(mu,acc,addr,size,val,ud): print('BAD',acc,hex(addr),hex(mu.reg_read(UC_X86_REG_EIP))); return False
            mu.hook_add(UC_HOOK_MEM_UNMAPPED,bad)
    def g(s,o): return r32(s.mu,CAR+o)
    def p(s,o,v): w32(s.mu,CAR+o,v)
    def tick(s,throttle=255,brake=0):
        s.p(0x3b1,throttle); s.p(0x3b9,brake)
        emu.call(s.mu,0x408e0,{UC_X86_REG_EAX:CAR})
        s.t+=1
    def state(s):
        f=65536.0
        return dict(t=s.t,v=s.g(0x68)/f,vlat=s.g(0x60)/f,z=s.g(0x08)/f,x=s.g(0)/f,rpm=s.g(0x3c1),rrpm=s.g(0x3c5),gear=s.g(0x3ed),
            clutch=s.g(0x3f1),cnt=s.g(0x3bd),drive=s.g(0x3e5)/f,ax=s.g(0x415)/f,limr=s.g(0x3cd)/f,limf=s.g(0x3d1)/f,veng=s.g(0x6c)/f,
            pedal=s.g(0x3b1),surf=s.g(0x4a2),head=s.g(0x10)/f)
def run(s,n=1200,verbose=True,throttle=255):
    MPH=2.23694; res={}; prev=None
    for i in range(n):
        s.tick(throttle); st=s.state(); v=st['v']; t=s.t/30.0
        if verbose and (i<12 or i%15==0 or (prev and prev['gear']!=st['gear'])):
            print('%4d v=%6.2f mph=%6.1f rpm=%5d rr=%5d g=%d cl=%d cnt=%2d drv=%6.2f ax=%6.2f limr=%5.2f veng=%6.2f z=%7.1f'%(s.t,v,v*MPH,st['rpm'],st['rrpm'],st['gear'],st['clutch'],st['cnt'],st['drive'],st['ax'],st['limr'],st['veng'],st['z']))
        for k,thr in (('0-60',60/MPH),('0-100',100/MPH)):
            if k not in res and v>=thr: res[k]=t
        for k,dist in (('qm_z',402.336),):
            if k not in res and abs(st['z'])>=dist: res[k]=(t,v*MPH)
        prev=st
    res['vmax']=v*3.6
    return res
if __name__=='__main__':
    s=Sim(log=True)
    mu=s.mu
    print('table',[r32(mu,PBS+0xb8+8*i)/65536 for i in range(0,51,5)])
    print('shift rpm',[r32(mu,PBS+0x28c+4*i) for i in range(10)])
    print({hex(o):s.g(o)/65536 for o in (0x43d,0x441,0x44d,0x451,0x455,0x459,0x45d,0x3cd,0x3d1)})
    print('surf',[r32(mu,D+0x4cc00+4*i) for i in range(12)])
    print(run(s,verbose='-v' in sys.argv))
