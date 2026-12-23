import Defaults
import Foundation
import os
import Zip

private let logger = Logger(subsystem: "com.sertacozercan.helio", category: "Themes")

@MainActor
func importTheme(at fileURL: URL) -> Bool {
  let gotAccess = fileURL.startAccessingSecurityScopedResource()
  defer {
    if gotAccess {
      fileURL.stopAccessingSecurityScopedResource()
    }
  }
  do {
    try installTheme(from: fileURL, into: &Defaults[.ThemesDefSettings])
    return true
  } catch {
    logger.error("Couldn't import the theme: \(error.localizedDescription, privacy: .public)")
    return false
  }
}

func installTheme(from file: URL, into settings: inout ThemesDefSettings, folder: URL = ThemeImage.folder) throws {
  let fileManager = FileManager.default
  let workspace = fileManager.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
  defer { try? fileManager.removeItem(at: workspace) }
  let contents = workspace.appending(path: "theme", directoryHint: .isDirectory)
  try fileManager.createDirectory(at: contents, withIntermediateDirectories: true)
  let archive = workspace.appending(path: "theme.zip")
  try fileManager.copyItem(at: file, to: archive)
  guard try !zipEscapesItsFolder(Data(contentsOf: archive)) else { throw CocoaError(.fileReadCorruptFile) }
  try Zip.unzipFile(archive, destination: contents, overwrite: true, password: nil)

  let json = contents.appending(path: "theme.json")
  var theme = try JSONDecoder().decode(HelioTheme.self, from: Data(contentsOf: json))
  let earlier = settings.themesPresets.filter { $0.fileID == theme.fileID }.map(\.id)
  let replaced = earlier.contains(settings.selection) ? settings.selection : earlier.first
  let importID = if case let .imported(id) = replaced {
    id
  } else {
    UUID()
  }

  try fileManager.removeItem(at: json)
  try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
  let images = folder.appending(path: importID.uuidString, directoryHint: .isDirectory)
  if fileManager.fileExists(atPath: images.path) {
    _ = try fileManager.replaceItemAt(images, withItemAt: contents)
  } else {
    try fileManager.moveItem(at: contents, to: images)
  }

  theme.id = .imported(importID)
  theme.postLinks.bg = theme.postLinks.bg.movingImages(to: importID)
  theme.posts.bg = theme.posts.bg.movingImages(to: importID)
  theme.lists.bg = theme.lists.bg.movingImages(to: importID)
  let index = settings.themesPresets.firstIndex { $0.fileID == theme.fileID } ?? settings.themesPresets.endIndex
  settings.themesPresets.removeAll { $0.fileID == theme.fileID }
  settings.themesPresets.insert(theme, at: index)
}

func zipEscapesItsFolder(_ archive: Data) -> Bool {
  let bytes = [UInt8](archive)
  let nameOffset = 46
  var start = 0
  while start + nameOffset <= bytes.count {
    defer { start += 1 }
    guard bytes[start] == 0x50, bytes[start + 1] == 0x4B, bytes[start + 2] == 1, bytes[start + 3] == 2 else { continue }
    let length = Int(bytes[start + 28]) | Int(bytes[start + 29]) << 8
    let name = bytes[(start + nameOffset)...].prefix(length).prefix { $0 != 0 }
    if name.split(whereSeparator: { $0 == UInt8(ascii: "/") || $0 == UInt8(ascii: "\\") }).contains(where: { $0.elementsEqual("..".utf8) }) {
      return true
    }
  }
  return false
}
