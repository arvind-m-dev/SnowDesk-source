import bpy as b,numpy as np
s=b.context.scene
o=next(o for o in s.objects if o.type=='MESH' and len(o.data.vertices)>5000)
rig=o.parent
mesh=o.data
base=np.array([v.co[:] for v in mesh.vertices])
for i in [1,44,155,161,166,171,176]:
 s.frame_set(i)
 coords=np.array([v.co[:] for v in o.evaluated_get(b.context.evaluated_depsgraph_get()).data.vertices])
 dz=(rig.pose.bones['spine1'].head-rig.data.bones['spine1'].head_local).z
 mask=(abs(base[:,0])<.84)&(base[:,2]<1.65)&(base[:,2]>1.1)&(abs(base[:,1])<.24)
 diff=(coords-base)[:,2]-dz
 print(i,'drop',round(diff[mask].min(),4),'rise',round(diff[mask].max(),4),'depth',round(np.ptp(coords[abs(coords[:,0])<.45,2]),3))
 if i==166:
  k=np.argmin(np.where(mask,diff,100))
  print(base[k],coords[k],[(o.vertex_groups[g.group].name,round(g.weight,3)) for g in mesh.vertices[int(k)].groups])
s.frame_set(166)
for n in ['spine1','FL0','FL1','FL2','FL3','HR0','HR1','HR2','HR3']:
 j=rig.pose.bones[n]
 print(n,np.round(j.head[:],2),np.round(j.tail[:],2))
