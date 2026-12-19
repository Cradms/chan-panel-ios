import Foundation

struct HTTPResponse {
    let data: Data
    let status: Int
    let headers: [String: String]

    var text: String { String(data: data, encoding: .utf8) ?? "" }
}

enum HTTP {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 25
        c.timeoutIntervalForResource = 45
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    static func send(url: String, method: String = "GET", headers: [String: String] = [:],
                     body: Data? = nil) async -> HTTPResponse? {
        guard let u = URL(string: url) else { return nil }
        var req = URLRequest(url: u)
        req.httpMethod = method
        req.setValue("okhttp/4.12.0", forHTTPHeaderField: "User-Agent")
        headers.forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
        req.httpBody = body
        do {
            let (data, resp) = try await session.data(for: req)
            let http = resp as? HTTPURLResponse
            var hs: [String: String] = [:]
            http?.allHeaderFields.forEach { k, v in
                hs[String(describing: k).lowercased()] = String(describing: v)
            }
            return HTTPResponse(data: data, status: http?.statusCode ?? -1, headers: hs)
        } catch {
            return nil
        }
    }

    static func formBody(_ pairs: [(String, String)]) -> Data {
        Data(Crypto.queryString(pairs).utf8)
    }
}
