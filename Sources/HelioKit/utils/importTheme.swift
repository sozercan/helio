import Defaults
import Foundation
import os
import Zip

private let logger = Logger(subsystem: "com.sertacozercan.helio", category: "Themes")

@MainActor
func importTheme(at fileURL: URL) -> Bool {
  let fileManager = FileManager.default
  let workspace = fileManager.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
  let gotAccess = fileURL.startAccessingSecurityScopedResource()
  defer {
    if gotAccess {
      fileURL.stopAccessingSecurityScopedResource()
    }
    try? fileManager.removeItem(at: workspace)
  }
  do {
    let contents = workspace.appending(path: "theme", directoryHint: .isDirectory)
    try fileManager.createDirectory(at: contents, withIntermediateDirectories: true)
    let archive = workspace.appending(path: "theme.zip")
    try fileManager.copyItem(at: fileURL, to: archive)
    try Zip.unzipFile(archive, destination: contents, overwrite: true, password: nil)
    try installTheme(from: contents, into: &Defaults[.ThemesDefSettings])
    return true
  } catch {
    logger.error("Couldn't import the theme: \(error.localizedDescription, privacy: .public)")
    return false
  }
}

func installTheme(from contents: URL, into settings: inout ThemesDefSettings, folder: URL = ThemeImage.folder) throws {
  let fileManager = FileManager.default
  let json = contents.appending(path: "theme.json")
  var theme = try JSONDecoder().decode(HelioTheme.self, from: Data(contentsOf: json))
  let earlier = settings.themesPresets.filter { $0.fileID == theme.fileID }.map(\.id)
  let replaced = earlier.contains(settings.selection) ? settings.selection : earlier.first
  let importID = if case let .imported(id) = replaced { id } else { UUID() }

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
