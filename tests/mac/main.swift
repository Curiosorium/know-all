import Foundation
let api = Provider("https://example.org/v1/", "demo", "sample")!
precondition(api.endpoint.absoluteString == "https://example.org/v1/chat/completions")
precondition(Provider("http://example.org", "demo", "sample") == nil)
precondition(Provider("https://example.org?key=secret", "demo", "sample") == nil)
let local = Provider("http://127.0.0.1:9999/v1/chat/completions","demo","sample")!
precondition(local.endpoint.path == "/v1/chat/completions")
let req = try api.request("test")
precondition(req.value(forHTTPHeaderField: "Authorization") == "Bearer demo")
let requestBody = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String:Any]
precondition((requestBody["response_format"] as? [String:String])?["type"] == "json_object")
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
    precondition(input.hasSuffix("\n陷印") && input.contains("这个词在这里简单来说是什么意思？"))
    precondition(!input.contains("这句话简单来说是什么意思？"))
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
let webReq = try api.webRequest("陷印", field: .design, level: .beginner, mode: .term)
precondition(webReq.url?.absoluteString == "https://example.org/v1/responses")
let webBody = try JSONSerialization.jsonObject(with: webReq.httpBody!) as! [String:Any]
precondition(webBody["input"] as? String == "陷印")
precondition(webBody["tool_choice"] as? String == "required")
precondition((webBody["tools"] as? [[String:Any]])?.first?["type"] as? String == "web_search")
precondition((webBody["instructions"] as? String)?.contains("必须实际调用 web_search") == true)
let fixture = #"{"status":"completed","output":[{"type":"web_search_call","status":"completed"},{"type":"message","content":[{"type":"output_text","text":"让两种颜色叠一点","annotations":[{"type":"url_citation","url":"https://example.org/print"}]}]}]}"#
precondition(WebAnswer.parse(Data(fixture.utf8))?.links.count == 1)
precondition(WebAnswer.parse(Data(fixture.replacingOccurrences(of:"https:", with:"file:").utf8))?.links.isEmpty == true)
precondition(WebAnswer.parse(Data(fixture.replacingOccurrences(of:"web_search_call", with:"unknown").utf8)) == nil)
precondition(PlainSpeech.clean("我看了文章。[武汉大学](https://example.org/paper)") == "我看了文章。")
precondition(PlainSpeech.clean("我看了文章。 https://example.org/paper") == "我看了文章。")
precondition(!PlainSpeech.personChanged("你觉得呢？", "你怎么看？", .sentence))
precondition(PlainSpeech.personChanged("我们决定了", "我决定了", .sentence))

let phrase = "百合线"
let example = "编剧决定给女主安排百合线，或者干脆取消感情线。"
let reply = #"{"domain":"二次元","difficult":["百合线","感情线"],"text":"编剧决定，要么让女主和另一位女生谈恋爱，要么让她不谈恋爱。","notes":{}}"#
let parsed = Explanation.parse(reply)!
precondition(parsed.domain == .anime)
precondition(parsed.problem(source: example, mode: .sentence, level: .beginner) == nil)
let repeated = Explanation.parse(#"{"text":"女主要走百合线，也可以没有感情线。","difficult":["百合线","感情线"]}"#)!
precondition(repeated.problem(source: example, mode: .sentence, level: .beginner) != nil)
precondition(Explanation.parse("百合线。")!.problem(source: phrase, mode: .term, level: .basic) != nil)
precondition(Explanation.parse("两个女性角色之间的恋爱故事。")!.problem(source: phrase, mode: .term, level: .beginner) == nil)
precondition(PlainSpeech.echoes(example, "编剧决定给女主安排百合线或干脆取消感情线。", mode: .sentence, level: .beginner))
precondition(!PlainSpeech.echoes(example, parsed.text, mode: .sentence, level: .beginner))
precondition(Explanation.parse("{broken") == nil)
precondition(Explanation.parse("设计｜印刷时多留一点边。")?.domain == .design)
let notes = Explanation.parse(#"{"text":"需要多组参数数据。","notes":{"参数":"描述或调整事物的数值。","无关":"不应出现。"}} "#)!
precondition(notes.notes.count == 1 && notes.notes["参数"] != nil)
precondition(PlainSpeech.lostPaper("语义学 paper", "语义学文章"))
precondition(!PlainSpeech.lostPaper("打印机缺 paper", "打印机缺纸"))
let verified = try api.request(example, mode: .sentence, level: .beginner, context: "讨论剧本", correction: "请重新解释", evidence: "核实材料样本")
let packet = try JSONSerialization.jsonObject(with: verified.httpBody!) as! [String:Any]
let chat = packet["messages"] as! [[String:String]]
let question = chat.last!["content"]!
precondition(question.contains("这句话简单来说是什么意思？") && question.hasSuffix(example))
precondition(question.contains("讨论剧本") && question.contains("核实材料样本") && question.contains("请重新解释"))
precondition(!chat[0]["content"]!.contains(phrase))
precondition(PlainSpeech.policy.contains("读懂聊天消息"))
precondition(Background.allCases == [.beginner, .basic])
precondition(Background.at(0) == .beginner && Background.at(0.4999) == .beginner)
precondition(Background.at(0.5) == .basic && Background.at(1) == .basic)
var knob = ReadingPosition()
precondition(knob.release(at: 0.23) == nil && knob.fraction == 0.23)
precondition(knob.release(at: 0.48) == nil && knob.fraction == 0.48)
precondition(knob.release(at: 0.51) == .basic && knob.fraction == 0.51)
precondition(knob.release(at: 0.86) == nil && knob.fraction == 0.86)
precondition(knob.release(at: 0.5) == nil && knob.fraction == 0.5)
precondition(knob.release(at: 0.17) == .beginner && knob.fraction == 0.17)
precondition(knob.release(at: -0.2) == nil && knob.fraction == 0)
precondition(knob.release(at: 1.2) == .basic && knob.fraction == 1)
var answers = SelectionAnswers()
let leftKey = AnswerKey(field: .auto, mode: .sentence, level: .beginner, online: false)
let rightKey = leftKey.otherLevel
let firstAnswer = SavedAnswer(explanation: notes, links: [], detected: .science)
let alternateAnswer = SavedAnswer(explanation: parsed, links: [], detected: .anime)
_ = answers.remember(firstAnswer, for: leftKey)
precondition(answers[rightKey] == nil)
_ = answers.remember(alternateAnswer, for: rightKey)
precondition(answers[rightKey.otherLevel]?.explanation.text == notes.text)
precondition(answers[rightKey]?.explanation.text == parsed.text)
let locked = answers.remember(alternateAnswer, for: leftKey)
precondition(locked.explanation.text == notes.text && locked.explanation.notes == notes.notes)
precondition(locked.detected == .science)
precondition(answers[AnswerKey(field: .design, mode: .sentence, level: .beginner, online: false)] == nil)
precondition(answers[AnswerKey(field: .auto, mode: .term, level: .beginner, online: false)] == nil)
let onlineKey = AnswerKey(field: .auto, mode: .sentence, level: .beginner, online: true)
let webAnswer = SavedAnswer(explanation: parsed, links: [URL(string: "https://example.org")!], detected: .anime)
_ = answers.remember(webAnswer, for: onlineKey)
precondition(answers[onlineKey]?.links == webAnswer.links && answers[leftKey]?.links.isEmpty == true)
let anchored = try api.request("测试", level: .basic, previousLevel: "上次解释内容")
let anchoredBody = try JSONSerialization.jsonObject(with: anchored.httpBody!) as! [String:Any]
let anchoredChat = anchoredBody["messages"] as! [[String:String]]
precondition(anchoredChat.last!["content"]!.contains("上次解释内容"))
answers = SelectionAnswers()
precondition(answers[leftKey] == nil && answers[onlineKey] == nil)
print("Mac client checks passed")
