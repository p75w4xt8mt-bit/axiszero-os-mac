import Foundation

func checkProvider() throws {
    let request = try Provider.request(token: "test-only", model: "sample", instructions: "Guide", input: "A day in May")
    let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
    assert(request.url?.absoluteString == "https://api.openai.com/v1/responses" && request.httpMethod == "POST")
    assert(Set(body.keys) == ["model", "instructions", "stream", "store", "input"])
    assert(body["stream"] as? Bool == true && body["store"] as? Bool == false)
    assert(body["input"] as? [[String: String]] == [["role": "user", "content": "A day in May"]])
    try checkModelAPIs()
    try checkClaudeCode()
    do {
        let service = ProviderKey.elevenLabs
        let check = try service.checkRequest("test-only")
        assert(check.url?.scheme == "https" && !check.url!.absoluteString.contains("test-only"))
        do { _ = try service.checkRequest("test-only\r\nBad"); fatalError("Accepted invalid header") }
        catch is ConnectionFailure {}
    }
    let lines = [
        "event: response.created", #"data: {"type":"response.created"}"#,
        #"data: {"type":"response.output_text.delta","delta":"discard"}"#,
        "event: response.completed",
        #"data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Sample response"}]}]}}"#
    ]
    var deltas = ""
    let results = try lines.compactMap { try Provider.reply($0, plan: true, deltas: &deltas) }
    assert(results == ["Sample response"])
    for plan in [true, false] {
        var buffer = ""
        let stream = [
            #"data: {"type":"response.output_text.delta","delta":"Sample "}"#,
            #"data: {"type":"response.reasoning_text.delta","delta":"ignored"}"#,
            #"data: {"type":"response.output_text.delta","delta":"reply"}"#,
            #"data: {"type":"response.completed","response":{"status":"completed","output":[]}}"#
        ]
        let replies = try stream.map { try Provider.reply($0, plan: plan, deltas: &buffer) }
        assert(replies == [nil, nil, nil, "Sample reply"])
    }
    for line in ["data: broken", #"data: {"type":"response.completed","response":{"status":"incomplete"}}"#, #"data: {"type":"response.incomplete"}"#, #"data: {"type":"response.completed"}"#,
                 #"data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded","message":"sensitive"}}}"#] {
        do { _ = try Provider.reply(line, plan: true, deltas: &deltas); fatalError("Accepted failed event") }
        catch let error as ConnectionFailure {
            assert(!error.localizedDescription.contains("sensitive"))
            if line.contains("limit") { assert(error.localizedDescription.contains("Manage usage")) }
        }
    }
    let document = #"{"object":"response","status":"completed","error":null,"output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Full reply"}]}]}"#
    let full = try Provider.finalJSON(Data(document.utf8), plan: true)
    assert(full == "Full reply")
    for bad in [document.replacingOccurrences(of:"completed",with:"incomplete"),
                document.replacingOccurrences(of:"assistant",with:"user"),
                #"{"text":"unexpected"}"#, #"{"error":{"message":"sensitive"}}"#, "<html>"] {
        do { _ = try Provider.finalJSON(Data(bad.utf8), plan: true); fatalError("Accepted invalid document") }
        catch let error as ConnectionFailure { assert(!error.localizedDescription.contains("sensitive")) }
    }
    for code in [302, 401, 403, 429, 503] {
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        do { try Provider.requireOK(response, plan: true); fatalError("Accepted HTTP error") }
        catch let error as ConnectionFailure {
            if code == 429 { assert(error.localizedDescription.contains("Manage usage")) }
        }
    }
    print("Key checks, Responses contract, streaming completion and provider errors passed")
}

private func checkModelAPIs() throws {
    let url = "https://models.example:8443/api/v1"
    let custom = try ModelAPI(.custom, model: "org/model:free", base: url + "/")
    let second = try ModelAPI(.custom, model: "other", base: "https://other.example/v1")
    let path = try ModelAPI(.custom, model: "other", base: url + "/other")
    let same = try ModelAPI(.custom, model: "other", base: url)
    assert(ModelConnection.sample.salesRewriteAPI == nil)
    assert(ModelConnection.plan.salesRewriteAPI == nil)
    assert(ModelConnection.api(custom).salesRewriteAPI == custom)
    assert(!APIService.allCases.contains { $0.rawValue == "Google Gemini" })
    for host in ["generativelanguage.googleapis.com", "GENERATIVELANGUAGE.googleapis.com.", "us.generativelanguage.googleapis.com"] {
        assert((try? ModelAPI(.custom, model: "demo", base: "https://\(host)/v1beta/openai")) == nil)
    }
    assert(custom.credential != second.credential && custom.credential != path.credential)
    assert(custom.credential == same.credential && custom.credential != .elevenLabs)
    for format in APIFormat.allCases {
        let full = try ModelAPI(.custom, model: "demo", base: url + "/" + format.path + "/", format: format)
        assert(full.credential == custom.credential && full.destination.absoluteString == url + "/" + format.path)
    }
    for address in ["http://host", "https://key@host", url + "?token=x", url + "#foo", url + "/../bad",
                    url + "/messages", url + "/responses", url + "\n",
                    "https://host:80000", "https://host/%2e%2e", "https://host\\@other"] {
        assert((try? ModelAPI(.custom, model: "demo", base: address)) == nil)
    }
    for id in ["", "bad\tid", "../admin", "model?a=b", "demo#test"] {
        assert((try? ModelAPI(.openAI, model: id)) == nil)
    }
    for service in APIService.allCases {
        let target = service == .custom ? custom : try ModelAPI(service, model: service.defaults.model, base: url)
        let check = try target.checkRequest("fake-key")
        let post = try target.request(key: "fake-key", instructions: "Guide", input: "Hello")
        let body = try JSONSerialization.jsonObject(with: post.httpBody!) as! [String: Any]
        assert(body["model"] as? String == target.model && post.httpMethod == "POST")
        assert((try? target.checkRequest("key\r\nBad")) == nil)
        assert(check.httpMethod == "GET" && check.url?.host == post.url?.host)
        assert(!post.url!.absoluteString.contains("fake-key"))
        if service != .custom { assert(target.base.absoluteString == service.defaults.base) }
        if service == .openAI { assert(target.credential.rawValue == "OpenAI") }
        if service == .anthropic {
            assert(post.value(forHTTPHeaderField: "x-api-key") == "fake-key")
            assert(post.value(forHTTPHeaderField: "Authorization") == nil)
            assert(body["system"] as? String == "Guide" && post.url?.path == "/v1/messages")
        } else {
            assert(check.value(forHTTPHeaderField: "Authorization") == "Bearer fake-key")
            assert(post.value(forHTTPHeaderField: "Authorization") == "Bearer fake-key")
        }
    }
    assert(custom.destination.absoluteString == url + "/chat/completions")
    try custom.checkReply(["data": [["id": custom.model]]])
    do { try custom.checkReply(["data": [["id":"wrong"]]]); fatalError("Wrong model") }
    catch is ConnectionFailure {}
    let message = ["role":"assistant", "content":"Done"]
    let chat = try custom.reply(["choices": [["finish_reason":"stop","message":message]]])
    assert(chat == "Done")
    assert((try? custom.reply(["choices": [["finish_reason":"length","message":message]]])) == nil)
    let anthropic = try ModelAPI(.custom, model: "demo", base: url, format: .messages)
    let text = try anthropic.reply(["role":"assistant","stop_reason":"end_turn",
        "content":[["type":"thinking","text":"hidden"],["type":"text","text":"Done"]]])
    assert(text == "Done" && anthropic.destination.absoluteString == url + "/messages")
    assert((try? anthropic.reply(["role":"assistant","stop_reason":"max_tokens","content":[]])) == nil)
    let responses = try ModelAPI(.custom, model: "demo", base: url, format: .responses)
    let request = try responses.request(key: "fake-key", instructions: "Guide", input: "Task")
    assert(request.url?.absoluteString == url + "/responses")
    print("Custom endpoints, key isolation, presets and response formats passed")
}

private func checkClaudeCode() throws {
    let status = #"{"loggedIn":true,"authMethod":"claude.ai","subscriptionType":"max","apiProvider":"firstParty"}"#
    let account = try ClaudeCode.account(Data(status.utf8))
    assert(account.subscription && ModelConnection.claude(account).salesRewriteAPI == nil)
    assert(ModelConnection.claude(account).recipient == "Anthropic via Claude Code")
    for bad in ["{}", status.replacingOccurrences(of: "true", with: "false")] {
        assert((try? ClaudeCode.account(Data(bad.utf8))) == nil)
    }
    for field in ["claude.ai", "firstParty", "max"] {
        let other = try ClaudeCode.account(Data(status.replacingOccurrences(of: field, with: "other").utf8))
        assert(other != account && !other.subscription)
    }
    let key = try ClaudeCode.account(Data((status.dropLast() + #","apiKeySource":"external"}"#).utf8))
    assert(key != account && !key.subscription)
    let switched = try ClaudeCode.account(Data((status.dropLast() + #","orgId":"another"}"#).utf8))
    assert(switched != account)
    let success = #"{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn","result":"OK"}"#
    let reply = try ClaudeCode.reply(Data(success.utf8))
    assert(reply == "OK")
    for field in ["false", "end_turn", "success"] {
        let failure = success.replacingOccurrences(of: field, with: "true")
        assert((try? ClaudeCode.reply(Data(failure.utf8))) == nil)
    }
    print("Claude Code subscription boundary and complete replies passed")
}
