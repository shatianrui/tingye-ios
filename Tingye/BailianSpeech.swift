import Foundation

/// 阿里云百炼 DashScope · Qwen-TTS（使用用户自己的 API Key）。
/// **密钥不随软件分发**：设置页填写后仅存本机钥匙串（VoiceOptions.secretKey("bailian")）。
/// 原生 HTTP：POST /api/v1/services/aigc/multimodal-generation/generation，
/// 响应 output.audio.url 为临时音频地址，二次下载得到 WAV。
enum BailianSpeech {
    static let endpoint = URL(string: "https://dashscope.aliyuncs.com/api/v1/services/aigc/multimodal-generation/generation")!
    static let presetModels = ["qwen3-tts-flash", "qwen-tts", "qwen3-tts-instruct-flash"]
    static let voices: [CloudSpeech.Voice] = [
        .init(value: "Cherry", label: "Cherry · 女 · 标准普通话"),
        .init(value: "Serena", label: "Serena · 女 · 温和"),
        .init(value: "Ethan", label: "Ethan · 男 · 标准普通话"),
        .init(value: "Chelsie", label: "Chelsie · 女"),
        .init(value: "Dylan", label: "Dylan · 男 · 北京话"),
        .init(value: "Jada", label: "Jada · 女 · 吴语"),
        .init(value: "Sunny", label: "Sunny · 女 · 四川话"),
        .init(value: "Rocky", label: "Rocky · 男 · 粤语"),
        .init(value: "Kiki", label: "Kiki · 女 · 粤语"),
        .init(value: "Peter", label: "Peter · 男 · 天津话"),
    ]

    static func makeRequest(text: String, model: String, voice: String, key: String) throws -> URLRequest {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: JSONValue] = [
            "model": .string(model),
            "input": .object(["text": .string(text), "voice": .string(voice), "language_type": .string("Chinese")]),
        ]
        req.httpBody = try Integrity.encoder().encode(body)
        return req
    }

    /// 解析响应中的临时音频地址；失败时带回服务端 message 便于诊断。
    static func audioURL(from data: Data) throws -> URL {
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let audio = (obj?["output"] as? [String: Any])?["audio"] as? [String: Any]
        if let s = audio?["url"] as? String, var comps = URLComponents(string: s),
           comps.scheme == "http" || comps.scheme == "https" {
            // 结果 CDN 可能给 http 签名地址；阿里云 OSS 支持 TLS，统一升级 https。
            comps.scheme = "https"
            if let url = comps.url { return url }
        }
        let msg = obj?["message"] as? String
        throw ReaderError.message(msg ?? "百炼未返回音频地址，请检查模型、音色与额度。")
    }

    static func synthesize(_ text: String, model: String, voice: String, key: String) async throws -> CloudSpeech.Result {
        let req = try makeRequest(text: text, model: model.isEmpty ? presetModels[0] : model, voice: voice, key: key)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw ReaderError.message("百炼响应异常。") }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw ReaderError.message("百炼 API Key 无效或无权限，请在百炼控制台检查。")
            }
            if http.statusCode == 429 {
                throw ReaderError.message("百炼请求过快或额度用尽，请稍后重试。")
            }
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
            throw ReaderError.message("百炼合成失败（\(http.statusCode)）：\(msg ?? "未知错误")")
        }
        let url = try audioURL(from: data)
        let (audio, aresp) = try await URLSession.shared.data(from: url)
        guard let ahttp = aresp as? HTTPURLResponse, (200..<300).contains(ahttp.statusCode), !audio.isEmpty else {
            throw ReaderError.message("音频文件下载失败。")
        }
        return CloudSpeech.Result(audio: audio, words: [])
    }
}
