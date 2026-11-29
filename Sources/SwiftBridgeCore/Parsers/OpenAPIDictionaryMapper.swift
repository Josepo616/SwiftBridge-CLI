import Foundation

/// Maps a deserialized OpenAPI 3.x `[String: Any]` dictionary into an `APISpec` Intermediate Representation.
///
/// Designed to be shared across format-specific parsers (e.g. JSON via `JSONSerialization`
/// and YAML via `Yams`).
struct OpenAPIDictionaryMapper: Sendable {
    private let schemaMapper: OpenAPISchemaMapper
    private let endpointMapper: OpenAPIEndpointMapper

    /// Creates a dictionary mapper with the given schema and endpoint mappers.
    /// - Parameters:
    ///   - schemaMapper: Mapper responsible for `components.schemas`.
    ///   - endpointMapper: Mapper responsible for `paths` and HTTP operations.
    init(
        schemaMapper: OpenAPISchemaMapper = OpenAPISchemaMapper(),
        endpointMapper: OpenAPIEndpointMapper = OpenAPIEndpointMapper()
    ) {
        self.schemaMapper = schemaMapper
        self.endpointMapper = endpointMapper
    }

    /// Maps a root OpenAPI dictionary to an `APISpec` IR model.
    /// - Parameter root: The top-level OpenAPI dictionary.
    /// - Returns: A populated `APISpec`.
    /// - Throws: `SpecParsingError` on validation or structural errors.
    func map(_ root: [String: Any]) throws -> APISpec {
        _ = try validateOpenAPIVersion(in: root)

        let info = try requiredValue(
            from: root,
            key: "info",
            path: "#/",
            as: [String: Any].self
        )

        let title = try requiredValue(
            from: info,
            key: "title",
            path: "#/info",
            as: String.self
        )

        let version = try requiredValue(
            from: info,
            key: "version",
            path: "#/info",
            as: String.self
        )

        let description = info["description"] as? String

        let paths = try requiredValue(
            from: root,
            key: "paths",
            path: "#/",
            as: [String: Any].self
        )

        let serverURL = parseServerURL(from: root)
        let schemas = schemaMapper.parseSchemas(from: root)
        let endpoints = endpointMapper.parseEndpoints(from: paths)

        return APISpec(
            title: title,
            version: version,
            description: description,
            serverURL: serverURL,
            endpoints: endpoints,
            schemas: schemas
        )
    }

    // MARK: - Validation

    /// Validates that the specification declares an OpenAPI `3.x` version.
    ///
    /// Rejects legacy Swagger `2.x` documents and unsupported major versions with
    /// `SpecParsingError.unsupportedVersion`, or throws `SpecParsingError.missingRequiredField`
    /// if no version key is present.
    private func validateOpenAPIVersion(in root: [String: Any]) throws -> String {
        if let openAPIVersion = root["openapi"] as? String {
            guard openAPIVersion.hasPrefix("3.") else {
                throw SpecParsingError.unsupportedVersion(openAPIVersion)
            }
            return openAPIVersion
        }

        if let swaggerVersion = root["swagger"] as? String {
            throw SpecParsingError.unsupportedVersion(swaggerVersion)
        }

        throw SpecParsingError.missingRequiredField(field: "openapi", path: "#/")
    }

    /// Extracts a required, non-empty value of type `T` from a dictionary.
    /// - Parameters:
    ///   - dictionary: Source dictionary to read from.
    ///   - key: Expected key name.
    ///   - path: JSON-pointer-style path used for error diagnostics.
    ///   - type: Expected value type.
    /// - Returns: The extracted value cast to `T`.
    /// - Throws: `SpecParsingError.missingRequiredField` if the key is absent, has the wrong type, or is an empty string.
    private func requiredValue<T>(
        from dictionary: [String: Any],
        key: String,
        path: String,
        as type: T.Type
    ) throws -> T {
        guard let value = dictionary[key] as? T else {
            throw SpecParsingError.missingRequiredField(
                field: key,
                path: path
            )
        }

        if let string = value as? String, string.isEmpty {
            throw SpecParsingError.missingRequiredField(
                field: key,
                path: path
            )
        }

        return value
    }

    // MARK: - Servers

    /// Extracts the primary server URL from the first entry in `servers`, if present.
    private func parseServerURL(from root: [String: Any]) -> URL? {
        guard let servers = root["servers"] as? [[String: Any]],
              let firstURLString = servers.first?["url"] as? String else {
            return nil
        }
        return URL(string: firstURLString)
    }
}
