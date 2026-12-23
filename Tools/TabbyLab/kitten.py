# Transform rest shape and all joint pivots in tandem. Keep floor and ear height.
def baby(v):
 x,y,z=v
 t=smooth((x-1.04)/.54)*smooth((z-1.88)/.49)
 h=V((1.39+(x-1.74)*1.23,y*1.29,3.63+(z-3.63)*1.21))
 torso=V((.79*x,y*1.075,z*.865))
 if x<-1.7:
  q=smooth((-x-1.7)/2.1)
  torso.z+=.69*q;torso.y+=.62*q*q
  torso.x+=q*q*.48
 if z<.3:torso.z+=.028*smooth(z/.11)*smooth((.3-z)/.14)
 return torso.lerp(h,t)
for o in [body]+[o for o,_ in features]:
 for v in o.data.vertices:v.co=baby(v.co)
b.context.view_layer.objects.active=rig
b.ops.object.mode_set(mode='EDIT')
for n,(p,q,parent) in list(bind.items()):
 j=rig.data.edit_bones[n]
 j.head=baby(p);j.tail=baby(q)
 bind[n]=j.head.copy(),j.tail.copy(),parent
b.ops.object.mode_set(mode='OBJECT')
legs={k:list(map(baby,pts)) for k,pts in legs.items()}
