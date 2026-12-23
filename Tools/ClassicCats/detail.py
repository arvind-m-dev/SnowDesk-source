from PIL import Image
im=Image.new('RGB',(896,664))
for i,f in enumerate([6,15,30,51,52,53,54,55,56,57,58,59]):
 for j,path in enumerate(['prior','frames']):
  x=Image.open(f'{path}/pose{f:04}.png').crop((511,120,906,315)).resize((224,110))
  im.paste(x,((i%4)*224,(i//4*2+j)*110))
im.save('detail.png')
