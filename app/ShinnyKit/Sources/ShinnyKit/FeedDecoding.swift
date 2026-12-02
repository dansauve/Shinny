import Foundation

public enum FeedDecoding {
    /// A decoder for feed.v1: ISO 8601 timestamps with an offset or Z, with or without seconds
    /// and fractions.
    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            if let date = parseDate(raw) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(raw)"))
        }
        return decoder
    }

    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func decode(_ data: Data) throws -> Feed {
        try decoder().decode(Feed.self, from: data)
    }

    public static func parseDate(_ raw: String) -> Date? {
        for style in styles {
            if let date = try? style.parse(raw) { return date }
        }
        // "2026-12-12T09:00-05:00": the schema allows minutes without seconds.
        if raw.count >= 16, raw[raw.index(raw.startIndex, offsetBy: 16)...].first != ":" {
            let withSeconds = String(raw.prefix(16)) + ":00" + raw.dropFirst(16)
            for style in styles {
                if let date = try? style.parse(withSeconds) { return date }
            }
        }
        return nil
    }

    private static let styles: [Date.ISO8601FormatStyle] = [
        .iso8601,
        Date.ISO8601FormatStyle(includingFractionalSeconds: true),
    ]
}
