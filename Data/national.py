"""python Data/national.py vietnam.osm.pbf (requires pyosmium), then run Data/pack.cpp."""
import osmium as o,json,sys
import struct
names={}
out=open('vn.raw','wb')
def inside(p):return p.location.valid()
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
 pts=[(n.ref,n.location.y,n.location.x) for n in w.nodes if inside(n)]
 if len(pts)!=len(w.nodes):continue
 if oneway=='-1':pts.reverse()
 back=mask&2 if oneway in ['yes','true','1','-1'] else mask
 if t.get('oneway:motorcycle')=='no':back |= mask&4
 out.write(struct.pack('<III',len(pts),names.setdefault(name,len(names)),kind*64+mask*8+back))
 out.write(b''.join(struct.pack('<qii',*pt) for pt in pts))
json.dump(list(names),open('vn.names','w'),ensure_ascii=False)
