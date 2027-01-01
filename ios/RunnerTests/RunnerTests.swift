import Foundation
import Testing

@testable import Runner

struct MyToiletsStorageTests {
  private let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString, isDirectory: true)

  @Test func readsNilBeforeFirstWrite() throws {
    #expect(try MyToiletsStorage(directory: directory).read() == nil)
  }

  @Test func overwritesAndStaysOutOfBackup() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = MyToiletsStorage(directory: directory)
    try storage.write("첫 번째")
    try storage.write("{\"이름\":\"회사 2층\"}")
    #expect(try MyToiletsStorage(directory: directory).read() == "{\"이름\":\"회사 2층\"}")
    let values = try URL(fileURLWithPath: directory.path)
      .resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(values.isExcludedFromBackup == true)
  }

  @Test func throwsInsteadOfNilWhenFileIsBroken() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = MyToiletsStorage(directory: directory)
    try storage.write("ok")
    try Data([0xFF, 0xFE, 0xFF]).write(to: directory.appendingPathComponent("my_toilets.json"))
    #expect(throws: (any Error).self) { try storage.read() }
  }
}
