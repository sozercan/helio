import CoreData
import Foundation
import Testing
@testable import HelioKit

func helioModel(_ version: String = "Helio 3", entity name: String) throws -> NSManagedObjectModel {
  let contents = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../../App/Helio/Helio.xcdatamodeld/\(version).xcdatamodel/contents")
  let xml = try String(contentsOf: contents, encoding: .utf8)
  let body = try #require(xml.firstMatch(of: Regex("<entity name=\"\(name)\"(?s:(.*?))</entity>"))?.output[1].substring)
  let entity = NSEntityDescription()
  entity.name = name
  entity.managedObjectClassName = name
  entity.versionHashModifier = body.firstMatch(of: #/versionHashModifier="([^"]+)"/#).map { String($0.1) }
  entity.properties = try body.matches(of: #/<attribute (.*)\/>/#).map { match in
    let fields = Dictionary(uniqueKeysWithValues: match.1.matches(of: #/(\w+)="([^"]*)"/#).map { (String($0.1), String($0.2)) })
    let attribute = NSAttributeDescription()
    attribute.name = try #require(fields["name"])
    attribute.isOptional = fields["optional"] == "YES"
    let type = try #require(fields["attributeType"])
    attribute.attributeType = try #require(["String": .stringAttributeType, "Boolean": .booleanAttributeType, "Date": .dateAttributeType, "UUID": .UUIDAttributeType, "Integer 32": .integer32AttributeType][type])
    attribute.defaultValue = switch type {
    case "Boolean": fields["defaultValueString"].map { $0 == "YES" }
    case "Integer 32": fields["defaultValueString"].flatMap { Int($0) }
    default: fields["defaultValueString"]
    }
    return attribute
  }
  entity.indexes = try body.matches(of: #/<fetchIndex name="([^"]+)">\s*<fetchIndexElement property="([^"]+)" type="Binary"/#).map { match in
    let property = try #require(entity.propertiesByName[String(match.2)])
    let element = NSFetchIndexElementDescription(property: property, collationType: .binary)
    return NSFetchIndexDescription(name: String(match.1), elements: [element])
  }
  let model = NSManagedObjectModel()
  model.entities = [entity]
  return model
}
