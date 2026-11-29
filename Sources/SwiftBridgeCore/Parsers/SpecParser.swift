import Foundation

/// A parser capable of deserializing raw OpenAPI 3.x specification data into an `APISpec` IR tree.
public protocol SpecParser: Sendable {
    /// Parses raw specification data into an `APISpec` Intermediate Representation.
    /// - Parameter data: Raw specification bytes (e.g., JSON or YAML).
    /// - Returns: A parsed `APISpec` instance.
    /// - Throws: `SpecParsingError` if the specification is malformed, unsupported, or missing required fields.
    func parse(data: Data) throws -> APISpec
}
