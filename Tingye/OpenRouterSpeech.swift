import Foundation

enum OpenRouterSpeech {
    static let recommendedModel = "qwen/qwen-audio-3.1-tts-flash"
    private static let base = URL(string: "https://openrouter.ai/api/v1")!
    private static let catalogKey = "voice.openrouter.catalog"
    private static let cacheLifetime: TimeInterval = 3_600
    // Many endpoints omit languages. Limit fallbacks to models whose vendor documents Mandarin support.
    private static let documentedChinese: Set<String> = [
        "assemblyai/assemblyai-tts-1", "assemblyai/assemblyai-tts-1-1",
        "bytedance-seed/seed-tts-3-0",
        "fish-audio/drama-3", "fish-audio/s1", "fish-audio/s2-pro",
        "fish-audio/s2.1-pro", "fish-audio/s2.1-pro-free:free", "fish-audio/s3-pro", "fish-audio/s3-pro:free",
        "google/gemini-2.5-flash-tts", "google/gemini-3.8-flash-tts", "google/gemini-3.8-flash-lite-tts",
        "hexgrad/kokoro-82m", "inworld/inworld-tts-2", "inworld/inworld-tts-2-flash",
        "qwen/qwen3-tts-1.7b", "qwen/qwen-audio-3.0-tts-flash", "qwen/qwen-audio-3.0-tts-plus",
        "qwen/qwen-audio-3.1-tts-flash", "qwen/qwen-audio-3.1-tts-plus", "qwen/qwen-audio-3.1-tts-next",
        "speechify/simba-3.5", "stepfun/stepaudio-3-tts", "x-ai/grok-voice-tts-1.0",
    ]
    private static let preferredVoice: [String: String] = [
        recommendedModel: "longanhuan_v3.1", "qwen/qwen3-tts-1.7b": "vivian",
        "qwen/qwen-audio-3.0-tts-flash": "longanhuan_v3.6",
        "bytedance-seed/seed-tts-3-0": "multi_male_yangguangjieshuonan_v3_uranus_bigtts",
        "hexgrad/kokoro-82m": "zf_xiaoxiao", "stepfun/stepaudio-3-tts": "soft-spoken-gentleman",
    ]

    struct Price: Codable, Equatable, Sendable {
        let input: Double
        let output: Double

        init?(_ row: [String: JSONValue]) {
            func number(_ key: String) -> Double? {
                guard let value = row[key] else { return nil }
                if case .number(let amount) = value { return amount.isFinite && amount >= 0 ? amount : nil }
                guard let amount = value.string.flatMap({ Double($0) }),
                      amount.isFinite, amount >= 0 else { return nil }
                return amount
            }
            guard let input = number("prompt"), let completion = number("completion"),
                  row["request"] == nil || number("request") == 0,
                  row["audio"] == nil || number("audio") == 0,
                  row["audio_output"] == nil || number("audio_output") != nil else { return nil }
            let output = max(completion, number("audio_output") ?? 0)
            // OpenRouter lists a mix of per-character and per-token rates. Keep both
            // published rates below the caps without assuming they're comparable.
            guard input <= 0.00003, output <= 0.00001 else { return nil }
            self.input = input
            self.output = output
        }

        var label: String {
            if input == 0 && output == 0 { return "免费" }
            func rate(_ n: Double) -> String { (n * 1_000_000).formatted(.number.precision(.fractionLength(0...2))) }
            return output == 0 ? "$\(rate(input))/百万输入单位" : "$\(rate(input)) 输入 / $\(rate(output)) 输出，每百万单位"
        }
    }

    struct Route: Codable, Equatable, Sendable {
        let slug: String
        let format: String
        let voices: [String]
    }

    struct Model: Codable, Equatable, Identifiable, Sendable {
        let id: String
        let name: String
        let price: Price
        let routes: [Route]

        var voices: [String] {
            Array(Set(routes.flatMap(\.voices))).sorted()
        }

        var defaultVoice: String {
            let preferred = preferredVoice[id] ?? (id.hasPrefix("google/") ? "Kore" : "")
            if voices.contains(preferred) { return preferred }
            return routes.first?.voices.first ?? ""
        }

        func selectedVoice(_ saved: String) -> String {
            voices.contains(saved) ? saved : defaultVoice
        }
    }

    private struct Catalog: Codable, Sendable {
        let date: Date
        let models: [Model]
    }

    private static var cachedCatalog: Catalog? {
        UserDefaults.standard.data(forKey: catalogKey).flatMap { try? JSONDecoder().decode(Catalog.self, from: $0) }
    }
    static var cachedModels: [Model] { cachedCatalog?.models ?? [] }

    private static func isChineseTag(_ raw: String) -> Bool {
        let code = raw.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first
        return code == "zh" || code == "cmn" || code == "yue"
    }

    static func models(speech: [JSONValue], prices: [JSONValue]) -> [Model] {
        let priceByID = Dictionary(prices.compactMap { row -> (String, Price)? in
            guard let id = row.object?["id"]?.string, let raw = row.object?["pricing"]?.object,
                  let price = Price(raw) else { return nil }
            return (id, price)
        }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        return speech.compactMap { row -> Model? in
            guard let item = row.object, let id = item["id"]?.string, priceByID[id] != nil,
                  id.range(of: #"^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.:-]+$"#, options: .regularExpression) != nil,
                  seen.insert(id).inserted, let price = priceByID[id] else { return nil }
            let routes = (item["endpoints"]?.array ?? []).compactMap { endpoint -> Route? in
                guard let entry = endpoint.object, let slug = entry["provider_slug"]?.string,
                      entry["input_modalities"]?.array?.contains(where: { $0.object?["type"]?.string == "text" }) == true,
                      let output = entry["output_modalities"]?.array?.first(where: { $0.object?["type"]?.string == "speech" })?.object,
                      let params = output["supported_parameters"]?.object else { return nil }
                let languages = output["languages"]?.array?.compactMap(\.string) ?? []
                let advertised = params["voice"]?.object?["values"]?.array?.compactMap(\.string) ?? []
                let chineseVoices = advertised.filter { name in
                    let lower = name.lowercased()
                    return lower.hasPrefix("zf_") || lower.hasPrefix("zm_") || isChineseTag(lower)
                }
                if !languages.isEmpty {
                    guard languages.contains(where: isChineseTag) else { return nil }
                } else {
                    guard !chineseVoices.isEmpty || documentedChinese.contains(id) else { return nil }
                }
                let formats = params["response_format"]?.object?["values"]?.array?.compactMap(\.string) ?? []
                // The player needs a self-describing audio container.
                guard let format = ["mp3", "wav"].first(where: { formats.contains($0) }) else { return nil }
                return Route(slug: slug, format: format, voices: chineseVoices.isEmpty ? advertised : chineseVoices)
            }
            guard !routes.isEmpty else { return nil }
            return Model(id: id, name: item["name"]?.string ?? id, price: price, routes: routes)
        }.sorted { lhs, rhs in
            if (lhs.id == recommendedModel) != (rhs.id == recommendedModel) { return lhs.id == recommendedModel }
            if lhs.price.output != rhs.price.output { return lhs.price.output < rhs.price.output }
            if lhs.price.input != rhs.price.input { return lhs.price.input < rhs.price.input }
            return lhs.id < rhs.id
        }
    }

    private static func json(_ url: URL) async throws -> JSONValue {
        let (data, response) = try await CloudSpeech.send(URLRequest(url: url))
        guard (200..<300).contains(response.statusCode) else { throw CloudSpeech.failure(response) }
        guard let body = try JSONDecoder().decode(JSONValue.self, from: data).object?["data"] else {
            throw ReaderError.message("OpenRouter 未返回语音目录。")
        }
        return body
    }

    private static func fetchModels() async throws -> [Model] {
        let pricesURL: URL? = {
            var components = URLComponents(url: base.appendingPathComponent("models"), resolvingAgainstBaseURL: false)
            components?.queryItems = [URLQueryItem(name: "endpoints", value: "/api/v1/audio/speech")]
            return components?.url
        }()
        guard let pricesURL else { throw ReaderError.message("OpenRouter 价格地址无效。") }
        async let speech = json(base.appendingPathComponent("audio/speech/models"))
        async let pricing = json(pricesURL)
        let (speechBody, priceBody) = try await (speech, pricing)
        guard let speechRows = speechBody.array, let priceRows = priceBody.array else {
            throw ReaderError.message("OpenRouter 语音目录格式无效。")
        }
        return models(speech: speechRows, prices: priceRows)
    }

    static func approvedRoutes(_ endpoints: [JSONValue], model: Model, voice: String) -> [Route] {
        let eligible = Set(endpoints.compactMap { row -> String? in
            guard let endpoint = row.object, let pricing = endpoint["pricing"]?.object,
                  Price(pricing) != nil else { return nil }
            return endpoint["tag"]?.string
        })
        return model.routes.filter { eligible.contains($0.slug) && (voice.isEmpty || $0.voices.contains(voice)) }
    }

    private actor CatalogCache {
        var fetching: Task<[Model], Error>?
        var endpoints: [String: (Date, [JSONValue])] = [:]

        func models(refresh: Bool) async throws -> [Model] {
            if let fetching { return try await fetching.value }
            if !refresh, let saved = cachedCatalog, Date().timeIntervalSince(saved.date) < cacheLifetime { return saved.models }
            let task = Task { try await fetchModels() }
            fetching = task
            defer { fetching = nil }
            let models = try await task.value
            if let data = try? JSONEncoder().encode(Catalog(date: Date(), models: models)) {
                UserDefaults.standard.set(data, forKey: catalogKey)
            }
            if refresh { endpoints.removeAll() }
            return models
        }

        func prices(for model: Model) async throws -> [JSONValue] {
            if let (date, rows) = endpoints[model.id], Date().timeIntervalSince(date) < cacheLifetime { return rows }
            var url = base.appendingPathComponent("models")
            for part in model.id.split(separator: "/") { url.appendPathComponent(String(part)) }
            let data = try await json(url.appendingPathComponent("endpoints"))
            guard let rows = data.object?["endpoints"]?.array else {
                throw ReaderError.message("无法核验 OpenRouter 语音路由价格。")
            }
            endpoints[model.id] = (Date(), rows)
            return rows
        }
    }

    private static let cache = CatalogCache()

    static func catalog(refresh: Bool = false) async throws -> [Model] {
        try await cache.models(refresh: refresh)
    }

    static func request(_ text: String, model: Model, voice: String, routes: [Route], key: String) throws -> URLRequest {
        guard let format = routes.first?.format else {
            throw ReaderError.message("此 OpenRouter 模型和音色暂无符合价格筛选的路由，请刷新模型列表。")
        }
        let slugs = Array(Set(routes.filter { $0.format == format }.map(\.slug))).sorted()
        var body: [String: JSONValue] = [
            "input": .string(text), "model": .string(model.id), "response_format": .string(format),
            "provider": .object(["only": .array(slugs.map(JSONValue.string))]),
        ]
        if !voice.isEmpty { body["voice"] = .string(voice) }
        var request = URLRequest(url: base.appendingPathComponent("audio/speech"))
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Integrity.encoder().encode(body)
        return request
    }

    static func synthesize(_ text: String, model id: String, voice: String, key: String) async throws -> CloudSpeech.Result {
        guard let model = try await catalog().first(where: { $0.id == id }) else {
            throw ReaderError.message("此 OpenRouter 模型不可用或已超出价格筛选，请刷新模型列表。")
        }
        let selected = model.selectedVoice(voice)
        let prices = try await cache.prices(for: model)
        let routes = approvedRoutes(prices, model: model, voice: selected)
        let (data, response) = try await CloudSpeech.send(request(text, model: model, voice: selected, routes: routes, key: key))
        guard (200..<300).contains(response.statusCode) else { throw CloudSpeech.failure(response) }
        let contentType = (response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        guard !data.isEmpty, !contentType.contains("json"), !contentType.hasPrefix("text/") else {
            throw ReaderError.message("OpenRouter 未返回可播放的语音。")
        }
        let wav = contentType.contains("wav") || routes.first?.format == "wav"
        return .init(audio: wav ? try CloudSpeech.normalizedWav(data, providerLabel: "OpenRouter") : data, words: [])
    }
}
