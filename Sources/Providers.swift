import Foundation

/// A model you can pick. `sees` is nil when the provider doesn't say whether it reads pictures.
struct AIModel: Codable, Equatable, Identifiable { var id: String, name: String, sees: Bool? = nil }

/// The services the assistant can use. Claude has its own request format. The rest share the "chat completions" one.
enum AI: String, Codable, CaseIterable {
    case claude = "anthropic", openai, gemini, grok, mistral, deepseek, openrouter, ollama, other   // the raw value is also the key's name in the Keychain
    typealias Object = [String: Any]

    var title: String {
        switch self {
        case .claude: "Claude (Anthropic)"; case .openai: "ChatGPT (OpenAI)"; case .gemini: "Gemini (Google)"; case .grok: "Grok (xAI)"; case .mistral: "Mistral"; case .deepseek: "DeepSeek"
        case .openrouter: "OpenRouter (hundreds of models)"; case .ollama: "Ollama (runs on this Mac)"; case .other: "Other (your own address)"
        }
    }
    var name: String { switch self { case .claude: "Claude"; case .openai: "OpenAI"; case .gemini: "Gemini"; case .grok: "xAI"; case .mistral: "Mistral"; case .deepseek: "DeepSeek"; case .openrouter: "OpenRouter"; case .ollama: "Ollama"; case .other: "This service" } }
    private var company: String { switch self { case .claude: "Anthropic"; case .gemini: "Google"; default: name } }
    private var site: String {
        switch self {
        case .claude: "platform.claude.com, under API keys"; case .openai: "platform.openai.com/api-keys"; case .gemini: "aistudio.google.com/apikey"; case .grok: "console.x.ai"; case .mistral: "console.mistral.ai"
        case .deepseek: "platform.deepseek.com/api_keys"; case .openrouter: "openrouter.ai/settings/keys"; case .ollama, .other: ""
        }
    }
    var hint: String { switch self { case .claude: "sk-ant-..."; case .other: "Leave empty if it needs none"; default: "Paste your key" } }
    var note: String { self == .other ? "Kept in your Mac's Keychain and sent only to the address above." : "Kept in your Mac's Keychain and sent only to \(company). Create one at \(site)." }
    var usesKey: Bool { self != .ollama }
    var needsKey: Bool { self != .ollama && self != .other }

    func base(_ own: String) -> String {
        switch self {
        case .claude: "https://api.anthropic.com/v1"; case .openai: "https://api.openai.com/v1"; case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"; case .grok: "https://api.x.ai/v1"
        case .mistral: "https://api.mistral.ai/v1"; case .deepseek: "https://api.deepseek.com"; case .openrouter: "https://openrouter.ai/api/v1"; case .ollama: "http://localhost:11434/v1"; case .other: own
        }
    }
    /// Tidies an address someone typed. Nil if it can't be used: a key and screenshots never go over the internet without encryption.
    static func address(_ typed: String) -> String? {
        var t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        func here(_ h: String) -> Bool { h == "localhost" || h == "127.0.0.1" || h == "::1" || h == "[::1]" || h.hasSuffix(".local") }
        if !t.contains("://") { t = (here(URL(string: "http://" + t)?.host() ?? "") ? "http://" : "https://") + t }
        for end in ["/", "/chat/completions", "/models", "/"] where t.hasSuffix(end) { t.removeLast(end.count) }
        guard let u = URL(string: t), let h = u.host(), !h.isEmpty, u.user() == nil, u.query() == nil, u.scheme == "https" || (u.scheme == "http" && here(h)) else { return nil }
        return t
    }
    func call(_ path: String, _ key: String, _ own: String, _ body: Object? = nil) throws -> URLRequest {
        guard let u = URL(string: base(own) + path) else { throw Assistant.Trouble(text: "That address doesn't work. Check it in Settings, Assistant.") }
        var r = URLRequest(url: u, timeoutInterval: body == nil ? 20 : 120)
        if self == .claude { r.setValue(key, forHTTPHeaderField: "x-api-key"); r.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version") }
        else if !key.isEmpty { r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        if let body {
            r.httpMethod = "POST"; r.httpBody = try JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "content-type")
            if body["fallbacks"] != nil { r.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") }
        }
        return r
    }

    // MARK: Asking

    /// The chat completions request. A model known not to read pictures is never sent one.
    func chat(_ turns: [Turn], _ model: AIModel, _ effort: String) -> Object {
        var b: Object = ["model": model.id, "stream": true, "reasoning_effort": effort, "messages": [["role": "system", "content": Assistant.rules]] + turns.filter { !$0.text.isEmpty }.map { t -> Object in
            guard let d = t.shot, model.sees != false else { return ["role": t.mine ? "user" : "assistant", "content": t.text] }
            return ["role": "user", "content": [["type": "text", "text": t.text], ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + d.base64EncodedString()]]]]
        }]
        if self == .openai { b["store"] = false }              // OpenAI keeps no copy for its dashboard
        if self == .openrouter { b["max_tokens"] = 16000 }     // without it, a small balance is refused
        return b
    }
    enum Piece: Equatable { case text(String), cut, declined, failed(String) }
    static func read(_ line: String) -> [Piece] {
        guard line.hasPrefix("data:"), let j = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? Object else { return [] }
        if j["error"] is Object || j["error"] is String { return [.failed(reason(j))] }
        guard let c = (j["choices"] as? [Object])?.first else { return [] }
        let d = c["delta"] as? Object; var out: [Piece] = []
        let t = d?["content"] as? String ?? (d?["content"] as? [Object] ?? []).compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()   // Mistral sends its thinking and its text as separate parts
        if !t.isEmpty { out.append(.text(t)) }
        if let no = d?["refusal"] as? String, !no.isEmpty { out.append(.text(no)) }
        switch c["finish_reason"] as? String { case "length": out.append(.cut); case "content_filter": out.append(.declined); case "error": out.append(.failed(reason(c))); default: break }
        return out
    }
    /// Some open models write their thinking into the answer first. This leaves it out.
    static func visible(_ t: String) -> String {
        let s = String(t.drop { $0.isWhitespace })
        guard s.hasPrefix("<think>") || (!s.isEmpty && "<think>".hasPrefix(s)) else { return t }
        guard let e = s.range(of: "</think>") else { return "" }
        return String(s[e.upperBound...].drop { $0.isWhitespace })
    }

    // MARK: Errors

    /// The message inside an error. Each service wraps it differently.
    static func reason(_ any: Any?) -> String {
        if let s = any as? String { return s }
        if let l = any as? [Any] { return reason(l.first) }
        guard let d = any as? Object else { return "" }
        for k in ["error", "message", "detail", "msg"] { let m = reason(d[k]); if !m.isEmpty { return m } }
        return ""
    }
    func trouble(_ code: Int, _ message: String) -> String {
        let m = message.lowercased()
        if code == 401 || (code == 400 && m.contains("api key")) { return usesKey ? "That API key was not accepted. Check it in Settings, Assistant." : "\(name) asked for a sign-in." }
        if code == 402 || (code == 429 && (m.contains("quota") || m.contains("billing") || m.contains("credit"))) { return self == .claude ? "Your Claude API account is out of credit." : "Your \(name == "This service" ? "" : name + " ")account is out of credit or over its limit." }
        switch code {
        case 429: return "Too many requests right now. Try again in a minute."
        case 500...: return "\(name) is busy right now. Try again in a minute."
        default: return message.isEmpty ? "\(name) answered with error \(code)." : String(message.prefix(300))
        }
    }

    // MARK: Models

    /// The models worth showing from a provider's list: ones that chat, newest first where it says.
    func models(_ data: Data) -> [AIModel]? {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? Object, let all = j["data"] as? [Object] else { return nil }
        let never = ["embed", "whisper", "tts", "transcribe", "moderation", "realtime", "dall-e", "imagen", "imagine", "-image", "image-", "nano-banana", "veo", "lyria", "sora", "-audio", "-live", "robotics", "computer-use", "deep-research", "-ocr", "guard"]
        let openai = ["codex", "-pro", "instruct", "babbage", "davinci", "-search"]   // these don't take chat requests
        var seen = Set<String>(), out: [(Int, AIModel)] = []
        for m in all {
            guard var id = m["id"] as? String else { continue }
            if id.hasPrefix("models/") { id.removeFirst(7) }
            let low = id.lowercased(), shape = m["architecture"] as? Object, can = m["capabilities"] as? Object
            if let o = shape?["output_modalities"] as? [String], !o.contains("text") { continue }
            if can?["completion_chat"] as? Bool == false || low.hasSuffix(":batch") { continue }
            if self != .other, self != .ollama, never.contains(where: low.contains) { continue }
            if self == .openai, openai.contains(where: low.contains) || low.range(of: #"-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil { continue }
            guard seen.insert(id).inserted else { continue }
            let sees = (shape?["input_modalities"] as? [String])?.contains("image") ?? can?["vision"] as? Bool
            out.append((m["created"] as? Int ?? 0, AIModel(id: id, name: m["display_name"] as? String ?? m["name"] as? String ?? id, sees: sees)))
        }
        return out.enumerated().sorted { $0.element.0 != $1.element.0 ? $0.element.0 > $1.element.0 : $0.offset < $1.offset }.map(\.element.1)
    }
}
