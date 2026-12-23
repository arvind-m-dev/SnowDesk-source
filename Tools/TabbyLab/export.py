import time
objects=[body]+[o for o,n in features]
for o in objects:
 assert all(len(v.groups)<=4 and abs(sum(g.weight for g in v.groups)-1)<.0001 for v in o.data.vertices)
tri=sum(sum(len(p.vertices)-2 for p in o.data.polygons) for o in objects)
times=[];slip=[];depth=[];track={};motion=[]
dg=b.context.evaluated_depsgraph_get()
for f in range(1,s.frame_end+1):
 start=time.perf_counter()
 s.frame_set(f)
 mesh=body.evaluated_get(dg).data
 xyz=np.empty(len(mesh.vertices)*3,'f');mesh.vertices.foreach_get('co',xyz)
 xyz=xyz.reshape(-1,3)
 times.append(1000*(time.perf_counter()-start))
 assert np.isfinite(xyz).all()
 depth.append(float(xyz[:,2].min()))
 for key,ids in sole.items():
  center=xyz[ids].mean(axis=0)
  if key in contacts[f] and (31<=f<=120 or 201<=f<=280):
   center[0]+=(f-31)*1.45/30 if f<=120 else (f-201)*stride/16
   if key not in track:track[key]=center.copy()
   slip.append(float(np.linalg.norm(center-track[key])))
  else:track.pop(key,None)
 motion.append([f,*[round(float(x),5) for x in xyz[sole['FR']].mean(axis=0)]])
metrics=dict(bones=len(bind),triangles=tri,vertices=sum(len(o.data.vertices) for o in objects),stanceSamples=len(slip),maxSlipPercent=max(slip)/3.63*100,lowestZPercent=min(depth)/3.63*100,poseMeshP95ms=np.percentile(times,95).item())
print(metrics,flush=True)
json.dump(metrics,open(nameplate+'-metrics.json','w'),indent=2)
json.dump(dict(contacts=contacts,rightFront=motion),open(nameplate+'-contacts.json','w'))
s.frame_set(1)
rig.show_in_front=True
rig.data.display_type='OCTAHEDRAL'
b.ops.object.select_all(action='DESELECT')
rig.select_set(True);b.context.view_layer.objects.active=rig
rig.show_in_front=False
for screen in b.data.screens:
 for a in screen.areas:
  if a.type=='VIEW_3D':
   space=a.spaces.active;space.overlay.show_overlays=False
   space.shading.type='SOLID';space.shading.color_type='VERTEX'
   space.region_3d.view_distance=6.5;space.region_3d.view_location=(-.45,0,1.8)
   space.region_3d.view_rotation=cam.rotation_euler.to_quaternion()
   space.region_3d.view_perspective='ORTHO'
s.unit_settings.scale_length=.1
b.context.preferences.filepaths.save_version=0
b.ops.wm.save_as_mainfile(filepath=os.path.abspath(nameplate+'.blend'),compress=True)
rig.scale=(.1,)*3
s.unit_settings.scale_length=1
b.context.view_layer.update()
for o in objects:
 o.select_set(True)
 for attr in list(o.data.color_attributes):o.data.color_attributes.remove(attr)
b.ops.wm.usd_export(filepath=os.path.abspath(nameplate+'.usdz'),selected_objects_only=True,export_animation=True,export_armatures=True,export_materials=True,export_mesh_colors=True,convert_orientation=True,export_global_up_selection='Y',export_global_forward_selection='NEGATIVE_Z')
b.ops.export_scene.gltf(filepath=os.path.abspath(nameplate+'.glb'),use_selection=True,export_format='GLB',export_animation_mode='SCENE',export_frame_range=True,export_force_sampling=True,export_vertex_color='NONE')
