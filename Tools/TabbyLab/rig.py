# Skeleton and normalized skin. Body anchored to four spine sections.
b.ops.object.armature_add(enter_editmode=True)
rig=b.context.object;rig.name=nameplate
ed=rig.data.edit_bones
ed.remove(ed[0])
bind={}
def bone(name,a,end,parent=None):
 j=ed.new(name);j.head=a;j.tail=end
 if parent:j.parent=ed[parent]
 bind[name]=(V(a),V(end),parent)
bone('root',(0,0,0),(0,0,.25))
for i in range(4):
 x=-1.27+i*.77
 bone('spine'+str(i),(x,0,2),(x+.77,0,2),'root' if not i else 'spine'+str(i-1))
bone('neck',(1.04,0,2),(1.59,0,2.54),'spine3')
bone('head',(1.59,0,2.54),(2.35,0,2.62),'neck')
for side in [-1,1]:bone('ear'+str(side),(1.67,side*.39,3.04),(1.58,side*.59,3.58),'head')
for i in range(9):bone('tail'+str(i),tail[i],tail[i+1],'tail'+str(i-1) if i else 'spine0')
for key,pts in legs.items():
 parent='spine3' if key[0]=='F' else 'spine0'
 for i,p in enumerate(pts):
  n=key+str(i)
  bone(n,p,pts[i+1] if i<3 else p+V((.24,0,0)),parent)
  parent=n
b.ops.object.mode_set(mode='OBJECT')
def attach(o):
 o.parent=rig
 mod=o.modifiers.new('Skin','ARMATURE');mod.object=rig
for o,n in features:
 attach(o)
 o.vertex_groups.new(name=n).add(range(len(o.data.vertices)),1,'REPLACE')
attach(body)
groups={n:body.vertex_groups.new(name=n) for n in bind}
def smooth(x):
 t=max(0,min(1,x));return t*t*(3-2*t)
def blend(a,d,t):
 w={k:v*(1-t) for k,v in a.items()}
 for k,v in d.items():w[k]=w.get(k,0)+v*t
 return w
def seq(prefix,u,limit):
 u=max(0,min(limit,u));i=int(u)
 return blend({prefix+str(i):1},{prefix+str(min(limit,i+1)):1},u-i)
sole={}
for v in body.data.vertices:
 x,y,z=v.co
 side=1 if y>=0 else -1
 key=('F' if x>0 else 'H')+('L' if side==1 else 'R')
 w=seq('spine',(x+1.27)/.77,3)
 w=blend(w,{'neck':1},smooth((x-.83)*1.34)*smooth((z-1.65)*1.6))
 w=blend(w,{'head':1},smooth((z+.48*x-2.79)/.38))
 w=blend(w,{'ear'+str(side):1},smooth((z-3.05)/.23)*smooth((abs(y)-.24)/.2))
 pts=legs[key]
 leg=seq(key, sum(smooth((p.z-z+.155)/.31) for p in pts[1:3])+smooth((.34-z)/.13),3)
 lw=max(smooth((1.47-z)/.27),smooth((abs(y)-.13)/.39)*smooth((2.25-z)/.64)*smooth((abs(x)-.42)/.52))
 lw*=smooth((abs(x)-.48)/.45) if z>1.08 else 1
 w=blend(w,leg,lw)
 if x<-1.5 and z>1.69:
  k=min(range(9),key=lambda i:(v.co-V(tail[i])).length)
  w=blend(w,seq('tail',k-.35,8),smooth((-x-1.63)/.34))
 pairs=sorted(w.items(),key=lambda p:-p[1])[:4]
 total=sum(t for n,t in pairs)
 for n,t in pairs:
  if t>0:groups[n].add([v.index],t/total,'REPLACE')
 if z<.08:sole.setdefault(key,[]).append(v.index)
# Flatten sole pads to a common support plane
for ids in sole.values():
 for i in ids:
  p=body.data.vertices[i].co;p.z=max(0,p.z-.024)
exec(compile(open("smooth.py").read(),"smooth.py","exec"))
if babycat:exec(compile(open("kitten.py").read(),"kitten.py","exec"))
rest={j.name:j.matrix_local.copy() for j in rig.data.bones}
def rot(axis,a):return M.Rotation(a,4,axis)
def tr(v):return M.Translation(v)
def around(p,r):return tr(p)@r@tr(-p)
def solve(restA,a,b,c,t,sign):
 # Two-link planar solver. Limit reach by moving shoulder when necessary.
 l=(restA-b).length;m=(b-c).length
 d=t-a
 # Ease into the end of the reach before a fully straight knee.
 soft=.054
 if d.length>l+m-soft:
  length=l+m-soft*math.exp(-(d.length-(l+m-soft))/soft)
  a=t-d.normalized()*length
 d=t-a
 r=(l*l-m*m+d.length_squared)/(2*d.length)
 return a,a+d.normalized()*r+V((-d.z,0,d.x)).normalized()*sign*math.sqrt(max(0,l*l-r*r))
def segment(a,c,u,v):return tr(u)@(c-a).rotation_difference(v-u).to_matrix().to_4x4()@tr(-a)
contacts={};prev={}
for f in range(1,s.frame_end+1):
 t=(f-1)/30
 walk=18<f<133
 ramp=smooth((f-18)/13)*smooth((133-f)/13)
 u=(f-31)/30
 run=f>180
 gain=smooth((f-181)/19)*smooth((300-f)/19)
 cycle=(f-201)/16
 beat=2*pi*cycle
 jump=min(1,max(0,(f-151)/29))
 air=max(0,min(1,(jump-.25)/.5))
 height=4*air*(1-air)*(.965 if babycat else .8)
 press=.21*sin(4*pi*jump)**2 if jump<.25 or jump>.75 else 0
 bob=.023*sin(4*pi*u) *ramp+.019*sin(2*pi*t)*(1-ramp)
 pose={'root':M.Identity(4)}
 for i in range(4):
  pose['spine'+str(i)]=tr((0,.044*ramp*sin(2*pi*u-.6*i) if walk else 0,height-press+bob*(i/3)-.018*ramp*(1-i/3)*sin(4*pi*u)))
 # Pelvic weight transfer. Let the hip lead the hock through swing.
 if walk:
  for i in range(2):
   w=ramp*(1-i*.55)
   pose['spine'+str(i)] @= around(bind['spine0'][0],rot('Z',.079*w*sin(2*pi*u)))
 if run:
  for i in range(4):
   wave=cos(beat-.32*pi)
   span=1-2*i/3
   pose['spine'+str(i)]=tr((.092*span*wave*gain,0,
      gain*(.072*sin(2*beat-.65)-.046*span*wave)+bob*(1-gain)*i/3))
 pose['neck']=pose['spine3']
 pose['head']=pose['neck']@around(bind['head'][0],rot('X',(.16 if babycat else .075)*sin(2*pi*t))@rot('Z',.14*sin(2*pi*t))@rot('Y',.055*sin(4*pi*t)-.13*sin(2*pi*air)))
 for side in [-1,1]:
  n='ear'+str(side)
  pose[n]=pose['head']@around(bind[n][0],rot('X',side*.17*sin(4*pi*t+side)**13))
 for i in range(9):
  n='tail'+str(i);p=bind[n][0]
  base=pose['tail'+str(i-1)] if i else pose['spine0']
  pose[n]=base@around(p,rot('Z',.086*sin(2*pi*t-.39*i))@rot('Y',.048*sin(2*pi*t-.51*i)-.075*sin(2*pi*air)))
 contacts[f]={}
 for key,(a,h,c,p) in legs.items():
  phase=(u+{'FL':0,'FR':.5,'HL':.24,'HR':.74}[key])%1
  dx=dz=0
  if run:
   # Rear pair loads first, then forepaws receive the weight half a cycle later.
   phase=(cycle-{'HL':0,'HR':.09,'FL':.48,'FR':.57}[key])%1
   duty=.335
   stride=3.75 if not babycat else 3.34
   dx=(duty/2-phase)*stride
   if phase>=duty:
    k=(phase-duty)/(1-duty)
    dx+=stride*(k-sin(2*pi*k)/(2*pi))
    dz=(.31 if key[0]=='H' else .225)*sin(pi*k)**2
   dx*=gain;dz*=gain
  elif walk:
   if phase<.54:dx=(.27-phase)*1.45
   else:
    k=(phase-.54)/.46;dx=1.45*(-.27-.46*k+k-sin(2*pi*k)/(2*pi))
    dz=(.155 if babycat else .133)*sin(pi*k)**2*(1+.14*sin(2*pi*k))
  else:
   dz=height+.115*sin(pi*air);dx=(.19 if key[0]=="F" else -.18)*sin(2*pi*air)
  if walk:dx*=ramp;dz*=ramp

  if key=="FR" and 133<=f<=150:
   wave=sin(pi*(f-133)/17)**2
   dx=wave*(.68 if babycat else .45);dz=wave*(.59 if babycat else .36)
  delta=V((dx,0,dz))
  anchor=a+V((dx*.34,0,height-press+(bob if key[0]=='F' else 0)))
  if walk and key[0]=='H':
   lead=2*pi*(phase+.05)
   anchor+=V((.055*ramp*cos(lead),0,-.046*ramp*sin(2*pi*phase)))
  if run:
   root=pose['spine0' if key[0]=='H' else 'spine3']
   anchor=root@a+V((dx*.36,0,0))
  if key[0]=='F':
   goal=c+delta
  else:
   flex=.45*dx-.37*(dz-height)-.68*press
   if walk:flex=.235*dx-.26*dz
   if run:flex=.095*dx-.4*dz
   goal=p+delta+rot('Y',flex).to_3x3()@(c-p)
  r,j=solve(a,anchor,h,c,goal,-1 if key[0]=='F' else 1)
  pose[key+'0']=segment(a,h,r,j)
  pose[key+'1']=segment(h,c,j,goal)
  pose[key+'2']=segment(c,p,goal,p+delta)
  roll=0
  if run and phase>=duty:
   roll=gain*.29*sin(2*pi*k)*sin(pi*k)**2
  if walk and phase>=.54:
   roll=ramp*.19*sin(2*pi*k)*sin(pi*k)**2
  pose[key+'3']=tr(delta)@around(p,rot('Y',roll))
  if dz<1e-6 and (not (walk or run) or phase<(.335 if run else .54)):contacts[f][key]=phase if walk or run else -1
 for key in legs:
  for i in range(1,4):
   elbow=legs[key][i]
   assert (pose[key+str(i-1)]@elbow-pose[key+str(i)]@elbow).length<.0001, (f,key,i)
 for n,(p,q,parent) in bind.items():
  j=rig.pose.bones[n]
  j.matrix_basis=rest[n].inverted()@(pose[parent].inverted() if parent else M.Identity(4))@pose[n]@rest[n]
  if n in prev and j.rotation_quaternion.dot(prev[n])<0:j.rotation_quaternion.negate()
  prev[n]=j.rotation_quaternion.copy()
  for path in ['location','rotation_quaternion']:j.keyframe_insert(data_path=path,frame=f)
for n,f in [('Idle',1),('Walk',31),('Paw tap',133),('Jump • land',151),('Accelerate',181),('Run',201),('Settle',281)]:s.timeline_markers.new(n,frame=f)
s.frame_set(1)
