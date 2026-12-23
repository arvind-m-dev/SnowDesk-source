import bpy as b,math,os
from mathutils import Vector as V
s=b.context.scene
cam=s.camera
s.cycles.samples=3
s.render.resolution_x=460;s.render.resolution_y=400
s.render.film_transparent=True
for i,a in enumerate([0,.74,math.pi/2,math.pi]):
 target=V((1.74,0,2.72)) if i==2 else V((-.36,0,1.8))
 cam.data.ortho_scale=2.86 if i==2 else 7.4
 cam.location=target+V((12*math.sin(a),-12*math.cos(a),.68))
 cam.rotation_euler=(target-cam.location).to_track_quat('-Z','Y').to_euler()
 s.render.filepath=os.path.abspath(os.environ.get('LABEL','before')+str(i)+'.png')
 b.ops.render.render(write_still=True)
