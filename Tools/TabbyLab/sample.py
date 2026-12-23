import subprocess as sp, sys, time, statistics as st, json
def run(cmd):return sp.check_output(cmd,text=True).strip()
def sample(pid):
 return [float(i) for i in run(['ps','-p',pid,'-o','%cpu=,rss=']).split()]
def bench(pid,label,n):
 ws=run(['pgrep','-x','WindowServer']).splitlines()[0]
 for count in (0,4):
  jobs=[]
  try:
   for _ in range(count): jobs.append(sp.Popen(['yes'],stdout=sp.DEVNULL))
   time.sleep(4)
   data=[]
   for _ in range(n):
    data.append(sample(pid)+sample(ws));time.sleep(1)
   print(label,count,'CPU, RSS KiB, WindowServer CPU/RSS',list(map(st.mean,zip(*data))),flush=True)
   with open(label+str(count)+'.json','w') as f: json.dump(data,f)
  finally:
   for j in jobs:j.terminate();j.wait()
if __name__=='__main__':bench(*sys.argv[1:3],int(sys.argv[3]))
