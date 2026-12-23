import Defaults
import Nuke
import os
import SwiftUI
import UniformTypeIdentifiers

private let cacheLogger = Logger(subsystem: "com.sertacozercan.helio", category: "Cache")

struct StoragePanel: View {
  private let userCollections = UserCollectionsStore.shared
  @State private var totalCacheSize: String = ""
  @Environment(\.useTheme) private var theme
  @State private var backup: SettingsBackup?
  @State private var exporting = false
  @State private var backupMessage: String?
  @State private var doImport: Bool = false
  @State private var showClearFavoritesAlert = false

  @State private var showClearReadHistoryAlert = false
  @State private var showResetPreferencesAlert = false
  var body: some View {
    List {
      Group {
        Section("Backup") {
          WListButton {
            do {
              backup = try SettingsBackup()
              exporting = true
            } catch {
              backupMessage = String(localized: "Couldn’t export settings. Try again.")
            }
          } label: {
            Label("Export Settings", systemImage: "square.and.arrow.up")
          }
          .settingID(.exportSettings)
          .fileExporter(isPresented: $exporting, document: backup, contentType: .json, defaultFilename: "HelioSettings-" + Date().ISO8601Format()) { result in
            switch result {
            case .success: backupMessage = String(localized: "Settings exported.")
            case .failure: backupMessage = String(localized: "Couldn’t export settings. Try again.")
            }
          }

          WListButton {
            doImport = true
          } label: {
            Label("Import Settings", systemImage: "square.and.arrow.down")
          }
          .settingID(.importSettings)
        }
        .fileImporter(isPresented: $doImport, allowedContentTypes: [.json]) { result in
          do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
              if scoped {
                url.stopAccessingSecurityScopedResource()
              }
            }
            try SettingsBackup.restore(Data(contentsOf: url))
            backupMessage = String(localized: "Settings imported.")
          } catch {
            backupMessage = String(localized: "Couldn’t import settings. Check the file and try again.")
          }
        }
        .alert("Backup", isPresented: Binding(get: { backupMessage != nil }, set: {
          if !$0 {
            backupMessage = nil
          }
        })) {
          Button("OK") {}
        } message: {
          Text(backupMessage ?? "")
        }

        Section("Storage") {
          WListButton {
            clearCache()
            resetCaches()
          } label: {
            Label("Clear Cache (\(totalCacheSize))", systemImage: "trash")
          }
          .settingID(.clearCache)
          .task {
            await calculateTotalCacheSize()
          }
        }
        Section("Personal data") {
          WListButton {
            showClearReadHistoryAlert = true
          } label: {
            Label("Clear read history", systemImage: "eye.slash")
              .foregroundStyle(.red)
          }
          .settingID(.clearReadHistory)

          WListButton {
            showClearFavoritesAlert = true
          } label: {
            Label("Clear \(userCollections.likedButNotSubbed.count) Local Favorites", systemImage: "heart.slash.fill")
              .foregroundStyle(.red)
          }
          .settingID(.localFavorites)
        }
        Section {
          WListButton {
            showResetPreferencesAlert = true
          } label: {
            Label("Reset preferences", systemImage: "trash")
              .foregroundStyle(.red)
          }
          .settingID(.resetPreferences)
        }
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .alert("Reset preferences?", isPresented: $showResetPreferencesAlert) {
      Button("Reset", role: .destructive) { resetPreferences() }
    } message: {
      Text("Settings go back to their defaults. Accounts, custom themes, user tags, search history and favorites are kept.")
    }
    .alert("Clear read history?", isPresented: $showClearReadHistoryAlert) {
      Button("Clear", role: .destructive) { clearReadHistory() }
    } message: {
      Text("Every post will show as unread again. Reload feeds to update posts already on screen.")
    }
    .alert("Clear local favorites?", isPresented: $showClearFavoritesAlert) {
      Button("Clear", role: .destructive) { userCollections.clearLikedButNotSubbed() }
    } message: {
      Text("This removes all local favorites from this device.")
    }
    .navigationTitle("Data & Storage")
    .navigationBarTitleDisplayMode(.inline)
  }

  func calculateTotalCacheSize() async {
    let totalSize = await Task.detached(priority: .utility) {
      appCacheDirectories().reduce(0) { $0 + Self.calculateDirectorySize(directory: $1) }
    }.value
    totalCacheSize = ByteCountFormatter.string(fromByteCount: Int64(totalSize), countStyle: .file)
  }

  nonisolated static func calculateDirectorySize(directory: URL?) -> Int {
    guard let directory else {
      return 0
    }

    let fileManager = FileManager.default
    var totalSize = 0

    if let fileURLs = fileManager.enumerator(at: directory, includingPropertiesForKeys: [.totalFileAllocatedSizeKey], options: [], errorHandler: nil) {
      for case let fileURL as URL in fileURLs {
        do {
          let resourceValues = try fileURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey])
          if let fileSize = resourceValues.totalFileAllocatedSize {
            totalSize += fileSize
          }
        } catch {
          cacheLogger.error("Could not read cache file size \(error.localizedDescription, privacy: .private)")
        }
      }
    }

    return totalSize
  }

  func clearCache() {
    do {
      let dataCache = try DataCache(name: imageDataCacheName)
      dataCache.flush()
    } catch {
      cacheLogger.error("Could not flush the image cache \(error.localizedDescription, privacy: .private)")
    }

    Nuke.ImageCache.shared.removeAll()

    Nuke.DataLoader.sharedUrlCache.removeAllCachedResponses()

    URLCache.shared.removeAllCachedResponses()

    appCacheDirectories().forEach(flushFilesInDirectoryButNotFolders)

    clearCachedEntities()

    totalCacheSize = "0 bytes"
  }
}

func appCacheDirectories() -> [URL] {
  let fileManager = FileManager.default
  guard let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else { return [] }
  #if targetEnvironment(macCatalyst)
    if ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] == nil {
      return [Bundle.main.bundleIdentifier, imageDataCacheName]
        .compactMap(\.self)
        .map { caches.appendingPathComponent($0, isDirectory: true) }
        .filter { fileManager.fileExists(atPath: $0.path) }
    }
  #endif
  return [fileManager.temporaryDirectory, caches]
}

func flushFilesInDirectoryButNotFolders(_ at: URL?) {
  guard let directoryURL = at else { return }
  let fileManager = FileManager.default

  guard let enumerator = fileManager.enumerator(at: directoryURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles], errorHandler: { _, error -> Bool in
    cacheLogger.error("Could not enumerate cache \(error.localizedDescription, privacy: .private)")
    return true
  }) else { return }

  for case let fileURL as URL in enumerator {
    do {
      let path = fileURL.path
      if path.contains("com.github.kean.Nuke.Cache") || path.contains("sqlite") || path.hasSuffix(".db")
        || path.hasSuffix("-journal") || path.hasSuffix("-wal") || path.hasSuffix("-shm")
      {
        continue
      }

      let resourceValues = try fileURL.resourceValues(forKeys: [.isDirectoryKey])
      if let isDirectory = resourceValues.isDirectory, !isDirectory {
        try fileManager.removeItem(at: fileURL)
      }
    } catch {
      cacheLogger.error("Could not clear cache item \(error.localizedDescription, privacy: .private)")
    }
  }
}
