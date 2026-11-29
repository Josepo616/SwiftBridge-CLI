import Foundation

/// Maps OpenAPI schema/property dictionaries to `PropertyType` IR values.
struct OpenAPIPropertyTypeMapper: Sendable {
    /// Parses a `PropertyType` from a schema/property dictionary, also returning whether `"null"`
    /// was specified in an OpenAPI 3.1 type array.
    func parsePropertyType(from dict: [String: Any]) -> (PropertyType, isNullable: Bool) {
        if let ref = dict["$ref"] as? String {
            return (.reference(extractRefName(from: ref)), false)
        }

        if let enumValues = dict["enum"] as? [String] {
            return (.enumeration(enumValues), false)
        }

        let (typeString, isNullableFromArray) = extractTypeAndNullability(from: dict)
        let format = dict["format"] as? String

        let propertyType: PropertyType
        switch typeString {
        case "string":
            propertyType = mapStringType(format: format)
        case "integer":
            propertyType = mapIntegerType(format: format)
        case "number":
            propertyType = mapNumberType(format: format)
        case "boolean":
            propertyType = .boolean
        case "array":
            if let items = dict["items"] as? [String: Any] {
                let (elementType, _) = parsePropertyType(from: items)
                propertyType = .array(elementType: elementType)
            } else {
                propertyType = .array(elementType: .untyped)
            }
        case "object":
            propertyType = .object(name: nil)
        default:
            propertyType = .untyped
        }

        return (propertyType, isNullableFromArray)
    }

    /// Extracts the primary non-null type string from a schema dictionary.
    func extractPrimaryTypeString(from dict: [String: Any]) -> String? {
        extractTypeAndNullability(from: dict).type
    }

    // MARK: - Type & Format Helpers

    /// Normalizes both OpenAPI 3.0 (`"type": "string"`) and OpenAPI 3.1 (`"type": ["string", "null"]`)
    /// representations into a primary type string and a nullability flag.
    private func extractTypeAndNullability(from dict: [String: Any]) -> (type: String?, isNullable: Bool) {
        if let single = dict["type"] as? String {
            return (single, false)
        }
        if let array = dict["type"] as? [String] {
            let hasNull = array.contains("null")
            let nonNull = array.first { $0 != "null" }
            return (nonNull, hasNull)
        }
        return (nil, false)
    }

    /// Maps OpenAPI `"string"` formats (`date`, `date-time`, `uri`) to `PropertyType`.
    private func mapStringType(format: String?) -> PropertyType {
        switch format {
        case "date", "date-time":
            return .date
        case "uri":
            return .url
        default:
            return .string
        }
    }

    /// Maps OpenAPI `"integer"` formats (`int32`, `int64`) to `PropertyType`.
    private func mapIntegerType(format: String?) -> PropertyType {
        switch format {
        case "int32":
            return .integer(format: .int32)
        case "int64":
            return .integer(format: .int64)
        default:
            return .integer(format: nil)
        }
    }

    /// Maps OpenAPI `"number"` formats (`float`, `double`) to `PropertyType`.
    private func mapNumberType(format: String?) -> PropertyType {
        switch format {
        case "float":
            return .number(format: .float)
        case "double":
            return .number(format: .double)
        default:
            return .number(format: nil)
        }
    }

    /// Extracts the referenced schema name from a local JSON pointer (e.g. `#/components/schemas/Pet` → `Pet`).
    private func extractRefName(from ref: String) -> String {
        ref.split(separator: "/").last.map(String.init) ?? ref
    }
}
