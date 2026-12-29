"""python offline.py vietnam.osm.pbf > App/hanoi.json (pyosmium)."""
import osmium as o,json,sys
nodes={};names={};ways=[]
def inside(p):
 return p.location.valid() and 20.93<=p.location.lat<=21.105 and 105.68<=p.location.lon<=105.94
def add(n):
 return nodes.setdefault(n.ref,(len(nodes),round(n.location.lat*1e6),round(n.location.lon*1e6)))[0]
for w in o.FileProcessor(sys.argv[1]).with_locations('sparse_mem_array').with_filter(o.filter.EntityFilter(o.osm.WAY)).with_filter(o.filter.KeyFilter('highway')):
 if len(w.nodes)<2 or not inside(w.nodes[0]):continue
 t=dict(w.tags);h=t['highway'].split('_')[0]
 if h not in 'motorway trunk primary secondary tertiary unclassified residential living service pedestrian footway steps'.split():continue
 if t.get('area')=='yes' or t.get('access') in ['no','private','customers'] or t.get('service') in ['driveway','parking_aisle']:continue
 kind=2 if h in ['motorway','trunk','primary','secondary'] else 1 if h=='tertiary' else 0
 motor=h not in ['pedestrian','footway','steps'] and t.get('vehicle')!='no' and t.get('motor_vehicle') not in ['no','private']
 mask=int(motor and t.get('motorcar')!='no')+2*int(h!='motorway' and t.get('foot')!='no')+4*int(motor and h!='motorway' and t.get('motorroad')!='yes' and t.get('motorcycle')!='no')
 if not mask: continue
 oneway=t.get('oneway','yes' if t.get('junction')=='roundabout' or h=='motorway' else 'no')
 name=t.get('name',t.get('ref',''))
 ids=[add(n) for n in w.nodes if inside(n)]
 if len(ids)<2 or len(ids)!=len(w.nodes):continue
 if oneway=='-1':ids.reverse()
 ways.append([names.setdefault(name,len(names)),kind,mask,mask&2 if oneway in ['yes','true','1','-1'] else mask,*ids])
print(len(nodes),len(names),len(ways),file=sys.stderr)
json.dump(dict(points=[[y,x] for i,y,x in nodes.values()],names=list(names),ways=ways),sys.stdout,ensure_ascii=False,separators=(',',':'))
