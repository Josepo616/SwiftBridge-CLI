import Foundation

/// Maps the `components.schemas` section of an OpenAPI dictionary into `Schema` IR models.
struct OpenAPISchemaMapper: Sendable {
    private let propertyTypeMapper: OpenAPIPropertyTypeMapper

    /// Creates a schema mapper with the given property type mapper.
    /// - Parameter propertyTypeMapper: Mapper used to resolve individual property types.
    init(propertyTypeMapper: OpenAPIPropertyTypeMapper = OpenAPIPropertyTypeMapper()) {
        self.propertyTypeMapper = propertyTypeMapper
    }

    /// Parses all schemas defined under `components.schemas`.
    func parseSchemas(from root: [String: Any]) -> [String: Schema] {
        guard let components = root["components"] as? [String: Any],
              let rawSchemas = components["schemas"] as? [String: Any] else {
            return [:]
        }

        var result: [String: Schema] = [:]
        for (name, value) in rawSchemas {
            guard let schemaDict = value as? [String: Any] else { continue }
            result[name] = parseSchema(name: name, dict: schemaDict)
        }
        return result
    }

    // MARK: - Helpers

    /// Parses a single named schema dictionary into a `Schema` IR model with deterministically sorted properties.
    private func parseSchema(name: String, dict: [String: Any]) -> Schema {
        let description = dict["description"] as? String
        let requiredList = dict["required"] as? [String] ?? []
        let requiredSet = Set(requiredList)

        let schemaType = resolveSchemaType(from: dict)
        var properties: [Property] = []

        if let rawProperties = dict["properties"] as? [String: Any] {
            for propName in rawProperties.keys.sorted() {
                guard let propDict = rawProperties[propName] as? [String: Any] else { continue }
                let (propType, isNullableFromType) = propertyTypeMapper.parsePropertyType(from: propDict)
                // Explicit `nullable: true` (OpenAPI 3.0) takes precedence over type-array nullability (OpenAPI 3.1).
                let isNullable = (propDict["nullable"] as? Bool) ?? isNullableFromType
                let property = Property(
                    name: propName,
                    type: propType,
                    description: propDict["description"] as? String,
                    isRequired: requiredSet.contains(propName),
                    isNullable: isNullable
                )
                properties.append(property)
            }
        }

        return Schema(
            name: name,
            description: description,
            type: schemaType,
            properties: properties,
            requiredProperties: requiredSet
        )
    }

    /// Determines the high-level `SchemaType` category, treating `allOf`/`oneOf`/`anyOf` as `.composition`.
    private func resolveSchemaType(from dict: [String: Any]) -> SchemaType {
        if dict["allOf"] != nil || dict["oneOf"] != nil || dict["anyOf"] != nil {
            return .composition
        }
        guard let rawType = propertyTypeMapper.extractPrimaryTypeString(from: dict) else {
            return .object
        }
        return SchemaType(rawValue: rawType) ?? .object
    }
}
