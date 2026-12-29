import mmap,json,math,re,unicodedata as U
with open('vn.bin','rb') as f: data=memoryview(mmap.mmap(f.fileno(),0,access=mmap.ACCESS_READ)).cast('I')
N=data[0];base=4+3*N
def lower(t):
 l,h=0,N
 while l<h:
  m=(l+h)//2
  if data[m*3+1]//5000*100000+data[m*3+2]//5000<t:l=m+1
  else:h=m
 return l
from functools import lru_cache
@lru_cache(500)
def tile(t):
 return {(data[i*3+1],data[i*3+2]):i for i in range(lower(t),lower(t+1))}
def idx(y,x):return tile(y//5000*100000+x//5000).get((y,x))
w=json.load(open('/tmp/tw'))
rules=[]; points=[]
def mark(y,x,label,mask=5,hours=[127,0,1440]):
 points.append(dict(y=y,x=x,label=label,mask=mask,h=hours))
def hours(s):
 days='Mo Tu We Th Fr Sa Su'.split()
 for part in s.strip(' ()').split(';'):
  m=re.fullmatch(r'(?:(Mo|Tu|We|Th|Fr|Sa|Su)(?:-(Mo|Tu|We|Th|Fr|Sa|Su))? )?([0-9:, -]+)',part.strip())
  if not m:continue
  a,b,t=m.groups()
  d=127 if not a else sum(1<<i for i in range(days.index(a),days.index(b or a)+1))
  for interval in t.split(','):
   if re.fullmatch(r'\d\d?:\d\d-\d\d?:\d\d',interval.strip()):
    u,v=[int(z.split(':')[0])*60+int(z.split(':')[1]) for z in interval.split('-')]
    if v>u:yield [d,u,v]
    else:
     yield [d,u,1440]
     yield [(d*2%128+d//64),0,v]
def adjacent(nodes,j):
 for ns in [nodes[j+1:],nodes[:j][::-1]]:
  for _,y,x in ns:
   a=idx(y,x)
   if a!=None:
    yield a
    break
for t,m in json.load(open('/tmp/rt')):
 try:
  f,g=[w[str(m[k])][1] for k in ('from','to')]
  i,j=[[p[0] for p in n].index(m['via']) for n in (f,g)]
 except (KeyError,ValueError):continue
 _,y,x=f[i];u=idx(y,x)
 for key,mask in [('restriction',5),('restriction:motorcar',1),('restriction:motorcycle',4),('restriction:motor_vehicle',5)]:
  for k in [key,key+':conditional']:
   if k not in t:continue
   r,_,h=t[k].partition('@');r=r.strip()
   if not r.startswith(('no_','only_')):continue
   exc=t.get('except','').split(';')
   mask &= ~(int('motorcar'in exc)+4*int('motorcycle'in exc))
   if not mask or 'motor_vehicle'in exc:continue
   for time in (hours(h) if h else [[127,0,1440]]):
    mark(y,x,'Có giới hạn hướng rẽ'+(' theo giờ' if h else ''),mask,time)
    if u==None:continue
    for a in adjacent(f,i):
     for b in adjacent(g,j):
      if r=='no_u_turn' and f==g and a!=b:continue
      rules.append([a,u,b,int(r.startswith('only')),mask,*time])
for t,n in w.values():
 labels=set()
 for k,v in t.items():
  if k.startswith('parking:') and v in ('no_parking','no_stopping'):labels.add('Cấm đỗ' if v=='no_parking' else 'Cấm dừng đỗ')
  if k.startswith('overtaking') and v=='no':labels.add('Cấm vượt')
 def sample(label,mask=5,h=[127,0,1440]):
  last=None
  for _,y,x in n:
   if last and math.dist(last,(y,x))<750:continue
   mark(y,x,label,mask,h);last=y,x
 for label in sorted(labels):sample(label)
 if t['highway'] not in 'primary secondary tertiary residential trunk unclassified living_street motorway primary_link secondary_link trunk_link motorway_link'.split():continue
 for mode,mask in [('motorcar',1),('motorcycle',4)]:
  keys=[mode,'motor_vehicle','vehicle','access']
  if next((t[k] for k in keys if k in t),'')=='no' and not any(k+':conditional' in t for k in keys):sample('Đường cấm xe này',mask)
  for k in keys:
   s=t.get(k+':conditional','')
   if not s.startswith('no @'):continue
   for h in hours(s.split('@',1)[1]):
    sample('Đường cấm theo giờ',mask,h)
    ids=[a for _,y,x in n if (a:=idx(y,x))!=None]
    for u,v in zip(ids,ids[1:]):rules.extend([[-1,u,v,0,mask,*h],[-1,v,u,0,mask,*h]])
for _,y,x,t in json.load(open('/tmp/tn')):
 if t.get('barrier')=='toll_booth' or t.get('highway')=='toll_gantry':
  price=t.get('charge','')
  fees=re.findall(r'(\d{4,6}) *VND',price)
  mark(round(y*1e6),round(x*1e6),'Trạm thu phí'+(' từ '+fees[0]+' đồng tùy xe' if fees else ''))
json.dump(dict(rules=rules,points=points),open('App/traffic.json','w'),ensure_ascii=False,separators=(',',':'))
from collections import Counter
print(len(rules),sum(r[0]<0 for r in rules),Counter(p['label'] for p in points))
