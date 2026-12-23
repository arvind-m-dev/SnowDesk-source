from sample import *
for load in [0,4]:
 jobs=[]
 try:
  for _ in range(load):jobs.append(sp.Popen(['yes'],stdout=sp.DEVNULL))
  for label,flag in [('scene30',[]),('scene60',['--smooth']),('reality',['--reality'])]:
   name=label+'-'+str(load)
   result=run(['./Preview',name,'10']+flag)
   print(' '.join(result.splitlines()[-3:]),flush=True)
 finally:
  for j in jobs:j.terminate();j.wait()
