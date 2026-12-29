// g++ -O3 -std=c++17 pack.cpp -o pack && ./pack after national.py
#include <bits/stdc++.h>
using namespace std;
using U=uint32_t;
struct Raw{int64_t id;int y,x;};
struct Edge{U v,meta;};
struct Node{int y,x;vector<Edge> edges;};
template<class T> void put(ofstream& out,T n){out.write((char*)&n,sizeof(n));}
template<class F> void scan(F f){
 ifstream in("vn.raw",ios::binary);
 U n,name,bits;
 while(in.read((char*)&n,4)){
  in.read((char*)&name,4);in.read((char*)&bits,4);
  vector<Raw> p(n);in.read((char*)p.data(),n*16);assert(in);
  f(p,name,bits);
 }
}
U tile(const Node& n){return n.y/5000*100000+n.x/5000;}
int main(){
 unordered_map<int64_t,U> index;index.reserve(16000000);
 scan([&](auto& p,U,U){for(auto n:p)index[n.id]++;});
 vector<Node> nodes;nodes.reserve(10000000);
 map<U,vector<U>> samples;
 scan([&](auto& p,U name,U bits){
  double len=0;U prev=0;int last=0;
  for(int i=0;i<(int)p.size();i++){
   auto& n=p[i];auto& ref=index[n.id];
   if(i)len+=hypot(n.x-p[i-1].x,n.y-p[i-1].y);
   if(i && i+1<(int)p.size() && ref==1 && len<8000){
    double x=p[i+1].x-p[last].x,y=p[i+1].y-p[last].y;
    if(abs(x*(n.y-p[last].y)-y*(n.x-p[last].x))<300*hypot(x,y) && i-last<5) continue;
   }
   if(!(ref&0x80000000u)){ref=nodes.size()|0x80000000u;nodes.push_back({(n.y+5)/10,(n.x+5)/10,{}});}
   U v=ref&0x7fffffff;
   if(i && prev!=v){
    nodes[prev].edges.push_back({v,(name<<8)|bits});
    nodes[v].edges.push_back({prev,(name<<8)|(bits&192)|((bits&7)<<3)|((bits>>3)&7)});
   }
   if(i==0) samples[name].push_back(v);
   prev=v;last=i;len=0;
  }
 });
 index.clear();
 vector<U> order(nodes.size()),rev(nodes.size());iota(order.begin(),order.end(),0);
 sort(order.begin(),order.end(),[&](U a,U b){U x=tile(nodes[a]),y=tile(nodes[b]);return x!=y?x<y:a<b;});
 for(U i=0;i<order.size();i++)rev[order[i]]=i;
 ofstream out("vn.bin",ios::binary);
 U total=0;
 put(out,(U)nodes.size());
 for(auto v:order){auto& n=nodes[v];put(out,n.y);put(out,n.x);put(out,total);total+=n.edges.size();}
 put(out,0);put(out,0);put(out,total);
 for(auto v:order)for(auto e:nodes[v].edges){put(out,rev[e.v]);put(out,e.meta);}
 for(auto& [name,ids]:samples){
  set<U> used;
  for(auto i:ids) if(used.insert(tile(nodes[i])).second){put(out,name);put(out,rev[i]);}
 }
 cerr<<nodes.size()<<" nodes, "<<total<<" edges\n";
}
