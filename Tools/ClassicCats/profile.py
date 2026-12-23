import bpy as b, numpy as np
obj=max([o for o in b.context.scene.objects if o.type=='MESH'],key=lambda o:len(o.data.vertices))
v=np.array([p.co[:] for p in obj.data.vertices])
for x in np.arange(-1.85,.1,.15):
 ring=v[(abs(v[:,0]-x)<.04)&(abs(v[:,1])<.55)&(v[:,2]>1.3)]
 if len(ring):print(round(x,2),np.round([np.max(ring[:,2]),np.min(ring[:,2]),np.max(abs(ring[:,1]))],2))
