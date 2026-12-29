import json,sys,collections
data=json.load(open('App/cameras.json'))
out=[]
for n in json.load(open(sys.argv[1])):
 t=n['tags']
 if t.get('highway')=='speed_camera': label='Camera tốc độ'
 elif t.get('enforcement')=='maxspeed': label='Điểm kiểm tra tốc độ'
 elif 'tín_hiệu_đèn' in t.get('surveillance',''): label='Camera tín hiệu đèn'
 elif t.get('surveillance:type')=='ALPR': label='Camera biển số'
 elif t.get('surveillance:zone')=='traffic' or t.get('surveillance')=='traffic': label='Camera giao thông'
 else:continue
 n['label']=label
 out.append(n)
data={'source':'© OpenStreetMap contributors, ODbL 1.0, Geofabrik Vietnam 261228','elements':out}
print(collections.Counter(n['label'] for n in out))
json.dump(data,open('App/cameras.json','w'),ensure_ascii=False,indent=2)
