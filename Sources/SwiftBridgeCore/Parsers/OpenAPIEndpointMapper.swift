import Foundation

/// Maps the `paths` section of an OpenAPI dictionary into `Endpoint` IR models.
struct OpenAPIEndpointMapper: Sendable {
    private let propertyTypeMapper: OpenAPIPropertyTypeMapper

    /// Creates an endpoint mapper with the given property type mapper.
    /// - Parameter propertyTypeMapper: Mapper used to resolve parameter, request, and response schemas.
    init(propertyTypeMapper: OpenAPIPropertyTypeMapper = OpenAPIPropertyTypeMapper()) {
        self.propertyTypeMapper = propertyTypeMapper
    }

    /// Parses all paths and HTTP operations into a sorted list of `Endpoint` models.
    func parseEndpoints(from paths: [String: Any]) -> [Endpoint] {
        var endpoints: [Endpoint] = []

        for path in paths.keys.sorted() {
            guard let pathItem = paths[path] as? [String: Any] else { continue }
            let pathParameters = parseParameters(from: pathItem["parameters"] as? [[String: Any]] ?? [])

            for method in HTTPMethod.allCases {
                let methodKey = method.rawValue.lowercased()
                guard let operation = pathItem[methodKey] as? [String: Any] else { continue }

                let operationParameters = parseParameters(from: operation["parameters"] as? [[String: Any]] ?? [])
                let mergedParameters = mergeParameters(pathLevel: pathParameters, operationLevel: operationParameters)

                let operationId = (operation["operationId"] as? String)
                    ?? generateOperationId(method: method, path: path)

                let requestBody = parseRequestBody(from: operation["requestBody"] as? [String: Any])
                let responses = parseResponses(from: operation["responses"] as? [String: Any] ?? [:])

                let endpoint = Endpoint(
                    path: path,
                    method: method,
                    operationId: operationId,
                    summary: operation["summary"] as? String,
                    description: operation["description"] as? String,
                    parameters: mergedParameters,
                    requestBody: requestBody,
                    responses: responses
                )
                endpoints.append(endpoint)
            }
        }

        return endpoints
    }

    // MARK: - Parameters

    /// Parses an OpenAPI `parameters` array into `Parameter` IR models, skipping entries with unknown locations.
    private func parseParameters(from rawParams: [[String: Any]]) -> [Parameter] {
        rawParams.compactMap { paramDict in
            guard let name = paramDict["name"] as? String,
                  let locationRaw = paramDict["in"] as? String,
                  let location = ParameterLocation(rawValue: locationRaw) else {
                return nil
            }

            let schemaDict = paramDict["schema"] as? [String: Any] ?? [:]
            let (propType, _) = propertyTypeMapper.parsePropertyType(from: schemaDict)
            // Path parameters are always required per the OpenAPI specification.
            let isRequired = (paramDict["required"] as? Bool) ?? (location == .path)

            return Parameter(
                name: name,
                location: location,
                type: propType,
                isRequired: isRequired,
                description: paramDict["description"] as? String
            )
        }
    }

    /// Merges path-level and operation-level parameters; operation-level definitions override matching `(name, location)` pairs.
    private func mergeParameters(pathLevel: [Parameter], operationLevel: [Parameter]) -> [Parameter] {
        var merged = pathLevel
        for opParam in operationLevel {
            if let existingIndex = merged.firstIndex(where: { $0.name == opParam.name && $0.location == opParam.location }) {
                merged[existingIndex] = opParam
            } else {
                merged.append(opParam)
            }
        }
        return merged
    }

    // MARK: - Request & Response Bodies

    /// Parses an operation's optional `requestBody` object into a `RequestBody` IR model.
    private func parseRequestBody(from dict: [String: Any]?) -> RequestBody? {
        guard let dict else { return nil }

        let description = dict["description"] as? String
        let isRequired = dict["required"] as? Bool ?? false

        guard let content = dict["content"] as? [String: Any],
              let extracted = extractMediaContent(from: content) else {
            return RequestBody(description: description, isRequired: isRequired)
        }

        return RequestBody(
            description: description,
            contentMediaType: extracted.mediaType,
            schema: extracted.schema,
            isRequired: isRequired
        )
    }

    /// Parses an operation's `responses` dictionary into `Response` IR models sorted by status code.
    private func parseResponses(from dict: [String: Any]) -> [Response] {
        dict.keys.sorted().compactMap { statusCode in
            guard let responseDict = dict[statusCode] as? [String: Any] else { return nil }
            let description = responseDict["description"] as? String
            let schemaType = (responseDict["content"] as? [String: Any])
                .flatMap { extractMediaContent(from: $0)?.schema }

            return Response(statusCode: statusCode, description: description, schema: schemaType)
        }
    }

    /// Selects `application/json` (or the first sorted media type) from a `content` dictionary and resolves its schema.
    private func extractMediaContent(from content: [String: Any]) -> (mediaType: String, schema: PropertyType?)? {
        guard let mediaType = content["application/json"] != nil
            ? "application/json"
            : content.keys.sorted().first else {
            return nil
        }

        let mediaDict = content[mediaType] as? [String: Any]
        let schemaDict = mediaDict?["schema"] as? [String: Any]
        let schemaType = schemaDict.map { propertyTypeMapper.parsePropertyType(from: $0).0 }
        return (mediaType, schemaType)
    }

    // MARK: - Operation ID Generation

    /// Generates a camelCase fallback `operationId` from the HTTP method and path (e.g. `GET /pets/{petId}` → `getPetsByPetId`).
    private func generateOperationId(method: HTTPMethod, path: String) -> String {
        let segments = path
            .split(separator: "/")
            .map { segment -> String in
                let raw = String(segment)
                if raw.hasPrefix("{") && raw.hasSuffix("}") {
                    let inner = String(raw.dropFirst().dropLast())
                    return "By" + capitalizedFirst(inner)
                }
                return capitalizedFirst(raw)
            }
        return method.rawValue.lowercased() + segments.joined()
    }

    /// Uppercases only the first character of `string`, preserving the casing of remaining characters.
    private func capitalizedFirst(_ string: String) -> String {
        guard let first = string.first else { return string }
        return first.uppercased() + string.dropFirst()
    }
}
