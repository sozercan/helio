import Foundation
import Testing
import Zip
@testable import HelioKit

struct ThemeImportTests {
  private let folder = FileManager.default.temporaryDirectory.appending(path: "ThemeImportTests-\(UUID().uuidString)")

  private func install(_ id: String?, name: String = "Example", image: String? = nil, into settings: inout ThemesDefSettings) throws {
    let contents = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    var json: [String: Any] = ["metadata": ["name": name]]
    json["id"] = id
    if let image {
      json["lists"] = ["bg": ["img": ["_0": ["light": "bg.png", "dark": "bg.png"]]]]
      try Data(image.utf8).write(to: contents.appending(path: "bg.png"))
    }
    try JSONSerialization.data(withJSONObject: json).write(to: contents.appending(path: "theme.json"))
    let zip = contents.appendingPathExtension("zip")
    let file = contents.appendingPathExtension("helio")
    let files = try FileManager.default.contentsOfDirectory(at: contents, includingPropertiesForKeys: nil)
    try Zip.zipFiles(paths: files, zipFilePath: zip, password: nil, progress: nil)
    try FileManager.default.moveItem(at: zip, to: file)
    try installTheme(from: file, into: &settings, folder: folder)
    try FileManager.default.removeItem(at: contents)
    try FileManager.default.removeItem(at: file)
  }

  private func image(of theme: HelioTheme) throws -> String {
    guard case let .img(images) = theme.lists.bg else { throw CocoaError(.fileNoSuchFile) }
    let importID = try #require(images.light.importID)
    #expect(theme.id == .imported(importID))
    #expect(images.dark == images.light)
    #expect(images.light.url.path.hasSuffix("Helio/Themes/\(importID.uuidString)/bg.png"))
    return try String(contentsOf: folder.appending(path: importID.uuidString).appending(path: images.light.name), encoding: .utf8)
  }

  private func stored(_ settings: ThemesDefSettings) throws -> ThemesDefSettings {
    try JSONDecoder().decode(ThemesDefSettings.self, from: JSONEncoder().encode(settings))
  }

  private func legacy(_ json: String) throws -> ThemesDefSettings {
    try JSONDecoder().decode(ThemesDefSettings.self, from: Data(json.utf8))
  }

  @Test(arguments: ["../evil.txt", "..\\evil.txt", "a/../../b.t"])
  func anArchiveThatWritesOutsideItsFolderIsRefused(entry: String) throws {
    let manager = FileManager.default
    let contents = manager.temporaryDirectory.appending(path: UUID().uuidString)
    try manager.createDirectory(at: contents, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: contents) }
    let source = contents.appending(path: "placeholder")
    try Data("evil".utf8).write(to: source)
    let zip = contents.appending(path: "theme.zip")
    try Zip.zipFiles(paths: [source], zipFilePath: zip, password: nil, progress: nil)
    var archive = try Data(contentsOf: zip)
    #expect(!zipEscapesItsFolder(archive))
    while let name = archive.range(of: Data("placeholder".utf8)) {
      archive.replaceSubrange(name, with: Data(entry.utf8))
    }
    try archive.write(to: zip)
    var settings = ThemesDefSettings()
    #expect(throws: CocoaError(.fileReadCorruptFile)) { try installTheme(from: zip, into: &settings, folder: folder) }
    #expect(settings.themesPresets.isEmpty)
  }

  @Test(arguments: ["default", "sepia"])
  func aThemeWithABuiltInIDStaysAndCanBeSelected(fileID: String) throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    var settings = ThemesDefSettings()
    try install(fileID, into: &settings)
    let theme = try #require(settings.themesPresets.first)
    #expect(HelioTheme.selected(in: settings, dark: .dim) == defaultTheme)
    settings.selection = theme.id
    let reloaded = try stored(settings)
    #expect(reloaded == settings)
    #expect(HelioTheme.selected(in: reloaded, dark: .dim).metadata.name == "Example")
    #expect(!AppearanceDefSettings().showsDarkBackground(themeID: theme.id))
  }

  @Test func importingAnEditedThemeReplacesTheEarlierOne() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    var settings = ThemesDefSettings()
    try install("one", name: "Before", image: "before", into: &settings)
    try install("two", into: &settings)
    settings.selection = settings.themesPresets[0].id
    try install("one", name: "After", image: "after", into: &settings)
    #expect(settings.themesPresets.map(\.metadata.name) == ["After", "Example"])
    let selected = HelioTheme.selected(in: settings, dark: .dim)
    #expect(selected.metadata.name == "After")
    #expect(try image(of: selected) == "after")
  }

  @Test func themesWithoutAFileIDStaySeparate() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    var settings = ThemesDefSettings()
    try install(nil, into: &settings)
    try install(nil, into: &settings)
    #expect(Set(settings.themesPresets.map(\.id)).count == 2)
  }

  @Test func imagesWithTheSameNameStaySeparate() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    var settings = ThemesDefSettings()
    try install("one", image: "first", into: &settings)
    try install("two", image: "second", into: &settings)
    settings = try stored(settings)
    #expect(try settings.themesPresets.map(image) == ["first", "second"])
  }

  @Test func savedThemesFromBeforeKeepTheirSelectionAndImages() throws {
    let settings = try legacy(#"""
    {"selectedThemeID":"mine","themesPresets":[
      {"id":"mine","metadata":{"name":"First"},"lists":{"bg":{"img":{"_0":{"light":"bg.png","dark":"night.png"}}}}},
      {"id":"mine","metadata":{"name":"Copy"}},
      {"id":"sepia","metadata":{"name":"Same id as a preset"}},
      {"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","metadata":{"name":"UUID"}}
    ]}
    """#)
    #expect(settings.themesPresets.map(\.metadata.name) == ["First", "Copy", "Same id as a preset", "UUID"])
    #expect(Set(settings.themesPresets.map(\.id)).count == 4)
    let selected = HelioTheme.selected(in: settings, dark: .dim)
    #expect(selected.metadata.name == "First")
    guard case let .img(images) = selected.lists.bg else {
      Issue.record("The background image is gone")
      return
    }
    #expect(images.light.url == .documentsDirectory.appending(path: "bg.png"))
    #expect(images.dark.url == .documentsDirectory.appending(path: "night.png"))
    #expect(try stored(settings) == settings)
  }

  @Test func aSavedPresetSelectionStaysThePreset() throws {
    let settings = try legacy(#"{"selectedThemeID":"sepia","themesPresets":[{"id":"sepia","metadata":{"name":"Mine"}}]}"#)
    #expect(settings.selection == .preset("sepia"))
    #expect(try legacy(#"{"selectedThemeID":"trueBlack","themesPresets":[]}"#).selection == .preset(ThemePreset.removedTrueBlackID))
  }
}
