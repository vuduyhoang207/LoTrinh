
for (i,mode) in ["driving","walking","two-wheeler"].enumerated() {
    let link = GoogleRoute.link(21.012,105.808,i)!
    let params = URLComponents(url:link,resolvingAgainstBaseURL:false)!.queryItems!
    precondition(link.host == "www.google.com")
    precondition(params.contains(URLQueryItem(name:"destination",value:"21.012,105.808")))
    precondition(params.contains(URLQueryItem(name:"travelmode",value:mode)))
}
precondition(GoogleRoute.link(95,108,0) == nil && GoogleRoute.link(10,107,3) == nil)

precondition(GoogleRoute.coordinate("https://maps.apple.com/?ll=21.2%2C105.4")?.0 == 21.2)
precondition(GoogleRoute.coordinate(GoogleRoute.link(10.71,106.2,1)!.absoluteString)?.1 == 106.2)
precondition(GoogleRoute.coordinate("10.5, 106.4")?.0 == 10.5)
precondition(GoogleRoute.coordinate("nan,100") == nil)
precondition(GoogleRoute.coordinate("12,222") == nil)
