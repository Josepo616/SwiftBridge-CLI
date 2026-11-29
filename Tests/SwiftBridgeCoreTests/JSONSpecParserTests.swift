import Foundation
import Testing
@testable import SwiftBridgeCore

@Suite("JSONSpecParser Tests")
struct JSONSpecParserTests {
    private let parser = JSONSpecParser()

    private final class BundleToken {}

    private func fixtureURL(named name: String, withExtension ext: String) throws -> URL {
        #if SWIFT_PACKAGE
        return try #require(
            Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures")
        )
        #else
        let bundle = Bundle(for: BundleToken.self)
        let url = bundle.url(forResource: name, withExtension: ext, subdirectory: "Fixtures")
            ?? bundle.url(forResource: name, withExtension: ext)
        return try #require(url)
        #endif
    }

    @Test("Parses valid OpenAPI 3.0 JSON fixture into complete APISpec IR")
    func testParsePetstoreFixture() throws {
        let fixtureURL = try fixtureURL(named: "petstore-minimal", withExtension: "json")
        let data = try Data(contentsOf: fixtureURL)

        let spec = try parser.parse(data: data)

        #expect(spec.title == "Petstore API")
        #expect(spec.version == "1.2.0")
        #expect(spec.description == "A sample petstore OpenAPI 3.0 specification.")
        #expect(spec.serverURL == URL(string: "https://api.petstore.example.com/v1"))

        // Schemas
        #expect(spec.schemas.count == 2)
        let petSchema = try #require(spec.schemas["Pet"])
        #expect(petSchema.type == .object)
        #expect(petSchema.description == "A pet in the store")
        #expect(petSchema.requiredProperties == Set(["id", "name", "status"]))

        let propByName = Dictionary(uniqueKeysWithValues: petSchema.properties.map { ($0.name, $0) })
        #expect(propByName["id"]?.type == .integer(format: .int64))
        #expect(propByName["id"]?.isRequired == true)
        #expect(propByName["name"]?.type == .string)
        #expect(propByName["status"]?.type == .enumeration(["available", "pending", "sold"]))
        #expect(propByName["createdAt"]?.type == .date)
        #expect(propByName["photoUrl"]?.type == .url)
        #expect(propByName["photoUrl"]?.isNullable == true)
        #expect(propByName["weight"]?.type == .number(format: .float))
        #expect(propByName["isVaccinated"]?.type == .boolean)
        #expect(propByName["tags"]?.type == .array(elementType: .string))
        #expect(propByName["tags"]?.isRequired == false)

        // Endpoints
        #expect(spec.endpoints.count == 3)

        let listPets = try #require(spec.endpoints.first { $0.operationId == "listPets" })
        #expect(listPets.path == "/pets")
        #expect(listPets.method == .get)
        #expect(listPets.parameters.count == 1)
        #expect(listPets.parameters[0].name == "limit")
        #expect(listPets.parameters[0].location == .query)
        #expect(listPets.parameters[0].type == .integer(format: .int32))
        #expect(listPets.parameters[0].isRequired == false)
        #expect(listPets.responses.first?.statusCode == "200")
        #expect(listPets.responses.first?.schema == .array(elementType: .reference("Pet")))

        let createPet = try #require(spec.endpoints.first { $0.path == "/pets" && $0.method == .post })
        #expect(createPet.operationId == "postPets")
        #expect(createPet.requestBody?.isRequired == true)
        #expect(createPet.requestBody?.contentMediaType == "application/json")
        #expect(createPet.requestBody?.schema == .reference("NewPet"))
        #expect(createPet.responses.first?.statusCode == "201")
        #expect(createPet.responses.first?.schema == .reference("Pet"))

        let showPet = try #require(spec.endpoints.first { $0.operationId == "showPetById" })
        #expect(showPet.path == "/pets/{petId}")
        #expect(showPet.parameters.count == 1)
        #expect(showPet.parameters[0].name == "petId")
        #expect(showPet.parameters[0].location == .path)
        #expect(showPet.parameters[0].isRequired == true)
        #expect(showPet.parameters[0].type == .integer(format: .int64))
        #expect(showPet.responses.map(\.statusCode) == ["200", "404"])
        #expect(showPet.responses.last?.schema == nil)
    }

    @Test("Throws invalidStructure on malformed JSON or non-object root")
    func testInvalidJSONStructure() {
        let badJSON = Data("{ not valid json".utf8)
        #expect(throws: SpecParsingError.self) {
            try parser.parse(data: badJSON)
        }

        let arrayRoot = Data("[1, 2, 3]".utf8)
        #expect(throws: SpecParsingError.invalidStructure("Top-level OpenAPI document must be a JSON object.")) {
            try parser.parse(data: arrayRoot)
        }
    }

    @Test("Throws unsupportedVersion for Swagger 2.0 and non-3.x OpenAPI versions")
    func testUnsupportedVersions() {
        let swagger2 = Data(#"{"swagger":"2.0","info":{"title":"Legacy","version":"1.0"},"paths":{}}"#.utf8)
        #expect(throws: SpecParsingError.unsupportedVersion("2.0")) {
            try parser.parse(data: swagger2)
        }

        let openAPI4 = Data(#"{"openapi":"4.0.0","info":{"title":"Future","version":"1.0"},"paths":{}}"#.utf8)
        #expect(throws: SpecParsingError.unsupportedVersion("4.0.0")) {
            try parser.parse(data: openAPI4)
        }
    }

    @Test("Throws missingRequiredField when openapi, info, title, version, or paths are missing")
    func testMissingRequiredFields() {
        let missingOpenAPI = Data(#"{"info":{"title":"A","version":"1.0"},"paths":{}}"#.utf8)
        #expect(throws: SpecParsingError.missingRequiredField(field: "openapi", path: "#/")) {
            try parser.parse(data: missingOpenAPI)
        }

        let missingInfo = Data(#"{"openapi":"3.0.3","paths":{}}"#.utf8)
        #expect(throws: SpecParsingError.missingRequiredField(field: "info", path: "#/")) {
            try parser.parse(data: missingInfo)
        }

        let missingTitle = Data(#"{"openapi":"3.0.3","info":{"version":"1.0"},"paths":{}}"#.utf8)
        #expect(throws: SpecParsingError.missingRequiredField(field: "title", path: "#/info")) {
            try parser.parse(data: missingTitle)
        }

        let missingVersion = Data(#"{"openapi":"3.0.3","info":{"title":"A"},"paths":{}}"#.utf8)
        #expect(throws: SpecParsingError.missingRequiredField(field: "version", path: "#/info")) {
            try parser.parse(data: missingVersion)
        }

        let missingPaths = Data(#"{"openapi":"3.0.3","info":{"title":"A","version":"1.0"}}"#.utf8)
        #expect(throws: SpecParsingError.missingRequiredField(field: "paths", path: "#/")) {
            try parser.parse(data: missingPaths)
        }
    }

    @Test("Handles OpenAPI 3.1 nullable type arrays and missing servers gracefully")
    func testOpenAPI31NullableAndMinimalSpec() throws {
        let json = """
        {
          "openapi": "3.1.0",
          "info": { "title": "Minimal", "version": "0.1.0" },
          "paths": {},
          "components": {
            "schemas": {
              "Item": {
                "type": "object",
                "properties": {
                  "label": { "type": ["string", "null"] },
                  "ratio": { "type": "number", "format": "double" },
                  "meta": {}
                }
              }
            }
          }
        }
        """

        let spec = try parser.parse(data: Data(json.utf8))
        #expect(spec.serverURL == nil)
        #expect(spec.endpoints.isEmpty)

        let item = try #require(spec.schemas["Item"])
        let propByName = Dictionary(uniqueKeysWithValues: item.properties.map { ($0.name, $0) })
        #expect(propByName["label"]?.type == .string)
        #expect(propByName["label"]?.isNullable == true)
        #expect(propByName["ratio"]?.type == .number(format: .double))
        #expect(propByName["meta"]?.type == .untyped)
    }

    @Test("JSONSpecParser conforms to Sendable across concurrency boundaries")
    func testSendableParser() async throws {
        let json = Data(#"{"openapi":"3.0.0","info":{"title":"Async","version":"1.0"},"paths":{}}"#.utf8)
        let localParser = JSONSpecParser()

        let title = try await Task {
            try localParser.parse(data: json).title
        }.value

        #expect(title == "Async")
    }
}
