"""Run in Blender against a saved tabby. Also export side-view rig inspection data."""
import bpy as b, numpy as np,json
s=b.context.scene
rig=next(o for o in s.objects if o.type=='ARMATURE')
o=max((m for m in s.objects if m.type=='MESH'),key=lambda m:len(m.data.vertices))
depth=[]
for f in [1]+list(range(151,181)):
 s.frame_set(f)
 g=o.evaluated_get(b.context.evaluated_depsgraph_get()).data
 v=np.empty(3*len(g.vertices),dtype='f')
 g.vertices.foreach_get('co',v)
 v=v.reshape(-1,3)
 # Track the same torso vertices. A tucked elbow can enter a world-space slice.
 if f==1:mask=np.abs(v[:,0])<.45
 depth.append(float(np.ptp(v[mask,2])))
 if f==1:
  edges=[[e.vertices[0],e.vertices[1]] for e in g.edges]
  bones=[[p.head[:],p.tail[:]] for p in rig.pose.bones]
  json.dump([v.tolist(),edges,bones],open(rig.name+'-mesh.json','w'))
print('torso',rig.name,depth[0],depth[16],min(depth),max(depth))
assert np.max(np.abs(np.asarray(depth)/depth[0]-1))<.04
m=json.load(open(rig.name+'-metrics.json'))
assert m['maxSlipPercent']<=2 and m['lowestZPercent']>=-1 and m['stanceSamples']>=180
