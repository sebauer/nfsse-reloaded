"""Steering input 0x483e4 (keys) and 0x4853c (analog) in the EXE against a float model, 20000 random states.
usage: steer_input.py [car]
kb_model is a copy of car_model.gd's _steer_keys: if that changes, change kb_model too. an_model is the game's joystick
path as the port had it (rate limit towards the stick's angle); NFSSE Reloaded no longer uses it (analog devices set the
angle directly, CarModel.analog_target), so an_model only documents the EXE here (not reachable from car_model.gd)."""
import sys,json,struct,random,math
from common import *
import emu,le
from unicorn.x86_const import *
PBS=0x300000; CAR=0x310000
def w32(mu,a,v): mu.mem_write(a,struct.pack('<I',v&0xffffffff))
def r32(mu,a): return struct.unpack('<i',mu.mem_read(a,4))[0]
mu,_=emu.load()
car=sys.argv[1] if len(sys.argv)>1 else 'DVIPER'
raw=bytes.fromhex(car_json(car)['_raw'])
mu.mem_write(PBS,raw); mu.mem_write(CAR,b'\0'*0x600); w32(mu,CAR+0x479,PBS)
P=lambda o:struct.unpack_from('<i',raw,o)[0]
d=open(le.ORIG,'rb').read()
T=[struct.unpack_from('<i',d,le.dfo(0xec538)+4*i)[0]/65536 for i in range(34)]
def run(fn,steer,ctrl,v,a):
    w32(mu,CAR+0x18,steer); w32(mu,CAR+0x68,v)
    emu.call(mu,fn,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:ctrl,UC_X86_REG_EBX:a})
    return r32(mu,CAR+0x18)
# float model (what car_model.gd does), steer/target/a in units, v in m/s
def kb_model(steer,j,v,a=0.0,mult=1):
    jj=j+1 if j>=1 else j
    target=27.0 if jj>15 else (-27.0 if jj<-15 else 0.0)
    rate=P(0x300)*mult
    if v>=0 and target==0.0 and abs(a)<P(0x2ec)/65536*math.floor(v): target=a
    f=min(math.floor(abs(v))*P(0x310)/65536,1.5)
    f=min(P(0x30c)/65536-f,1.6)*rate
    if v>0 and abs(a)<64:
        if (a-steer>0 and target-steer>0) or (a-steer<0 and target-steer<0):
            f*=2**P(0x314)
            if target==0: f*=2
        else:
            f/=2**P(0x318)
            if target==0: f/=2
    f=min(f,abs(steer-target))
    return steer+f if target>steer else steer-f
def an_model(steer,j,v,a=0.0):
    jj=j+1 if j>=1 else j
    t=T[abs(jj)]*(1 if jj>=0 else -1)
    if v<0: a=0.0
    b=(v-18.0)/128 if v>18.0 else 0.0
    e=t-steer; f=a-steer
    if (e>0 and f>0): s=min(e,f)
    elif (e<0 and f<0): s=max(e,f)
    elif e>0: s=min(e,(4.0-b) if e>12 else (1.5-b))
    else: s=max(e,-((4.0-b) if e<-12 else (1.5-b)))
    return steer+s
random.seed(1); worst=[0,0]; n=0
for it in range(20000):
    steer=random.uniform(-30,30) if random.random()<0.8 else random.choice([0.0,27.0,-27.0,0.5])
    j=random.randint(-32,31); v=random.uniform(-10,80) if random.random()<0.9 else random.choice([0.0,13.9,27.8,41.7,55.6])
    a=random.choice([0.0,0.0,random.uniform(-0.001,0.001),random.uniform(-3,3)])
    si=int(round(steer*65536)); vi=int(round(v*65536)); ai=int(round(a*65536))
    s,vv,aa=si/65536,vi/65536,ai/65536
    for k,(fn,mod) in enumerate(((0x483e4,kb_model),(0x4853c,an_model))):
        e=run(fn,si,j+0x20,vi,ai)/65536; m=mod(s,j,vv,aa)
        if abs(e-m)>worst[k]: worst[k]=abs(e-m); print(k,'s=%.4f j=%d v=%.3f a=%.4f emu=%.5f model=%.5f'%(s,j,vv,aa,e,m))
print('worst abs diff (units): keys %.5f analog %.5f'%tuple(worst))
print('PBS 0x2ec..0x318',[P(o) for o in range(0x2ec,0x31c,4)])
print('T',T)
