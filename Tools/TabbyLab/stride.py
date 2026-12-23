import bpy as b, numpy as np
s=b.context.scene
rig=next(o for o in s.objects if o.type=='ARMATURE')
for start,end in [(31,120),(201,280)]:
 if end>s.frame_end:continue
 for leg in ['HR','HL']:
  angles=[]
  for frame in range(start,end+1):
   s.frame_set(frame)
   v=rig.pose.bones[leg+'0'].vector
   angles.append(np.degrees(np.arctan2(v.x,-v.z)))
  print(rig.name,leg,start,'thigh sweep',round(np.ptp(angles),2),'peak step',round(np.abs(np.diff(angles)).max(),2))
