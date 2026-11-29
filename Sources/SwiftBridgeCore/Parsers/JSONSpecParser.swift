import Foundation

/// Parses OpenAPI 3.x specifications formatted as JSON into an `APISpec` Intermediate Representation.
public struct JSONSpecParser: SpecParser, Sendable {
    private let mapper: OpenAPIDictionaryMapper

    /// Initializes a new `JSONSpecParser`.
    public init() {
        self.mapper = OpenAPIDictionaryMapper()
    }

    /// Parses raw JSON data representing an OpenAPI 3.x specification into an `APISpec`.
    /// - Parameter data: UTF-8 encoded JSON data.
    /// - Returns: A parsed `APISpec` IR tree.
    /// - Throws: `SpecParsingError.invalidStructure` if the data is not valid JSON or not a JSON object,
    ///           or other `SpecParsingError` cases for unsupported versions or missing required fields.
    public func parse(data: Data) throws -> APISpec {
        let jsonObject: Any
        do {
            jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw SpecParsingError.invalidStructure("Invalid JSON: \(error.localizedDescription)")
        }

        guard let root = jsonObject as? [String: Any] else {
            throw SpecParsingError.invalidStructure("Top-level OpenAPI document must be a JSON object.")
        }

        return try mapper.map(root)
    }
}
