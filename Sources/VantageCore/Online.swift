import Foundation

/// What is sent to and comes back from OpenRouter, for questions too hard for the model on this Mac.
public enum OnlineChat {
    // shortcut: one fixed free model; choose from OpenRouter's list if it disappears.
    static let model = "z-ai/glm-5.3:free"

    public static func body(manner: String, talk: [(asked: String, answered: String)], question: String) -> Data {
        let past = talk.flatMap { [["role": "user", "content": $0.asked], ["role": "assistant", "content": $0.answered]] }
        return try! JSONSerialization.data(withJSONObject: [
            "model": model, "stream": true, "max_tokens": 1500,
            "messages": [["role": "system", "content": manner]] + past + [["role": "user", "content": question]],
            "reasoning": ["effort": "low", "exclude": true], // this model cannot answer without thinking, and thinking is silence; it also counts towards the tokens
            "provider": ["zdr": true, "data_collection": "deny"], // only hosts that keep nothing; otherwise the request fails
        ] as [String: Any])
    }

    public enum Piece: Equatable { case text(String), failed, nothing }
    /// One line of the streamed answer.
    public static func piece(_ line: String) -> Piece {
        guard line.hasPrefix("data: "), let json = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8)) as? [String: Any] else { return .nothing } // keep-alives and [DONE]
        if json["error"] != nil { return .failed }
        let delta = (json["choices"] as? [[String: Any]])?.first?["delta"] as? [String: Any]
        return (delta?["content"] as? String).flatMap { $0.isEmpty ? nil : .text($0) } ?? .nothing
    }

    /// What the user can do about a refused request.
    public static func problem(_ status: Int) -> String {
        switch status {
        case 401, 403: "OpenRouter did not accept this key."
        case 402: "Your OpenRouter balance is below zero, which blocks free models too."
        case 404: "OpenRouter has no free model that keeps your questions private right now."
        case 429: "The free questions are used up for now. The model on this Mac answers meanwhile."
        default: "OpenRouter is not answering right now (\(status))."
        }
    }

    /// Free questions left today, from OpenRouter's description of a key.
    public static func left(_ data: Data) -> Int? {
        let key = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [String: Any]
        return (key?["free_model_daily_requests"] as? [String: Any])?["remaining"] as? Int
    }
}
