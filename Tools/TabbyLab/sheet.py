from PIL import Image,ImageDraw,ImageFont
out=Image.new('RGB',(1380,836),'#263342')
d=ImageDraw.Draw(out)
font=ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc',23)
for j,name in enumerate(['Saffron','Pip']):
 for i,k in enumerate([2,1,0]):
  im=Image.open(name+str(k)+'.png').convert('RGBA')
  out.paste(im,(460*i,418*j+12),im)
 d.text((20,418*j+10),name+('   /   Adult' if not j else '   /   Kitten'),font=font,fill='#fcd6a4')
out.save('Pair.png')
out.resize((900,545)).save('small.png')
