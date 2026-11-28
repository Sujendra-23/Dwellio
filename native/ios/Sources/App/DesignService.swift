import Foundation

struct DesignService {
  let settings: ServiceSettings
  let session: URLSession
  init(_ s: ServiceSettings) {
    settings = s
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 35
    c.urlCache = nil
    c.httpShouldSetCookies = false
    session = URLSession(configuration: c, delegate: NoRedirects(), delegateQueue: nil)
  }
  func request(_ path: String) -> URLRequest {
    var r = URLRequest(url: URL(string: settings.url + path)!)
    r.setValue("Bearer \(settings.token)", forHTTPHeaderField: "Authorization")
    return r
  }
  func call(_ r: URLRequest) async throws -> Data {
    let (data, response) = try await session.data(for: r)
    guard let http = response as? HTTPURLResponse else {
      throw DwellioError.invalid("Unreadable service response.")
    }
    try check(
      (200..<300).contains(http.statusCode),
      http.statusCode == 401
        ? "Check the service access code."
        : "The service could not complete the request (\(http.statusCode)).")
    try check(data.count <= 16 * 1024 * 1024, "The service response is too large.")
    return data
  }
  func json(_ r: URLRequest) async throws -> [String: Any] {
    let d = try await call(r)
    guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any] else {
      throw DwellioError.invalid("Unreadable service response.")
    }
    return j
  }
  func checkConnection() async throws -> String {
    let j = try await json(request("/api/session"))
    return (j["aiConfigured"] as? Bool) == true
      ? "Connected. Photos are sent only when you request an AI preview."
      : "Connected. Add the OpenAI key on the server to enable previews."
  }
  func submit(_ pending: Pending, _ repo: Repository) async throws -> String {
    let boundary = "Dwellio-\(uid())"
    var body = Data()
    func append(_ s: String) { body.append(Data(s.utf8)) }
    let payload: [String: Any] = [
      "projectId": pending.projectId,
      "version": try JSONSerialization.jsonObject(with: JSONEncoder().encode(pending.version)),
    ]
    for (name, value) in [
      (
        "payload",
        String(data: try JSONSerialization.data(withJSONObject: payload), encoding: .utf8)!
      ), ("idempotencyKey", pending.version.id),
    ] {
      append(
        "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
    }
    append(
      "--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"room.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n"
    )
    body.append(try Data(contentsOf: repo.image(pending.version.spec.photo!)))
    append("\r\n--\(boundary)--\r\n")
    var r = request("/api/generate")
    r.httpMethod = "POST"
    r.httpBody = body
    r.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
    let j = try await json(r)
    guard let id = j["id"] as? String, UUID(uuidString: id) != nil else {
      throw DwellioError.invalid("Invalid preview ID.")
    }
    return id
  }
  func poll(_ id: String) async throws -> String {
    let j = try await json(request("/api/generate/\(id)"))
    return j["status"] as? String ?? "UNKNOWN"
  }
  func download(_ id: String) async throws -> Data {
    try await call(request("/api/generate/\(id)/image"))
  }
  func recommendations(_ country: String, _ postal: String) async throws -> RecommendationResult {
    var url = URLComponents(string: settings.url + "/api/recommendations")!
    url.queryItems = [
      URLQueryItem(name: "country", value: country), URLQueryItem(name: "postal", value: postal),
    ]
    let value = try JSONDecoder().decode(
      RecommendationResult.self, from: await call(URLRequest(url: url.url!)))
    try check(
      value.country == country && value.postalCode == postal && value.items.count <= 100
        && Set(value.items.map(\.productId)).count == value.items.count,
      "Invalid regional recommendations.")
    return value
  }
  func offers(_ p: Product, _ postal: String) async throws -> [Offer] {
    guard !settings.url.isEmpty else { return [] }
    var c = URLComponents(string: settings.url + "/api/offers/\(p.id)")!
    c.queryItems = [
      URLQueryItem(name: "country", value: p.country), URLQueryItem(name: "postal", value: postal),
    ]
    let j = try await json(URLRequest(url: c.url!))
    try check(j["productKey"] as? String == p.key, "The service returned a different product.")
    return try JSONDecoder().decode(
      [Offer].self, from: JSONSerialization.data(withJSONObject: j["offers"] ?? []))
  }
}
final class NoRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
