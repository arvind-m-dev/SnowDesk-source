set -eu
swiftc -suppress-warnings ../../Sources/SnowDesk/Feline{Mesh,Model,Motion}.swift parade/main.swift -o parade/show
parade/show --check >tree-check.log
python3 - <<'PY'
from PIL import Image
out=Image.new('RGB',(520,490))
for j,i in enumerate([730,771]):
 im=Image.open(f'tree{i}.png')
 out.paste(im.crop((0,0,130,490)),(j*260,0))
 out.paste(im.crop((im.width-130,0,im.width,490)),(130+j*260,0))
out.save('trunks.png')
PY
