import Defaults
import Nuke
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct GeneralPanel: View {
  private let userCollections = UserCollectionsStore.shared
  @Default(.BehaviorDefSettings) var behaviorDefSettings
  @State private var totalCacheSize: String = ""
  @Environment(\.useTheme) private var theme
  @Environment(\.nav) private var nav
  @State private var backup: SettingsBackup?
  @State private var exporting = false
  @State private var backupMessage: String?
  @State var doImport: Bool = false
  @State private var exportingDiagnostics = false
  @State private var diagnosticsError: String?

  @State private var showClearReadHistoryAlert = false
  @State private var showResetPreferencesAlert = false
  #if targetEnvironment(macCatalyst)
    @Bindable private var macUpdater = MacUpdater.shared
  #endif
  var body: some View {
    List {
      Group {
        #if targetEnvironment(macCatalyst)
          if macUpdater.isAvailable {
            Section {
              Toggle("Check for updates automatically", systemImage: "arrow.down.circle", isOn: $macUpdater.automaticallyChecks)
            } header: {
              Text("Updates")
            } footer: {
              Text("Once a day, Helio asks GitHub whether a newer version is out. Helio > Check for Updates… checks now.")
            }
          }
        #endif

        if RedditCredentialsManager.shared.supportsCredentialSync {
          Section {
            Toggle("Sync credentials", systemImage: "person.2.badge.key.fill", isOn: $behaviorDefSettings.iCloudSyncCredentials)
              .id("Sync credentials")
          } header: {
            Text("iCloud")
          }
        }

        Section("Backup") {
          WListButton {
            do {
              backup = try SettingsBackup()
              exporting = true
            } catch {
              backupMessage = String(localized: "Couldn’t export settings. Try again.")
            }
          } label: {
            Label("Export Settings", systemImage: "arrowshape.turn.up.left")
          }
          .id("Export Settings")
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
          .id("Import Settings")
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

        Section("Diagnostics") {
          WListButton {
            exportRedactedDiagnostics()
          } label: {
            HStack {
              Label("Export Redacted Diagnostics", systemImage: "doc.text.magnifyingglass")
              if exportingDiagnostics {
                Spacer()
                ProgressView()
              }
            }
          }
          .id("Export Redacted Diagnostics")
          .disabled(exportingDiagnostics)
        }

        Section("Advanced") {
          WListButton {
            showResetPreferencesAlert = true
          } label: {
            Label("Reset preferences", systemImage: "trash")
              .foregroundColor(.red)
          }
          .id("Reset preferences")

          WListButton {
            clearCache()
            resetCaches()
          } label: {
            Label("Clear Cache (\(totalCacheSize))", systemImage: "trash")
              .foregroundColor(.red)
          }
          .id("Clear Cache")
          .task {
            await calculateTotalCacheSize()
          }

          WListButton {
            showClearReadHistoryAlert = true
          } label: {
            Label("Clear read history", systemImage: "eye.slash")
              .foregroundColor(.red)
          }
          .id("Clear read history")

          WListButton {
            userCollections.clearLikedButNotSubbed()
          } label: {
            Label("Clear \(userCollections.likedButNotSubbed.count) Local Favorites", systemImage: "heart.slash.fill")
              .foregroundColor(.red)
          }
          .id("Local Favorites")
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
    .alert("Diagnostics", isPresented: Binding(get: { diagnosticsError != nil }, set: {
      if !$0 {
        diagnosticsError = nil
      }
    })) {
      Button("OK") {}
    } message: {
      Text(diagnosticsError ?? "")
    }
    .navigationTitle("General")
    .navigationBarTitleDisplayMode(.inline)
  }

  func exportRedactedDiagnostics() {
    exportingDiagnostics = true
    let window = nav.window
    Task {
      let result: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
        Result { try DiagnosticLogRedactor.exportRedactedLogFile() }
      }.value
      await MainActor.run {
        exportingDiagnostics = false
        switch result {
        case let .success(url):
          ShareUtils.shareFile(url, in: window, deleteOnComplete: true)
        case let .failure(error):
          diagnosticsError = error.localizedDescription
        }
      }
    }
  }

  func calculateTotalCacheSize() async {
    let totalSize = await Task.detached(priority: .utility) {
      appCacheDirectories().reduce(0) { $0 + Self.calculateDirectorySize(directory: $1) }
    }.value
    totalCacheSize = ByteCountFormatter.string(fromByteCount: Int64(totalSize), countStyle: .file)
  }

  static func calculateDirectorySize(directory: URL?) -> Int {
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
          print("Error calculating file size: \(error.localizedDescription)")
        }
      }
    }

    return totalSize
  }

  func clearCache() {
    do {
      let dataCache = try DataCache(name: imageDataCacheName)
      try dataCache.flush()
      print("Custom DataCache flushed successfully.")
    } catch {
      print("Failed to flush DataCache with error: \(error)")
    }

    Nuke.ImageCache.shared.removeAll()
    print("Nuke ImageCache cleared.")

    Nuke.DataLoader.sharedUrlCache.removeAllCachedResponses()
    print("Nuke DataLoader cache cleared.")

    URLCache.shared.removeAllCachedResponses()

    appCacheDirectories().forEach(flushFilesInDirectoryButNotFolders)

    clearCachedEntities()

    totalCacheSize = "0 bytes"
    print("Cache cleared successfully.")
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

  guard let enumerator = fileManager.enumerator(at: directoryURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles], errorHandler: { url, error -> Bool in
    print("Enumerator error at \(url): \(error). Skipping...")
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
        print("Removed item at \(path)")
      }
    } catch {
      print("Error removing item at \(fileURL.path): \(error)")
    }
  }
}
