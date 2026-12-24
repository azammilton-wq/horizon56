import sys, time, numpy as np
from PIL import Image
from field import *
import draw
W="/tmp/claude-0/s/295636230570/scratchpad/work/"
def meshes(parts, k=1.25, only=None):
    out=[]
    for q in parts:
        if only and q.name not in only: continue
        t=time.time()
        V,T=polygonise(q.shape,q.low,q.high,q.cell*k)
        if q.keep is not None:
            m=q.keep(V); T=T[m[T].any(1)]
        e=.0006 if q.cell<.003 else .0012
        out.append((V,T,lambda p,q=q,e=e:(grad(q.fine,p,e),q.colour(p))))
        print(q.name,len(T),round(time.time()-t,2),end="; ")
    print()
    return out
def shots(ps,eyes,size=(440,900),fov=16):
    return np.concatenate([draw.picture(ps,e,t,size,fov) for e,t in eyes],1)
def ring(c,r,y,angs):
    c=np.array(c,float)
    return [(c+np.array([np.sin(a)*r,y,-np.cos(a)*r]),c) for a in angs]
