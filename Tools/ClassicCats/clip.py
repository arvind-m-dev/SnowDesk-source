import bpy as b,os
s=b.context.scene
s.render.filepath=os.path.abspath('frames/pose')
s.render.image_settings.file_format='PNG'
b.ops.render.render(animation=True)
