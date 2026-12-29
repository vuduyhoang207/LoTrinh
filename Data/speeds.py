"""Run with pyosmium and a Geofabrik Vietnam .osm.pbf, from repo root."""
import osmium as o,sys,struct,math,re,collections
def number(t):
    m=re.fullmatch(r'(\d{1,3})(?:\s*km/h)?',t.strip())
    return int(m[1]) if m and 5<=int(m[1])<=130 else 0
def speed(tags,vehicle,direction):
    for key in ['maxspeed:'+vehicle,'maxspeed:motor_vehicle','maxspeed']:
        if key+':conditional' in tags or key+':'+direction+':conditional' in tags or key+':lanes' in tags: return 0
        for suffix in [':'+direction,'']:
            if key+suffix in tags: return number(tags[key+suffix])
    return 0
rows=[]
count=collections.Counter()
fp=o.FileProcessor(sys.argv[1]).with_locations('sparse_mem_array').with_filter(o.filter.EntityFilter(o.osm.WAY)).with_filter(o.filter.KeyFilter('maxspeed','maxspeed:forward','maxspeed:backward','maxspeed:motorcycle','maxspeed:motorcar','maxspeed:motor_vehicle'))
for w in fp:
    t=dict(w.tags)
    if t.get('highway','').split('_')[0] not in 'motorway trunk primary secondary tertiary unclassified residential living service road'.split(): continue
    limits=[speed(t,v,d) for v in ['motorcar','motorcycle'] for d in ['forward','backward']]
    if t.get('oneway') in ('yes','1','true'): limits[1]=limits[3]=0
    if t.get('oneway')=='-1': limits[0]=limits[2]=0
    if t.get('motorcycle')=='no' or t['highway'].startswith('motorway'): limits[2:]=[0,0]
    if not any(limits):continue
    count['ways']+=1
    pts=[(round(n.location.lat*1e6),round(n.location.lon*1e6)) if n.location.valid() else None for n in w.nodes]
    for a,b in zip(pts,pts[1:]):
        if not a or not b or a==b: continue
        dy,dx=b[0]-a[0],b[1]-a[1]
        parts=math.ceil(math.hypot(dx,dy)/1200)
        y,x=a
        for i in range(1,parts+1):
            yy,xx=a[0]+round(dy*i/parts),a[1]+round(dx*i/parts)
            rows.append((y,x,yy,xx,*limits))
            y,x=yy,xx
rows.sort()
print(count,len(rows))
with open('App/speeds.bin','wb') as f:
    for r in rows:f.write(struct.pack('<iiiiBBBB',*r))
