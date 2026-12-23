# Bake the generated coat into portable sRGB texture.
b.context.view_layer.objects.active=body
b.ops.object.select_all(action='DESELECT');body.select_set(True)
b.ops.object.mode_set(mode='EDIT');b.ops.mesh.select_all(action='SELECT')
b.ops.uv.smart_project(angle_limit=1.15,island_margin=.003)
b.ops.object.mode_set(mode='OBJECT')
mat=body.data.materials[0]
tree=mat.node_tree
tex=tree.nodes.new('ShaderNodeTexImage')
im=tex.image=b.data.images.new('Mackerel',2048,2048,alpha=False)
tree.nodes.active=tex
s.render.engine='CYCLES';s.cycles.samples=1
b.ops.object.bake(type='DIFFUSE',pass_filter={'COLOR'},margin=5)
im.filepath_raw=os.path.abspath('Mackerel.png');im.file_format='PNG';im.save();im.pack()
tree.links.new(tex.outputs['Color'],tree.nodes.get('Principled BSDF').inputs['Base Color'])
tree.nodes.remove(next(n for n in tree.nodes if n.type=='VERTEX_COLOR'))
# Solid viewport uses vertex colours on face and coat
for o,n in features:
 c=o.data.color_attributes.new(name='Colour',type='FLOAT_COLOR',domain='POINT')
 c.data.foreach_set('color',np.tile(np.asarray(o.data.materials[0].diffuse_color,dtype='f'),len(o.data.vertices)))
 o.data.color_attributes.active_color=c
