import Foundation
let api = Provider("https://example.org/v1/", "demo", "sample")!
precondition(api.endpoint.absoluteString == "https://example.org/v1/chat/completions")
precondition(Provider("http://example.org", "demo", "sample") == nil)
precondition(Provider("https://example.org?key=secret", "demo", "sample") == nil)
let local = Provider("http://127.0.0.1:9999/v1/chat/completions","demo","sample")!
precondition(local.endpoint.path == "/v1/chat/completions")
let req = try api.request(["focus":"test","context":"test"])
precondition(req.value(forHTTPHeaderField: "Authorization") == "Bearer demo")
let response = Data(#"{"choices":[{"message":{"content":"ok"}}]}"#.utf8)
precondition(Provider.display(response, status: 200) == "ok")
precondition(Provider.display(nil, status: 401).contains("鉴权"))
print("Mac client checks passed")
