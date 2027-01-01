import Flutter
import Foundation

/// "내 화장실" 파일 저장소. Android 의 MainActivity 와 같은 채널·동작이다.
///
/// 이 기기에만 저장한다고 안내하므로 iCloud·컴퓨터 백업에서 뺀다.
final class MyToiletsStorage {
  private let directory: URL
  private let queue = DispatchQueue(label: "kr.co.daeddong.my-toilets")

  private var file: URL { directory.appendingPathComponent("my_toilets.json") }

  init(directory: URL) {
    self.directory = directory
  }

  convenience init() {
    let support = FileManager.default.urls(
      for: .applicationSupportDirectory, in: .userDomainMask)[0]
    self.init(directory: support.appendingPathComponent("no_backup", isDirectory: true))
  }

  /// 채널 처리기가 self 를 붙들고 있어 엔진이 살아 있는 동안 유지된다.
  func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "daeddong/my_toilets", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "read":
          self.run(result, errorCode: "read_failed") { try self.read() }
        case "write":
          guard let contents = call.arguments as? String else {
            result(FlutterError(code: "invalid_data", message: nil, details: nil))
            return
          }
          self.run(result, errorCode: "write_failed") {
            try self.write(contents)
            return nil
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  /// 저장한 적이 없으면 nil. 파일이 있는데 못 읽으면 오류를 던진다.
  func read() throws -> String? {
    do {
      return try String(contentsOf: file, encoding: .utf8)
    } catch CocoaError.fileReadNoSuchFile {
      return nil
    }
  }

  func write(_ contents: String) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    // 원자적 저장은 파일을 새로 만들어 파일의 백업 제외 표시가 사라지므로 폴더에 표시한다.
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    var target = directory
    try target.setResourceValues(values)
    try Data(contents.utf8).write(to: file, options: .atomic)
    guard try read() == contents else { throw CocoaError(.fileWriteUnknown) }
  }

  /// 오류에는 저장 내용이나 경로를 담지 않는다.
  private func run(
    _ result: @escaping FlutterResult, errorCode: String, _ body: @escaping () throws -> String?
  ) {
    queue.async {
      let value: Any?
      do {
        value = try body()
      } catch {
        value = FlutterError(code: errorCode, message: nil, details: nil)
      }
      DispatchQueue.main.async { result(value) }
    }
  }
}
