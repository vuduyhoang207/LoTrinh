import osmium as o,json,sys
src=sys.argv[1]
r=[]
for a in o.FileProcessor(src,o.osm.RELATION).with_filter(o.filter.TagFilter(('type','restriction'))):
 m={p.role:p.ref for p in a.members if p.type=='w' and p.role in ('from','to') or p.type=='n' and p.role=='via'}
 if len(m)==3 and len(a.members)==3:r.append([dict(a.tags),m])
ids={x[k] for t,x in r for k in ['from','to']}
json.dump(r,open('/tmp/rt','w'))
ways={}
keys=['parking:both','parking:right','parking:left','parking:both:restriction','parking:left:restriction','parking:right:restriction','parking:condition:both','parking:condition:left','parking:condition:right','overtaking','overtaking:forward','overtaking:backward','toll','charge','motorcar','motorcycle','motor_vehicle','access','vehicle','traffic_sign']
for a in o.FileProcessor(src).with_locations('sparse_mem_array').with_filter(o.filter.EntityFilter(o.osm.WAY)).with_filter(o.filter.KeyFilter('highway')):
 t=dict(a.tags)
 if a.id not in ids and not any(k in t and t[k] in ['no','no_parking','no_stopping','no_overtaking','no_standing'] for k in keys) and not any(k in t for k in ('charge','toll','traffic_sign')) and not any(k.endswith(':conditional') for k in t):continue
 ways[a.id]=[t,[(n.ref,(n.location.y+5)//10,(n.location.x+5)//10) for n in a.nodes if n.location.valid()]]
json.dump(ways,open('/tmp/tw','w'))
import osmium as o,json
a=[]
for n in o.FileProcessor(src,o.osm.NODE).with_filter(o.filter.KeyFilter('barrier','traffic_sign','enforcement','charge','toll','highway')):
 if n.tags.get('barrier')=='toll_booth' or n.tags.get('highway') in ('toll_gantry','speed_camera') or any(k in n.tags for k in ('traffic_sign','charge','enforcement','toll')):
  a.append([n.id,n.location.lat,n.location.lon,dict(n.tags)])
json.dump(a,open('/tmp/tn','w'))
