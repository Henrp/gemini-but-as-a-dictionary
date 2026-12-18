import Foundation

struct LookupError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// One popup's conversation with Gemini, over the Interactions API (raw HTTP).
/// Uses stateful mode: Google keeps the history, and each follow-up sends only the new
/// question plus the previous interaction's id.
@MainActor
final class Conversation {
    nonisolated static let model = "gemini-3.5-flash-lite"
    nonisolated static let system =
        "You are a pocket dictionary and explainer. The user highlighted some text on their computer. " +
        "Answer concisely (a few sentences) so it fits in a small popup. Use plain text."

    private var previousID: String?
    private(set) var isEmpty = true

    func send(_ text: String, apiKey: String) async throws -> String {
        let reply = try await Self.request(input: text, previousID: previousID, apiKey: apiKey)
        previousID = reply.id
        isEmpty = false
        return reply.text
    }

    private nonisolated static func request(input: String, previousID: String?, apiKey: String) async throws -> (id: String?, text: String) {
        var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.setValue("2026-05-20", forHTTPHeaderField: "Api-Revision")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "model": model,
            "system_instruction": system,
            "input": input,
            "store": true, // keep history server-side so follow-ups can chain
            "generation_config": ["thinking_level": "minimal"], // near-off thinking, lowest latency
        ]
        if let previousID { body["previous_interaction_id"] = previousID }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        var attempt = 0
        while true {
            attempt += 1
            let data: Data, response: URLResponse
            do {
                (data, response) = try await URLSession.shared.data(for: req)
            } catch {
                if attempt < 3 { try await Task.sleep(nanoseconds: UInt64(attempt) * 1_000_000_000); continue }
                throw LookupError(message: "Network error: \(error.localizedDescription)")
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]

            if status == 200 {
                let steps = json["steps"] as? [[String: Any]] ?? []
                // The answer is the last model_output step; thought steps come before it.
                let output = steps.last { $0["type"] as? String == "model_output" }
                let text = (output?["content"] as? [[String: Any]] ?? [])
                    .filter { $0["type"] as? String == "text" }
                    .compactMap { $0["text"] as? String }
                    .joined()
                if !text.isEmpty { return (json["id"] as? String, text) }
                let reason = (json["errors"] as? [[String: Any]])?.first?["message"] as? String
                throw LookupError(message: reason ?? "No answer came back (status: \(json["status"] as? String ?? "unknown")).")
            }
            if (status == 429 || status >= 500) && attempt < 3 {
                try await Task.sleep(nanoseconds: UInt64(attempt) * 2_000_000_000)
                continue
            }
            let apiMessage = (json["error"] as? [String: Any])?["message"] as? String
            switch status {
            case 401, 403: throw LookupError(message: "Gemini rejected the API key. A brand-new key can take about a minute to work; otherwise set it again from the menu bar icon.")
            case 429: throw LookupError(message: "Free-tier limit reached. Try again later (daily limits reset at midnight Pacific).")
            default: throw LookupError(message: apiMessage ?? "Request failed (HTTP \(status)).")
            }
        }
    }
}
