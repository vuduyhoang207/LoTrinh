import osmium as o,collections,json
c=collections.Counter(); cams=[]
for n in o.FileProcessor(__import__('sys').argv[1],o.osm.NODE).with_filter(o.filter.KeyFilter('highway','enforcement','surveillance:type','man_made','camera:type')):
 t=dict(n.tags)
 if t.get('highway')=='speed_camera' or 'enforcement' in t or 'camera:type' in t or t.get('man_made')=='surveillance':
  c[(t.get('highway'),t.get('enforcement'),t.get('surveillance:type'),t.get('camera:type'))]+=1
  cams.append(dict(id=n.id,lat=n.location.lat,lon=n.location.lon,tags=t))
json.dump(cams,open("nodes.json","w"))
