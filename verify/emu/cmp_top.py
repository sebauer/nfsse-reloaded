"""Top end on flat ground, EXE vs Reloaded (accel.gd --raw --ingear, the harness's start state), long run.
usage: cmp_top.py [car=F512TR] [ticks=6000] [pedal=255]   prints v (mph), gear, rpm, drive force of both every 10 s
and the time each side first reaches 160 / 170 / 180 / 185 / 188 / 190 / 191 / 192 mph."""
import sys
from harness import *
MPH=2.24
def main(car='F512TR',n=6000,pedal=255):
    s=Sim(car=car); e=[]
    for i in range(n):
        s.tick(pedal); st=s.state(); e.append((st['v'],st['gear'],st['rpm'],st['drive']))
    tr=out('top_gd.txt')
    godot('accel.gd','--car='+car,'--raw','--ingear','--ticks=%d'%n,'--throttle=%r'%(pedal/255.0),'--trace='+tr,quiet=True)
    g=[(float(l.split()[1]),int(l.split()[4]),int(l.split()[2]),float(l.split()[5])) for l in open(tr)]
    print('   t |  EXE mph gear  rpm   drive |   gd mph gear  rpm   drive')
    for i in range(299,n,300):
        a=e[i]; b=g[i]
        print('%4ds | %7.2f %d %5d %7.3f | %7.2f %d %5d %7.3f'%((i+1)//30,a[0]*MPH,a[1],a[2],a[3],b[0]*MPH,b[1],b[2],b[3]))
    for m in (160,170,180,185,188,190,191,192):
        te=next(((i+1)/30 for i,x in enumerate(e) if x[0]*MPH>=m),None); tg=next(((i+1)/30 for i,x in enumerate(g) if x[0]*MPH>=m),None)
        print('%d mph: EXE %s s  gd %s s'%(m,te and round(te,1),tg and round(tg,1)))
    print('max mph: EXE %.2f  gd %.2f'%(max(x[0] for x in e)*MPH,max(x[0] for x in g)*MPH))
if __name__=='__main__':
    main(sys.argv[1] if len(sys.argv)>1 else 'F512TR',int(sys.argv[2]) if len(sys.argv)>2 else 6000,int(sys.argv[3]) if len(sys.argv)>3 else 255)
