import CoreData
import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
@Suite(.serialized)
struct PostDraftTests {
  private static func model(_ version: String) throws -> NSManagedObjectModel {
    let contents = URL(filePath: #filePath).deletingLastPathComponent()
      .appending(path: "../../App/Helio/Helio.xcdatamodeld/\(version).xcdatamodel/contents")
    let xml = try String(contentsOf: contents, encoding: .utf8)
    let body = try #require(xml.firstMatch(of: #/<entity name="PostDraft"(?s:(.*?))<\/entity>/#)?.1)
    let entity = NSEntityDescription()
    entity.name = "PostDraft"
    entity.managedObjectClassName = "PostDraft"
    entity.properties = try body.matches(of: #/<attribute (.*)\/>/#).map { match in
      let fields = Dictionary(uniqueKeysWithValues: match.1.matches(of: #/(\w+)="([^"]*)"/#).map { (String($0.1), String($0.2)) })
      let attribute = NSAttributeDescription()
      attribute.name = try #require(fields["name"])
      attribute.isOptional = fields["optional"] == "YES"
      let type = try #require(fields["attributeType"])
      attribute.attributeType = try #require(["String": .stringAttributeType, "Boolean": .booleanAttributeType, "Date": .dateAttributeType, "UUID": .UUIDAttributeType][type])
      attribute.defaultValue = type == "Boolean" ? fields["defaultValueString"] == "YES" : fields["defaultValueString"]
      return attribute
    }
    let model = NSManagedObjectModel()
    model.entities = [entity]
    return model
  }

  private static func newDraft(in context: NSManagedObjectContext) throws -> PostDraft {
    try #require(NSEntityDescription.insertNewObject(forEntityName: "PostDraft", into: context) as? PostDraft)
  }

  @Test func draftsFromTheOlderAppKeepTheirKindAndToggles() throws {
    let before = Defaults[.postDraftOptions]
    defer { Defaults[.postDraftOptions] = before }
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = folder.appending(path: "Helio.sqlite")
    let withOptions = UUID(), withoutOptions = UUID(), deleted = UUID()
    do {
      let old = try PersistenceController(managedObjectModel: Self.model("Helio"), storeURL: store)
      let context = old.container.viewContext
      for id in [withOptions, withoutOptions] {
        let draft = try Self.newDraft(in: context)
        draft.uuid = id
        draft.title = "A title"
        draft.url = "https://example.com"
        draft.flairID = "flair"
        draft.flairText = "Question"
      }
      try context.save()
      for store in old.container.persistentStoreCoordinator.persistentStores {
        try old.container.persistentStoreCoordinator.remove(store)
      }
    }
    let options = #"{"kind":"image","nsfw":true,"spoiler":true,"sendReplies":false}"#
    let saved = try JSONDecoder().decode(PostDraftOptions.self, from: Data(options.utf8))
    Defaults[.postDraftOptions] = [withOptions.uuidString: saved, deleted.uuidString: saved]

    let current = try PersistenceController(managedObjectModel: Self.model("Helio 2"), storeURL: store)
    #expect(current.storeLoadStatus == .persistent)
    let context = current.container.viewContext
    PostDraft.adoptSavedOptions(in: context)
    context.reset()
    let drafts = try context.fetch(PostDraft.fetchRequest())
    let forms = Dictionary(uniqueKeysWithValues: drafts.map { ($0.uuid, $0.form) })
    let flair = RedditAPI.LinkFlair(id: "flair", text: "Question")
    #expect(forms[withOptions] == PostForm(kind: .image, title: "A title", url: "https://example.com", flair: flair, nsfw: true, spoiler: true, sendReplies: false))
    #expect(forms[withoutOptions] == PostForm(kind: .link, title: "A title", url: "https://example.com", flair: flair))
    #expect(Defaults[.postDraftOptions].keys.sorted() == [deleted.uuidString])
  }

  @Test func aDraftKeepsEverythingInTheForm() throws {
    let context = try PersistenceController(managedObjectModel: Self.model("Helio 2"), storeURL: nil, inMemory: true).container.viewContext
    let form = PostForm(kind: .link, title: "A title", text: "unsent text", url: "https://example.com", flair: .init(id: "flair", text: nil), nsfw: true, spoiler: false, sendReplies: false)
    let draft = try Self.newDraft(in: context)
    draft.form = form
    try context.save()
    context.refresh(draft, mergeChanges: false)
    #expect(draft.form == form)
    draft.form = PostForm(title: "Another")
    #expect(draft.form == PostForm(title: "Another"))
  }
}
