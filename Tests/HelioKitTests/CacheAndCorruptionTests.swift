import CoreData
import Foundation
import Testing
@testable import HelioKit

struct CacheAndCorruptionTests {
  @Test(arguments: [11, 24, 26]) func damagedDatabaseErrorsAreCorruption(code: Int) {
    let sqlite = NSError(domain: NSSQLiteErrorDomain, code: code)
    #expect(PersistenceController.isCorruptionError(sqlite))
    #expect(PersistenceController.isCorruptionError(NSError(domain: NSCocoaErrorDomain, code: 134_060, userInfo: [NSSQLiteErrorDomain: NSNumber(value: code)])))
    #expect(PersistenceController.isCorruptionError(NSError(domain: NSCocoaErrorDomain, code: 134_060, userInfo: [NSUnderlyingErrorKey: sqlite])))
    #expect(PersistenceController.isCorruptionError(NSError(domain: NSCocoaErrorDomain, code: 134_060, userInfo: [NSDetailedErrorsKey: [NSError(domain: "other", code: 1), sqlite]])))
  }

  @Test func otherLoadErrorsKeepTheDatabase() {
    #expect(PersistenceController.isCorruptionError(NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError)))
    let kept = [
      NSError(domain: NSSQLiteErrorDomain, code: 13),
      NSError(domain: NSCocoaErrorDomain, code: NSPersistentStoreIncompatibleVersionHashError),
      NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError, userInfo: [NSSQLiteErrorDomain: 14]),
      NSError(domain: "other", code: 11),
    ]
    for error in kept {
      #expect(!PersistenceController.isCorruptionError(error), "\(error)")
    }
  }

  @Test func clearingTheCacheKeepsDatabasesAndFolders() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("cache-\(UUID().uuidString)", isDirectory: true)
    let folder = root.appendingPathComponent("folder", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let kept = ["Helio.sqlite", "Helio.sqlite-wal", "Helio.sqlite-shm", "Cache.db", "Cache.db-journal"].map(root.appendingPathComponent)
    let cleared = [root.appendingPathComponent("image.jpg"), folder.appendingPathComponent("video.mp4")]
    for file in kept + cleared {
      try Data(repeating: 1, count: 20000).write(to: file)
    }
    let sizeBefore = StoragePanel.calculateDirectorySize(directory: root)
    #expect(sizeBefore >= 7 * 20000)

    flushFilesInDirectoryButNotFolders(root)

    #expect(kept.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    #expect(!cleared.contains { FileManager.default.fileExists(atPath: $0.path) })
    #expect(FileManager.default.fileExists(atPath: folder.path))
    #expect(StoragePanel.calculateDirectorySize(directory: root) < sizeBefore)
    #expect(StoragePanel.calculateDirectorySize(directory: nil) == 0)
  }
}
