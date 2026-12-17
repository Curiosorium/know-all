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
precondition(TranslationMode.infer("陷印") == .term)
precondition(TranslationMode.infer("token") == .term)
precondition(TranslationMode.infer("M/M/c") == .term)
precondition(TranslationMode.infer("今天还要修改，明天送印。") == .sentence)
for plain in [true, false] {
    let query = try api.request("陷印", mode: .term, plain: plain)
    let body = try JSONSerialization.jsonObject(with: query.httpBody!) as! [String:Any]
    let messages = body["messages"] as! [[String:String]]
    let input = messages.last!["content"]!
    precondition(input.hasSuffix("：\n陷印") && input.contains("解释这个词或短语在当前语境中的具体含义"))
    precondition(!input.contains("先理解选区再转译"))
}
for field in Field.allCases {
    for level in Background.allCases {
        for mode in [TranslationMode.term, .sentence] {
            let query = try api.request("测试", mode: mode, field: field, level: level)
            let body = try JSONSerialization.jsonObject(with: query.httpBody!) as! [String:Any]
            let messages = body["messages"] as! [[String:String]]
            let prompt = messages[0]["content"]!
            precondition(prompt.contains(field.guide) && prompt.contains(level.guide))
            precondition(prompt.contains(mode == .term ? "词义模式" : "整句模式"))
        }
    }
}
precondition(Field.guess("陷印") == .design)
precondition(Field.guess("积分") == .science)
precondition(Field.guess("净现值") == .business)
precondition(Field.guess("吃谷") == .anime)
precondition(Field.guess("你好") == .auto)
precondition(Field.decode("设计|红蓝|对比", fallback: .auto).1 == "红蓝|对比")
precondition(Field.decode("商科|收入", fallback: .design).0 == .business)
precondition(Field.decode("无标签", fallback: .anime).1 == "无标签")
let context = Provider.surrounding("出血", in: "印刷前留出血三毫米")
precondition(context == "印刷前留【选区】三毫米")
precondition(Provider.surrounding("出血", in: "不相关") == "")
precondition(Provider.surrounding("甲", in: "甲", previous: String(repeating:"前", count: 90), next: String(repeating:"后", count: 90)).count == 164)
let contextual = try api.request("出血", mode: .term, context: context)
let payload = try JSONSerialization.jsonObject(with: contextual.httpBody!) as! [String:Any]
let msgs = payload["messages"] as! [[String:String]]
precondition(msgs.last!["content"]!.contains(context))
precondition(msgs.last!["content"]!.hasSuffix("出血"))
precondition(TranslationMode.infer("你先把字距拉开") == .sentence)
precondition(Field.decode("自动|让两块颜色叠一点", fallback: .design).0 == .design)
precondition(Field.decode("设计｜把字排紧一点", fallback: .auto).0 == .design)
precondition(Field.decode("【商科】：赚的钱", fallback: .auto).0 == .business)
precondition(Field.decode("理科\n数量变化的快慢", fallback: .design).0 == .science)
precondition(Field.decode("二次元|喜欢同一个角色的人", fallback: .science).0 == .anime)
precondition(Field.decode("表示印刷时多留的边", fallback: .auto).0 == .design)
let webReq = try api.webRequest("陷印", field: .design, level: .beginner, mode: .term)
precondition(webReq.url?.absoluteString == "https://example.org/v1/responses")
let webBody = try JSONSerialization.jsonObject(with: webReq.httpBody!) as! [String:Any]
precondition(webBody["input"] as? String == "陷印")
precondition(webBody["tool_choice"] as? String == "required")
let fixture = #"{"status":"completed","output":[{"type":"web_search_call","status":"completed"},{"type":"message","content":[{"type":"output_text","text":"让两种颜色叠一点","annotations":[{"type":"url_citation","url":"https://example.org/print"}]}]}]}"#
precondition(WebAnswer.parse(Data(fixture.utf8))?.links.count == 1)
precondition(WebAnswer.parse(Data(fixture.replacingOccurrences(of:"https:", with:"file:").utf8)) == nil)
precondition(WebAnswer.parse(Data(fixture.replacingOccurrences(of:"web_search_call", with:"unknown").utf8)) == nil)
let originalMessage = "我最近读了一篇关于人类认知神经的数学建模的论文"
precondition(PlainSpeech.needsRetry(originalMessage, "我读了一篇关于人脑运作的数学模型的论文。", .sentence, .beginner))
precondition(PlainSpeech.needsRetry(originalMessage, "你读到的方法可以用来研究人机协作。", .sentence, .beginner))
precondition(!PlainSpeech.needsRetry(originalMessage, "我最近读了一篇论文，讲的是怎么用数字和算式研究人是怎么想事情的。", .sentence, .beginner))
precondition(PlainSpeech.clean("我看了文章。[武汉大学](https://example.org/paper)") == "我看了文章。")
precondition(PlainSpeech.clean("我看了文章。 https://example.org/paper") == "我看了文章。")
precondition(!PlainSpeech.personChanged("你觉得呢？", "你怎么看？", .sentence))
precondition(PlainSpeech.personChanged("我们决定了", "我决定了", .sentence))
precondition((webBody["instructions"] as? String)?.contains(PlainSpeech.policy) == true)
precondition(PlainSpeech.policy.contains("读者能否说出对方谈的对象") && PlainSpeech.policy.contains("本程序无法翻译"))
precondition(Field.decode("学术｜一篇语义学论文", fallback: .science).1 == "一篇语义学论文")
precondition(Field.decode("学术｜一篇语义学论文", fallback: .science).0 == .auto)
precondition(Field.decode("A|B", fallback: .auto).1 == "A|B")
precondition(Field.decode(#"{"domain":"设计","text":"甲|乙"}"#, fallback: .auto).1 == "甲|乙")
precondition(Field.decode(#"{"domain":"语言学","text":"论文"}"#, fallback: .science).0 == .auto)
precondition(Field.decode("{broken", fallback: .auto).1.isEmpty)
precondition(PlainSpeech.needsRetry("语义学 paper", "一篇文章", .term, .basic))
precondition(!PlainSpeech.needsRetry("打印机没 paper 了", "打印机没纸了", .sentence, .beginner))
precondition(!PlainSpeech.needsRetry("HAI", "HAI 可能有多种含义。", .term, .beginner))
precondition(!PlainSpeech.personChanged("无意间刷到论文", "我无意间刷到论文", .sentence))
precondition(!PlainSpeech.needsRetry("数学建模", "数学建模就是用算式表示现实问题。", .term, .beginner))
let sample = "测试还需要一批参数样本。"
precondition(PlainSpeech.needsRetry(sample, "测试还需要一批参数样本！", .sentence, .beginner))
precondition(PlainSpeech.needsRetry(sample, "测试还需要一批数据。", .sentence, .basic))
precondition(!PlainSpeech.needsRetry(sample, "测试还需要一批具体的参数数据。", .sentence, .beginner))
precondition(PlainSpeech.needsRetry("参数", "参数。", .term, .advanced))
precondition(!PlainSpeech.needsRetry("参数", CommunityTerms.index["参数"]!.meaning, .term, .beginner))
precondition(Field.decode(#"{"domain":"通用","text":"测试"}"#, fallback: .science).0 == .science)
precondition(Field.decode("通用｜测试", fallback: .science).0 == .science)
precondition(CommunityTerms.matches("暂无记录").isEmpty)
precondition(CommunityTerms.matches("📷参数和参数").map { $0.0.location } == [2, 5])
precondition(CommunityTerms.matches("参数数据").first?.0 == NSRange(location: 0, length: 2))
precondition(Field.guess("旮旯给木") == .anime)
precondition(Field.guess("GalGame") == .anime)
precondition(CommunityTerms.matches("legalgame").isEmpty)
for f in [Field.auto, .anime] {
    precondition(CommunityTerms.exact("旮旯给木", field: f )?.meaning.contains("Galgame") == true)
    precondition(CommunityTerms.exact("“GAL GAME”", field: f) != nil)
    precondition(CommunityTerms.exact("旮旯", field: f) == nil)
    precondition(CommunityTerms.exact("这是旮旯给木", field: f) == nil)
}
precondition(CommunityTerms.exact("旮旯给木", field: .business) == nil)
precondition(PlainSpeech.needsRetry("旮旯给木", "给角落放木头。", .term, .basic))
precondition(PlainSpeech.needsRetry("新词", "调侃或戏谑，表示某种事物或现象。", .term, .advanced))
precondition(!PlainSpeech.needsRetry("旮旯给木", "Galgame 的谐音。", .term, .beginner))
precondition(CommunityTerms.hint("旮旯给木的配乐").contains("Galgame"))
precondition(CommunityTerms.hint("墙角旮旯").isEmpty)
for entry in CommunityTerms.entries {
    for name in entry.names {
        precondition(CommunityTerms.exact(name, field: entry.domain)?.meaning == entry.meaning)
        precondition(CommunityTerms.matches(name, field: entry.domain).count == 1)
    }
}
precondition(CommunityTerms.exact("paper", field: .auto, context: "打印机缺纸") == nil)
precondition(CommunityTerms.exact("paper", field: .auto, context: "语义学")?.names.first == "论文")
precondition(CommunityTerms.exact("谷子", field: .auto, context: "地里收割") == nil)
precondition(CommunityTerms.exact("出血", field: .auto, context: "海报印刷")?.domain == .design)
precondition(CommunityTerms.exact("出血", field: .auto, context: "手指") == nil)
precondition(CommunityTerms.exact("ＲＯＩ", field: .auto)?.domain == .business)
precondition(CommunityTerms.matches("毛利率和毛利").map { $0.0.length } == [3,2])
precondition(CommunityTerms.matches("无衬线体").count == 1)
precondition(CommunityTerms.hint("参数样本和参数").contains("参数样本"))
precondition(CommunityTerms.entries.count >= 420)
precondition(CommunityTerms.exact("OP", field: .anime, context: "这首【选区】太好听了")?.names.first == "片头曲")
precondition(CommunityTerms.exact("OP", field: .anime, context: "这个英雄太【选区】了")?.names.first == "强度超标")
precondition(CommunityTerms.exact("OP", field: .auto, context: "回复原帖")?.names.first == "楼主")
precondition(CommunityTerms.exact("OP", field: .anime) == nil)
precondition(CommunityTerms.choices("OP", field: .anime) == "片头曲 / 强度超标")
precondition(CommunityTerms.exact("CPA", field: .business, context: "备考")?.names.first == "注册会计师")
precondition(CommunityTerms.exact("CPA", field: .business, context: "广告投放")?.names.first == "单次行动成本")
precondition(CommunityTerms.exact("gradient", field: .design)?.names.first == "渐变")
precondition(CommunityTerms.exact("gradient", field: .science)?.names.first == "梯度")
precondition(CommunityTerms.matches("POP SHOP").isEmpty)
precondition(CommunityTerms.matches("这首OP好听").first?.1.names.first == "片头曲")
precondition(CommunityTerms.matches("线性无关和零空间").count == 2)
print("Mac client checks passed")
