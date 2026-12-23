"""Original SnowDesk tabby. Run with Blender in background, factory startup."""
import bpy as b, math, numpy as np, os, json
from math import sin,cos,pi
from mathutils import Vector as V, Matrix as M, Quaternion as Q
b.ops.wm.read_factory_settings(use_empty=True)
babycat=os.getenv('KITTEN')=='1'
nameplate='Pip' if babycat else 'Saffron'
s=b.context.scene
s.render.fps=30
s.frame_end=300
parts=[]
def ball(p,r,ry=0,detail=24):
 b.ops.mesh.primitive_uv_sphere_add(segments=detail,ring_count=detail//2,location=p)
 o=b.context.object;o.scale=r;o.rotation_euler.y=ry
 parts.append(o)
 return o
def rod(a,c,r,t=None):
 a,c=V(a),V(c); d=c-a
 if t is None:t=r
 b.ops.mesh.primitive_cone_add(vertices=16,radius1=r,radius2=t,depth=d.length,location=(a+c)*.5)
 o=b.context.object;o.rotation_euler=d.to_track_quat('Z','Y').to_euler()
 parts.append(o)
def fuse(name):
 b.ops.object.select_all(action='DESELECT')
 for o in parts:o.select_set(True)
 b.context.view_layer.objects.active=parts[0]
 if len(parts)>1:b.ops.object.join()
 o=parts[0];parts.clear()
 b.ops.object.transform_apply(location=True,rotation=True,scale=True)
 o.name=name
 return o
def apply(o,kind,**props):
 m=o.modifiers.new(kind,kind)
 for k,v in props.items():setattr(m,k,v)
 b.ops.object.modifier_apply(modifier=m.name)
def chain(points,radii):
 for i,(p,r) in enumerate(zip(points,radii)):
  ball(p,(r,r,r),detail=16)
  if i:rod(points[i-1],p,radii[i-1],r)
# Decimetre design space
ball((-.1,0,1.98),(1.76,.569,.622),.035)
ball((.68,0,1.87),(.96,.58,.72),-.09)
ball((-1.19,0,2.02),(.68,.567,.583))
ball((1.31,0,2.25),(.517,.536,.808),-.51)
ball((1.74,0,2.74),(.585,.661,.59),-.16)
ball((2.07,0,2.56),(.334,.438,.306))
ball((2.17,0,2.43),(.265,.28,.205))
legs={}
tail=[(-1.66,0,2.19),(-2,0,2.11),(-2.32,0,2.09),(-2.63,0,2.16),(-2.91,0,2.32),(-3.12,0,2.54),(-3.28,0,2.81),(-3.48,0,3.01),(-3.7,0,3.04),(-3.84,0,2.96)]
chain(tail,np.linspace(.186,.094,len(tail)))
for side in [-1,1]:
 y=side*.325
 ball((2.27,side*.146,2.55),(.216,.208,.174))
 ball((1.93,side*.305,2.64),(.332,.294,.31))
 # Slanted pinnae
 for t in np.linspace(0,1,16):
  ball((1.66-.095*t,side*(.387+.205*t),3.03+.56*t),(.22-.183*t,.24-.211*t,.145-.097*t),detail=16)
 for front,x in [(True,1.12),(False,-1.25)]:
  key=('F' if front else 'H')+('L' if side==1 else 'R')
  if front:
   pts=[(x,y,1.96),(.915,y,1.24),(1.178,y,.345),(1.205,y,.145)]
   ball((1.06,y,1.855),(.343,.275,.658),.13)
   radii=[.23,.168,.119,.114]
  else:
   pts=[(x,y,2.035),(-.895,y,1.254),(-1.47,y,.66),(-1.322,y,.145)]
   ball((-1.18,y,1.69),(.454,.308,.736),-.29)
   radii=[.291,.225,.119,.117]
  chain(pts,radii)
  legs[key]=list(map(V,pts))
  px=pts[-1][0]
  ball((px+.065,y,.134),(.234,.165,.135))
  for j in [-1,0,1]:ball((px+.209-abs(j)*.028,y+.087*j,.094),(.109,.07,.086),detail=16)
body=fuse(nameplate+' • continuous coat')
body.data.remesh_voxel_size=.053
b.ops.object.voxel_remesh()
apply(body,'SMOOTH',factor=.76,iterations=4)
#apply(body,'DECIMATE',ratio=min(1,24500/(2*len(body.data.polygons))))
# Smooth the dorsal contour without creating a sharp ridge at the spine.
for v in body.data.vertices:
 x,y,z=v.co
 if -1.65<x<1.44 and z>2.35:
  blend_top=min(1,(x+1.65)/.43,(1.44-x)/.54,(z-2.35)/.23)
  blend_top=blend_top**2*(3-2*blend_top)
  v.co.z+=blend_top*.86*(2.608-.84*y*y+.009*x*x-z)
def paint(o):
 mesh=o.data
 for f in mesh.polygons:f.use_smooth=True
 n=len(mesh.vertices)
 coords=np.zeros(n*3,dtype='f')
 mesh.vertices.foreach_get('co',coords)
 x,y,z=coords.reshape(-1,3).T
 y=np.abs(y)
 C=np.cos;S=np.sin
 # Mackerel markings and light ventral countershading
 band=C(x*13+1.48*S(3*z+x*1.8)+.24*S(17*z+5*x)+1.4*y)
 band=np.where(z<1.22,C(21*z+4*x),band)
 band=np.where(x<-1.78,C(12*(x-z*.72)),band)
 band=np.where((x>1.48)&(z>2.45),np.where(z>2.88,C(34*y+3*S(6*x)),C(42*z-10*x)),band)
 mix=np.clip((band-.42)*2,0,1)*np.clip((z-1.46)*2.25,.46,1)
 cream=np.clip((1.65-z)*6,0,1)*(np.abs(x)<.62)
 cream=np.maximum(cream,np.clip((.4-z)*10,0,1))
 cream=np.maximum(cream,np.clip((x-1.48-(z-2)*.7)*8,0,1)*(z<2.68))
 cream=np.maximum(cream,np.clip((x-2.23)*8,0,1)*(z<2.67))
 cream=np.maximum(cream,np.clip((x-1.97)*6,0,1)*np.exp(-((z-2.758)/.055)**2))
 light=np.array([.98,.49,.154] if babycat else [.94,.37,.083])
 dark=np.array([.34,.072,.015])
 rgb=light+(dark-light)*mix[:,None]
 rgb+=(np.array([1,.826,.586])-rgb)*cream[:,None]
 rgb*=np.random.default_rng(7).uniform(.79,1.06,(n,1))
 colors=mesh.color_attributes.new(name='Coat',type='FLOAT_COLOR',domain='POINT')
 colors.data.foreach_set('color',np.c_[rgb,np.ones(n)].astype('f').ravel())
 mesh.color_attributes.active_color=colors
 mat=b.data.materials.new('Mackerel • ginger');mat.use_nodes=True
 nodes=mat.node_tree.nodes
 col=nodes.new('ShaderNodeVertexColor');col.layer_name='Coat'
 shader=nodes.get('Principled BSDF')
 mat.node_tree.links.new(col.outputs[0],shader.inputs['Base Color'])
 shader.inputs['Roughness'].default_value=.83
 mat.diffuse_color=(.94,.37,.083,1)
 mesh.materials.append(mat)
paint(body)
print('Coat',len(body.data.vertices),len(body.data.polygons),flush=True)
features=[]
def finish(name,color,bone='head'):
 o=fuse(name)
 mat=b.data.materials.get(name)
 if not mat:
  mat=b.data.materials.new(name)
  mat.diffuse_color=(*color,1)
  mat.use_nodes=True;mat.node_tree.nodes.get("Principled BSDF").inputs["Base Color"].default_value=(*color,1)
  mat.roughness=.29 if name in ('Iris','Pupil') else .68
 o.data.materials.append(mat)
 for f in o.data.polygons:f.use_smooth=True
 features.append((o,bone))
def eye(p,r,angle,name,color,tilt=0):
 o=ball(p,r,detail=16);o.rotation_euler=(tilt,0,angle)
 finish(name,color)
for side in [-1,1]:
 a=.48*side
 for offset,r,name,col in [(0,(.082,.224,.199),'Kohl',(.085,.032,.01)),(.021,(.079,.201,.183),'Iris',(.21,.68,.48) if babycat else (.87,.56,.076)),(.085,(.036,.151 if babycat else .132,.163),'Pupil',(.004,.006,.008))]:
  eye((2.182+offset*cos(a),side*(.288 if babycat else .304)+offset*sin(a)*.5,2.846),r,a,name,col,.12*side)
 eye((2.306,side*.307-.057,2.922),(.023,.041,.04),a,'Catchlight',(1,1,.97))
 eye((2.294,side*.338+.012,2.802),(.013,.016,.016),a,"Catchlight",(1,1,.97))
 # A single rounded ear inset following the pinna
 verts=[];faces=[]
 for j in range(10):
  t=j/9; width=.125*(1-t)**.87+.008
  for k in range(5):
   r=k/2-1
   verts.append((1.829-.217*t-.039*r*r*(1-t),side*(.418+.159*t+r*width),3.164+.36*t+.036*r*r*(1-t)))
   a0=5*j+k
   if k and j:faces.append((a0-6,a0-5,a0,a0-1)[::side])
 m=b.data.meshes.new("Pinna");m.from_pydata(verts,[],faces)
 obj=b.data.objects.new("Pinna",m);b.context.collection.objects.link(obj);parts.append(obj)
 finish('Inner ear',(.746,.258,.171),'ear'+str(side))
 for j in range(4):
  p=(2.421,.229*side,2.57-.038*j)
  q=(2.526,side*.564,2.594-.062*j)
  rod(p,q,.007,.005);rod(q,(2.54-.055*j,side*(.82+.051*j),2.62-.1*j),.005,.001)
 finish('Whiskers',(1,.916,.76))
 for j in range(8):
  def lip(t):return (2.456+.025*sin(t*pi*.81),side*.154*t,2.485-.035*sin(t*pi)+.01*t)
  rod(lip(j/8),lip((j+1)/8),.012,.012)
 finish('Smile',(.103,.021,.013))
ball((2.463,0,2.64),(.055,.084,.047),detail=16)
ball((2.478,0,2.606),(.04,.048,.036),detail=16)
finish('Rose nose',(.48,.112,.104))
rod((2.469,0,2.58),(2.456,0,2.485),.011)
finish('Philtrum',(.135,.038,.02))
exec(compile(open("bake.py").read(),"bake.py","exec"))
exec(compile(open("rig.py").read(),"rig.py","exec"))
# STAGE
s.world=b.data.worlds.new('Studio');s.world.color=(.37,.405,.5)
def point(o,p):
 o.rotation_euler=(V(p)-o.location).to_track_quat('-Z','Y').to_euler()
for p,power,warm in [((4,-5,7),610,(1,.883,.74)),((-3,3,6),900,(1,.9,.73)),((5,4,4),330,(.76,.87,1))]:
 b.ops.object.light_add(type='AREA',location=p)
 o=b.context.object;o.data.energy=power;o.data.shape='DISK';o.data.size=5;o.data.color=warm;point(o,(0,0,1.7))
b.ops.object.camera_add(location=(6,-12,4))
cam=s.camera=b.context.object;cam.data.type='ORTHO';cam.data.ortho_scale=7.28
point(cam,(-.46,0,1.8))
s.render.engine='CYCLES';s.cycles.samples=4;s.cycles.max_bounces=2
s.render.resolution_x=800;s.render.resolution_y=512;s.render.resolution_percentage=100
s.view_settings.view_transform='AgX'
s.render.filepath=os.path.abspath('proof.png')
b.ops.render.render(write_still=True)
exec(compile(open("export.py").read(),"export.py","exec"))
