import bpy as b, numpy as np, os, json, math
s=b.context.scene
rig=next(o for o in s.objects if o.type=='ARMATURE')
body=next(o for o in s.objects if o.type=='MESH' and len(o.data.vertices)>5000)
data=[]
for f in range(1,181):
 s.frame_set(f)
 data.append([[*p.head] for p in rig.pose.bones])
x=np.array(data)
ns=[p.name for p in rig.pose.bones]
for a,z in [(30,120),(1,180)]:
 d=np.linalg.norm(np.diff(x[a:z],n=2,axis=0),axis=2)
 print('acceleration',rig.name,[(n,round(float(d[:,i].max()),3),int(d[:,i].argmax()+a+2)) for i,n in enumerate(ns) if n.startswith(('FR','HR'))])
s.frame_set(1)
print('Height',body.dimensions.z)
