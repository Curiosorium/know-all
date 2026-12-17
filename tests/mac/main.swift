import Foundation
let api = Provider("https://example.org/v1/", "demo", "sample")!
precondition(api.endpoint.absoluteString == "https://example.org/v1/chat/completions")
precondition(Provider("http://example.org", "demo", "sample") == nil)
precondition(Provider("https://example.org?key=secret", "demo", "sample") == nil)
let local = Provider("http://127.0.0.1:9999/v1/chat/completions","demo","sample")!
precondition(local.endpoint.path == "/v1/chat/completions")
let req = try api.request(["focus":"陷印","context":"印厂要做陷印"])
precondition(req.value(forHTTPHeaderField: "Authorization") == "Bearer demo")
let response = Data(#"{"choices":[{"message":{"content":"多叠一点颜色"}}]}"#.utf8)
precondition(Provider.display(response, status: 200) == "多叠一点颜色")
precondition(Provider.display(nil, status: 401).contains("鉴权"))
for row in offlineRows {
    precondition(offline(row[0]+"。", row[1], true, true) == row[2])
    precondition(offline(row[0], "", false, false) == row[5])
}
print("Mac client checks passed")
