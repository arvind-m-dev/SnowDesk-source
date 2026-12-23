import bpy as b,os
from mathutils import Vector as V
s=b.context.scene
with b.data.libraries.load(os.path.abspath('Pip.blend'),link=False) as (src,dest):
 dest.objects=[n for n in src.objects if n=='Pip' or n.startswith('Pip •') or n.startswith(('Kohl','Iris','Catchlight','Whiskers','Inner ear','Smile','Rose nose','Philtrum','Pupil'))]
for o in dest.objects:
 if o:s.collection.objects.link(o)
for name,dx in [('Saffron',-3.03),('Pip',3.96)]:
 rig=b.data.objects[name];rig.location.x=dx
 print(name,len(rig.children))
cam=s.camera;cam.location=(0,-15,3.8)
cam.rotation_euler=(V((0,0,2.05))-cam.location).to_track_quat('-Z','Y').to_euler()
cam.data.ortho_scale=14.7
s.render.resolution_x=1224;s.render.resolution_y=492
for screen in b.data.screens:
 for a in screen.areas:
  if a.type=='VIEW_3D':
   r=a.spaces.active.region_3d
   r.view_rotation=cam.rotation_euler.to_quaternion();r.view_distance=11.2;r.view_location=(0,0,2.05)
s.frame_set(1);b.context.preferences.filepaths.save_version=0
b.ops.wm.save_as_mainfile(filepath=os.path.abspath('Playmates-Stride.blend'),compress=True)
