from PIL import Image,ImageDraw,ImageFont
import json
out=Image.new('RGB',(2400,840),'#182638')
d=ImageDraw.Draw(out)
for j,name in enumerate(['Saffron','Pip']):
 v,edges,bones=json.load(open(name+'-mesh.json'))
 def xy(p):return (1200*j+690+p[0]*163,741-p[2]*163)
 for a,b in edges:
  if v[a][1]<=0:d.line((xy(v[a]),xy(v[b])),fill='#66859a',width=1)
 for a,b in bones:
  if a[1]>.05:continue
  d.line((xy(a),xy(b)),fill='#ffbb45',width=7)
  x,y=xy(a);d.ellipse((x-8,y-8,x+8,y+8),fill='#ffefd2')
 d.text((60+1200*j,42),name+'    /    34 bones',font=ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc',40),fill='#ffefd2')
out.resize((1440,504)).save('Rig.png')
out=Image.new('RGB',(1120,950),'#1c293b')
d=ImageDraw.Draw(out)
for i,(n,label) in enumerate([('oldJump.png','Before'),('native/165.png','After')]):
 out.paste(Image.open(n),(0,475*i+30))
 d.text((26,475*i+8),label,font=ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc',24),fill='#ffcf83')
out.save('Jump.png')
