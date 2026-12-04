"""EXE car tick on a real TRI track: 0x408e0, segment update 0x4f534 (as 0x5056c does), vertical 0x38808 (as 0x382d0).
The TRI is read from $NFSSE_GAME/SIMDATA/MISC/<track>.TRI. Road edges / walls (0x4169d) stay active unless walls=False.
Run alone: places the Viper on AL1 node 18 and prints the state every 15 ticks at full throttle."""
import sys,struct,math,os
from harness import *
SEGTMP=0x3d0000
def tri_path(track): return os.path.join(GAME,'SIMDATA','MISC','%s.TRI'%track)
class TSim(Sim):
    def __init__(s,track='AL1',walls=True,**kw):
        Sim.__init__(s,**kw)
        mu=s.mu
        d=open(tri_path(track),'rb').read()
        rid,loop,chunks,unk=struct.unpack_from('<IHIH',d,0)
        s.count=chunks*4; s.closed=loop!=0
        mu.mem_write(TRK,d[0x98c:0x98c+s.count*36])
        w32(mu,D+0x57430,TRK)
        w32(mu,D+0x5bb88,(s.count-1) if s.closed else 0xffffffff)
        w32(mu,D+0x5bb80,1 if s.closed else 0)
        s.walls=walls
        if walls:
            # restore the original call bytes Sim NOPed (a relative call: no fixup involved)
            b=open(le.ORIG,'rb').read(); o=le.cfo(0x4169d); mu.mem_write(0x4169d,b[o:o+5])
        s.p(0x78,r32(mu,PBS+0x2e4)); s.p(0x7c,r32(mu,PBS+0x2e8))   # length / width as the loader copies them
        s.calls=[]
        def hk(mu,addr,size,ud):
            s.calls.append((s.t,addr,mu.reg_read(UC_X86_REG_EAX),mu.reg_read(UC_X86_REG_ECX)))
            # emulate 'ret' of a stubbed function
            sp=mu.reg_read(UC_X86_REG_ESP); ra=struct.unpack('<I',mu.mem_read(sp,4))[0]
            mu.reg_write(UC_X86_REG_ESP,sp+4); mu.reg_write(UC_X86_REG_EIP,ra)
        s.stubs=[0x5c6d4,0x52ea8]          # camera shake, sound one-shot
        for a in s.stubs: mu.hook_add(UC_HOOK_CODE,hk,begin=a,end=a)
    def node(s,i):
        o=TRK+36*i; b=bytes(s.mu.mem_read(o,36))
        x,y,z=struct.unpack_from('<3i',b,8); sl,sn,ori=struct.unpack_from('<3H',b,0x14)
        return dict(b=b,x=x,y=y,z=z,slope=sl,slant=sn,ori=ori)
    def place(s,seg,offset=0.0,ahead=3.0,v=0.0):
        """car on node seg, offset m to the right, ahead m along the road; heading = node orientation"""
        n=s.node(seg); h=n['ori']<<10
        a=(n['ori']&0x3fff)*2*math.pi/0x4000
        fx,fz=math.sin(a),math.cos(a); rx,rz=math.cos(a),-math.sin(a)
        x=n['x']/65536+fx*ahead+rx*offset; z=n['z']/65536+fz*ahead+rz*offset
        s.p(0,int(x*65536)); s.p(8,int(z*65536)); s.p(0x10,h&0xffffff); s.p(0x48,seg)
        s.p(4,n['y']); s.p(0x58,0); s.p(0x3fd,1); s.p(0x401,0); s.p(0xc,0); s.p(0x14,0)
        if v:
            # world velocity +0x54 positive towards -x
            s.p(0x54,int(-fx*v*65536)); s.p(0x5c,int(fz*v*65536)); s.p(0x68,int(v*65536))
        # settle the vertical state on the road
        emu.call(s.mu,0x38808,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:0})
    def tick(s,throttle=255,brake=0):
        s.p(0x3b1,throttle); s.p(0x3b9,brake)
        mu=s.mu
        emu.call(mu,0x408e0,{UC_X86_REG_EAX:CAR})
        w32(mu,SEGTMP,s.g(0x48))
        emu.call(mu,0x4f534,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:SEGTMP,UC_X86_REG_ECX:s.g(0x48)})
        s.p(0x48,r32(mu,SEGTMP))
        emu.call(mu,0x38808,{UC_X86_REG_EAX:CAR,UC_X86_REG_EDX:1})
        s.t+=1
    def vstate(s):
        f=65536.0; A=2**24
        return dict(t=s.t,x=s.g(0)/f,y=s.g(4)/f,z=s.g(8)/f,seg=s.g(0x48),v=s.g(0x68)/f,vlat=s.g(0x60)/f,vy=s.g(0x58)/f,
            road=s.g(0x389)/f,pitch=s.g(0xc)*360.0/A,roll=s.g(0x14)*360.0/A,head=(s.g(0x10)&0xffffff)*360.0/A,
            ground=s.g(0x3fd),air=s.g(0x401),slopef=s.g(0x3e1)/f,clutch=s.g(0x3f1),gear=s.g(0x3ed),rpm=s.g(0x3c1),
            dyf=s.g(0x371)/f,dyl=s.g(0x37d)/f,L=s.g(0x78)/f,W=s.g(0x7c)/f,steer=s.g(0x18)/f)
if __name__=='__main__':
    s=TSim()
    print('L,W',s.g(0x78)/65536,s.g(0x7c)/65536)
    s.place(18,offset=2.0)
    print(s.vstate())
    for i in range(300):
        s.tick(255)
        if i%15==0: print({k:(round(v,3) if isinstance(v,float) else v) for k,v in s.vstate().items()})
    print(s.calls[:10])
