func sample(_ heading:Double, accuracy:Double = 5) -> CLLocation {
    CLLocation(coordinate:.init(latitude:21,longitude:105),altitude:0,horizontalAccuracy:accuracy,verticalAccuracy:5,course:heading,courseAccuracy:5,speed:10,speedAccuracy:1,timestamp:Date())
}
func segment(_ x:Int32, _ n:UInt8) -> Data {
    var bytes = [Int32(20999500),x,21000500,x].withUnsafeBytes { Data($0) }
    bytes.append(contentsOf:[n,60,40,0])
    return bytes
}
let line = segment(105000000,80)
let index = RoadIndex(bytes:line)
precondition(index.lookup(sample(0),scooter:false)==80)
precondition(index.lookup(sample(180),scooter:false)==60)
precondition(index.lookup(sample(0),scooter:true)==40)
precondition(index.lookup(sample(180),scooter:true)==0)
precondition(index.lookup(sample(90),scooter:false)==0)
precondition(index.lookup(sample(0,accuracy:30),scooter:false)==0)
precondition(RoadIndex(bytes:line+segment(105000030,50)).lookup(sample(0),scooter:false)==0)
print("RoadIndex OK")
