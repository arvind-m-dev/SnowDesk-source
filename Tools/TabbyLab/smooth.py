# Diffuse influence over connected vertices only. Keep pads rigid.
mesh=body.data
idx=np.zeros(len(mesh.edges)*2,dtype=np.int32)
mesh.edges.foreach_get('vertices',idx)
a=idx.reshape(-1,2)
src=np.r_[a[:,0],a[:,1]];dst=np.r_[a[:,1],a[:,0]]
W=np.zeros((len(mesh.vertices),len(groups)))
for v in mesh.vertices:
 for g in v.groups:W[v.index,g.group]=g.weight
degree=np.maximum(1,np.bincount(dst,minlength=len(W)))
for _ in range(14):
 for j in range(W.shape[1]):
  W[:,j]=.27*W[:,j]+.73*np.bincount(dst,weights=W[src,j],minlength=len(W))/degree
for v,w in zip(mesh.vertices,W):
 if v.co.z<.16:continue
 for g in list(g.group for g in v.groups):body.vertex_groups[g].remove([v.index])
 ids=w.argsort()[-4:]
 for j in ids:
  if w[j]>0:body.vertex_groups[int(j)].add([v.index],float(w[j]/w[ids].sum()),'REPLACE')
