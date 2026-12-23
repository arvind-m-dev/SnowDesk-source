import bpy as b,numpy as np,json,os
from mathutils import Vector
b.ops.wm.read_factory_settings(use_empty=True)
s=b.context.scene;s.render.fps=30;s.frame_end=96
for name,f in [('Walk',1),('Accelerate',31),('Run',45)]:s.timeline_markers.new(name,frame=f)
for i,id in enumerate(['midnight','kitten-pip']):
 data=json.load(open(id+'.json'))
 xyz=np.memmap(id+'.points',dtype='f',mode='r').reshape(96,-1,3)
 assert np.isfinite(xyz).all()
 mesh=b.data.meshes.new(id)
 mesh.from_pydata(xyz[0].tolist(),[],[f[:3] for f in data['faces']])
 obj=b.data.objects.new(id,mesh);s.collection.objects.link(obj)
 obj.location.x=(-1.82,2.46)[i]
 for c in data['rgb']:
  m=b.data.materials.new(id+' coat')
  m.diffuse_color=(*[v**2.2 for v in c],1);mesh.materials.append(m)
 mesh.polygons.foreach_set('material_index',np.array([f[3] for f in data['faces']],dtype='i'))
 mesh.polygons.foreach_set('use_smooth',np.ones(len(mesh.polygons),dtype=bool))
 mesh.update()
 base=obj.shape_key_add(name='Walk 01')
 keys=mesh.shape_keys;keys.use_relative=False
 for j in range(96):
  k=base if not j else obj.shape_key_add(name=f'Pose {j+1:02d}',from_mix=False)
  k.data.foreach_set('co',xyz[j].ravel());k.interpolation='KEY_LINEAR'
  keys.eval_time=k.frame;keys.keyframe_insert(data_path='eval_time',frame=j+1)
 print(id,xyz.min(axis=(0,1)),xyz.max(axis=(0,1)))
b.ops.object.camera_add(location=(.1,-12,2.4))
cam=s.camera=b.context.object;cam.data.type='ORTHO';cam.data.ortho_scale=9.1
center=Vector((.1,0,1.15))
cam.rotation_euler=(center-cam.location).to_track_quat('-Z','Y').to_euler()
s.render.engine='BLENDER_WORKBENCH'
s.render.resolution_x=960;s.render.resolution_y=384
s.render.resolution_percentage=100
def style(sh):
 sh.color_type='MATERIAL';sh.light='STUDIO';sh.show_specular_highlight=False
 sh.background_type='VIEWPORT';sh.background_color=(.18,.24,.34)
style(s.display.shading)
for screen in b.data.screens:
 for a in screen.areas:
  if a.type=='VIEW_3D':
   v=a.spaces.active;v.overlay.show_overlays=False;style(v.shading)
   r=v.region_3d;r.view_distance=7.2;r.view_location=center;r.view_rotation=cam.rotation_euler.to_quaternion();r.view_perspective='ORTHO'
s.frame_set(6);b.context.preferences.filepaths.save_version=0
b.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.getenv('VERSION','Classic')+'.blend'),compress=True)
for f in [6,54,57]:
 s.frame_set(f);s.render.filepath=os.path.abspath('pose%d.png'%f);b.ops.render.render(write_still=True)
