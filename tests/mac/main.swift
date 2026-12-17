import Foundation
let api = Provider("https://example.org/v1/", "demo", "sample")!
precondition(api.endpoint.absoluteString == "https://example.org/v1/chat/completions")
precondition(Provider("http://example.org", "demo", "sample") == nil)
precondition(Provider("https://example.org?key=secret", "demo", "sample") == nil)
let local = Provider("http://127.0.0.1:9999/v1/chat/completions","demo","sample")!
precondition(local.endpoint.path == "/v1/chat/completions")
let req = try api.request("test")
precondition(req.value(forHTTPHeaderField: "Authorization") == "Bearer demo")
let response = Data(#"{"choices":[{"message":{"content":"ok"}}]}"#.utf8)
precondition(Provider.display(response, status: 200) == "ok")
precondition(Provider.display(nil, status: 401).contains("鉴权"))
precondition(Provider.readable(" \u{fffc}\u{200b}\n") == nil)
precondition(Provider.asksForSource("请提供需要改写的原句，以便我能为您进行通俗的中文改写。"))
precondition(!Provider.asksForSource("今天可能要晚点。"))
let original = "中文「引号」\n第二行🙂"
for plain in [false, true] {
    let request = try api.request(original, plain: plain)
    let object = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String:Any]
    let messages = object["messages"] as! [[String:String]]
    precondition(messages.count == (plain ? 1 : 2))
    precondition(messages.last?["role"] == "user")
    precondition(messages.last?["content"]?.hasSuffix(original) == true)
}
print("Mac client checks passed")
