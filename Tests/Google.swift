
for (i,mode) in ["driving","walking","two-wheeler"].enumerated() {
    let link = GoogleRoute.link(21.012,105.808,i)!
    let params = URLComponents(url:link,resolvingAgainstBaseURL:false)!.queryItems!
    precondition(link.host == "www.google.com")
    precondition(params.contains(URLQueryItem(name:"destination",value:"21.012,105.808")))
    precondition(params.contains(URLQueryItem(name:"travelmode",value:mode)))
}
precondition(GoogleRoute.link(95,108,0) == nil && GoogleRoute.link(10,107,3) == nil)
