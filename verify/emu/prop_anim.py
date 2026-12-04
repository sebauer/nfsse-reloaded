"""Animated roadside props in the EXE (Unicorn), the reference for main.gd's prop_anim_frame (`verify/prop_anim.gd`).
The bitmap branch of the prop drawer 0x59490 (type 4) picks the sprite's texture pointer at 0x595f6..0x59639:
  flag bit 2 of the description: slot = +2 + 4 × ((clock / +9) % +8) + LOD,  else slot = +2 + LOD,
  pointer = [0x61ed8 + 4 slot], clock = race clock [0x65c94] (60 Hz, +2 per tick).
Runs that snippet for every animated description of every TRI in the game folder (plus a static one) over
clock 0 ... 600 and compares the slot with (clock // delay) % frames. Prints PASS / FAIL."""
import os,struct
from harness import *
import tri

DESCR=0x330000            # the description record (16 bytes, as in the TRI)
SLOTS=D+0x61ed8           # 256 texture pointers: marker 0x5000 + slot
SNIP=(0x595f6,0x59639)    # flag test ... texture pointer in ecx

def run(mu,rec,clock,lod=0):
    mu.mem_write(DESCR,rec); w32(mu,D+0x65c94,clock)
    mu.reg_write(UC_X86_REG_ECX,DESCR); mu.reg_write(UC_X86_REG_EBP,lod); mu.reg_write(UC_X86_REG_ESP,0x3e0000)
    mu.emu_start(SNIP[0],SNIP[1])
    return mu.reg_read(UC_X86_REG_ECX)-0x5000

if __name__=='__main__':
    mu,_=emu.load()
    assert bytes(mu.mem_read(0x595f6,3))==bytes.fromhex('f60104')       # test byte [ecx], 4
    assert bytes(mu.mem_read(0x59639,2))==bytes.fromhex('89d8')
    for s in range(256): w32(mu,SLOTS+4*s,0x5000+s)
    ok=True; n=0
    misc=os.path.join(GAME,'SIMDATA','MISC')
    for fn in sorted(os.listdir(misc)):
        if not fn.upper().endswith('.TRI'): continue
        d=open(os.path.join(misc,fn),'rb').read(); t=tri.parse(d)
        for i,ds in enumerate(t['prop_descr']):
            if ds['type']!=4: continue
            o=tri.PROPS+20+tri.PROP*i; rec=d[o:o+tri.PROP]
            bad=0
            for clock in range(0,602,2):
                for lod in (0,2):
                    # the raw byte +2: slot × 4, a few with low bits set (TR3 38: 0x0e)
                    want=rec[2]+lod+(4*((clock//ds['delay'])%ds['frames']) if ds['flags']&4 else 0)
                    bad+=run(mu,rec,clock,lod)!=want
            if ds['flags']&4:
                n+=1
                print('%-4s descr %2d slot %2d: %d frames x %2d ticks  %s'%(fn[:-4],i,ds['texture'],ds['frames'],
                      ds['delay'],'ok' if not bad else '%d differences'%bad))
            elif bad: print('%-4s descr %2d (static): %d differences'%(fn[:-4],i,bad))
            ok=ok and not bad
    print('prop animation (EXE 0x595f6 vs (clock // delay) %% frames, %d animated descriptions): %s'%(n,'PASS' if ok and n else 'FAIL'))
