import ClockKit
import Flutter
import Foundation
import WatchConnectivity

/// Native iOS bridge for adding bundled watch faces.
///
/// Dart side: `MethodChannel('myfaces/clockkit')` in lib/main.dart.
///
/// Methods:
/// - `addWatchFace` with `{"name": "<face-id>"}`: looks up
///   `<face-id>.watchface` in the app bundle and hands it to
///   `CLKWatchFaceLibrary`, which asks the user (in the Watch app)
///   to confirm adding the face. Returns `true` on success, or a
///   FlutterError explaining what is missing.
/// - `addWatchFaceAtPath` with `{"path": "<absolute path>"}`: same
///   ClockKit add for a `.watchface` file the user imported into
///   the app. Only files inside Documents/ImportedWatchFaces are
///   accepted. The user still confirms in the Watch app.
/// - `saveImportedWatchFace` with `{"name": ..., "bytes": ...}`:
///   saves an imported file into Documents/ImportedWatchFaces and
///   returns its name/path/size. `listImportedWatchFaces` and
///   `deleteImportedWatchFace` manage that folder, so imported
///   faces survive app restarts.
/// - `isWatchPaired`: returns whether an Apple Watch is paired with
///   this iPhone, via WatchConnectivity.
///
/// Bundled `.watchface` files are detected automatically at runtime.
/// They must be created on a Mac/iPhone (configure a face in the Watch
/// app, share/export it) and added to the Xcode app bundle. See
/// ios/WatchFaces/README.md. This file cannot be compiled on Linux;
/// verify it in Xcode on a Mac before publishing.
enum WatchFaceChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "myfaces/clockkit",
      binaryMessenger: messenger
    )

    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "addWatchFace":
        addWatchFace(call: call, result: result)
      case "addWatchFaceAtPath":
        addWatchFaceAtPath(call: call, result: result)
      case "saveImportedWatchFace":
        saveImportedWatchFace(call: call, result: result)
      case "listImportedWatchFaces":
        result(listImportedWatchFaces())
      case "deleteImportedWatchFace":
        deleteImportedWatchFace(call: call, result: result)
      case "bundledWatchFaces":
        result(bundledWatchFaces())
      case "isWatchPaired":
        checkPairedWatch(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: - Add a bundled .watchface file via ClockKit

  private static func addWatchFace(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard #available(iOS 14.0, *) else {
      result(
        FlutterError(
          code: "UNSUPPORTED_IOS",
          message: "Adding watch faces needs iOS 14 or later.",
          details: nil
        )
      )
      return
    }

    let arguments = call.arguments as? [String: Any]
    let rawName = (arguments?["name"] as? String) ?? ""
    // Only allow simple file names (letters, digits, "-" and "_").
    let name = rawName.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }

    guard !name.isEmpty else {
      result(
        FlutterError(
          code: "INVALID_NAME",
          message: "No watch face name was provided.",
          details: nil
        )
      )
      return
    }

    guard let url = Bundle.main.url(forResource: name, withExtension: "watchface") else {
      result(
        FlutterError(
          code: "FACE_NOT_BUNDLED",
          message:
            "The file \(name).watchface is not in the app bundle yet. "
            + "Create it in the Watch app on iPhone/Mac, export it, and add it "
            + "to the Xcode project (see ios/WatchFaces/README.md).",
          details: nil
        )
      )
      return
    }

    addWatchFace(at: url, result: result)
  }

  /// Shared ClockKit add for bundled and imported files. Apple
  /// shows the confirmation in the Watch app; success here only
  /// means the face was handed over, not yet added to the watch.
  private static func addWatchFace(at url: URL, result: @escaping FlutterResult) {
    guard #available(iOS 14.0, *) else {
      result(
        FlutterError(
          code: "UNSUPPORTED_IOS",
          message: "Adding watch faces needs iOS 14 or later.",
          details: nil
        )
      )
      return
    }

    CLKWatchFaceLibrary().addWatchFace(at: url) { error in
      DispatchQueue.main.async {
        if let error = error {
          let nsError = error as NSError
          result(
            FlutterError(
              code: "CLOCKKIT_ERROR",
              message: nsError.localizedDescription,
              details: [
                "domain": nsError.domain,
                "code": nsError.code,
                "message": nsError.localizedDescription,
              ]
            )
          )
        } else {
          result(true)
        }
      }
    }
  }

  // MARK: - Imported .watchface files

  /// Folder where user-imported faces are saved inside the app.
  private static func importedDirectory() -> URL? {
    guard
      let documents = FileManager.default.urls(
        for: .documentDirectory,
        in: .userDomainMask
      ).first
    else { return nil }
    let directory = documents.appendingPathComponent(
      "ImportedWatchFaces",
      isDirectory: true
    )
    try? FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    return directory
  }

  private static func importedInfo(for url: URL) -> [String: Any] {
    let size =
      (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]
        as? NSNumber)?.intValue ?? 0
    return [
      "name": url.lastPathComponent,
      "path": url.path,
      "sizeBytes": size,
    ]
  }

  /// Only accept paths inside the imported folder, so Dart can
  /// never hand ClockKit (or delete) an arbitrary file.
  private static func validatedImportedURL(path: String) -> URL? {
    guard let directory = importedDirectory() else { return nil }
    let url = URL(fileURLWithPath: path).standardizedFileURL
    let base = directory.standardizedFileURL.path + "/"
    guard url.path.hasPrefix(base),
      url.pathExtension.lowercased() == "watchface"
    else { return nil }
    return url
  }

  private static func saveImportedWatchFace(
    call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    let arguments = call.arguments as? [String: Any]
    let rawName = (arguments?["name"] as? String) ?? ""
    guard rawName.lowercased().hasSuffix(".watchface"),
      let data = (arguments?["bytes"] as? FlutterStandardTypedData)?.data,
      !data.isEmpty,
      let directory = importedDirectory()
    else {
      result(
        FlutterError(
          code: "INVALID_IMPORT",
          message: "That file is not a .watchface file, or it is empty.",
          details: nil
        )
      )
      return
    }

    // Keep a readable name, strip any path parts, avoid overwriting
    // an earlier import with the same name.
    var base = URL(fileURLWithPath: rawName).deletingPathExtension()
      .lastPathComponent
    if base.isEmpty { base = "Imported face" }
    var destination = directory.appendingPathComponent(
      base + ".watchface"
    )
    var counter = 2
    while FileManager.default.fileExists(atPath: destination.path) {
      destination = directory.appendingPathComponent(
        "\(base) \(counter).watchface"
      )
      counter += 1
    }

    do {
      try data.write(to: destination, options: [.atomic])
      result(importedInfo(for: destination))
    } catch {
      let nsError = error as NSError
      result(
        FlutterError(
          code: "IMPORT_SAVE_FAILED",
          message: nsError.localizedDescription,
          details: [
            "domain": nsError.domain,
            "code": nsError.code,
            "message": nsError.localizedDescription,
          ]
        )
      )
    }
  }

  private static func listImportedWatchFaces() -> [[String: Any]] {
    guard let directory = importedDirectory() else { return [] }
    let urls =
      (try? FileManager.default.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: [.contentModificationDateKey],
        options: [.skipsHiddenFiles]
      )) ?? []
    return
      urls
      .filter { $0.pathExtension.lowercased() == "watchface" }
      .sorted { first, second in
        let firstDate =
          (try? first.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate) ?? .distantPast
        let secondDate =
          (try? second.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate) ?? .distantPast
        return firstDate > secondDate
      }
      .map { importedInfo(for: $0) }
  }

  private static func deleteImportedWatchFace(
    call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    let arguments = call.arguments as? [String: Any]
    guard let path = arguments?["path"] as? String,
      let url = validatedImportedURL(path: path)
    else {
      result(
        FlutterError(
          code: "INVALID_PATH",
          message: "That imported face was not found in the app.",
          details: nil
        )
      )
      return
    }
    do {
      try FileManager.default.removeItem(at: url)
      result(true)
    } catch {
      let nsError = error as NSError
      result(
        FlutterError(
          code: "IMPORT_DELETE_FAILED",
          message: nsError.localizedDescription,
          details: [
            "domain": nsError.domain,
            "code": nsError.code,
            "message": nsError.localizedDescription,
          ]
        )
      )
    }
  }

  private static func addWatchFaceAtPath(
    call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    let arguments = call.arguments as? [String: Any]
    guard let path = arguments?["path"] as? String,
      let url = validatedImportedURL(path: path),
      FileManager.default.fileExists(atPath: url.path)
    else {
      result(
        FlutterError(
          code: "FACE_NOT_FOUND",
          message:
            "That imported .watchface file is no longer in the app. "
            + "Import it again, then tap Add to Watch.",
          details: nil
        )
      )
      return
    }
    addWatchFace(at: url, result: result)
  }

  /// Names (without extension) of real .watchface files in the
  /// app bundle. Dart shows "Add to Apple Watch" only for these,
  /// so a new bundled file works with no code change.
  /// Files are never generated or faked by the app.
  private static func bundledWatchFaces() -> [String] {
    let urls = Bundle.main.urls(forResourcesWithExtension: "watchface", subdirectory: nil) ?? []
    return urls.map { $0.deletingPathExtension().lastPathComponent }.sorted()
  }

  // MARK: - Paired watch check via WatchConnectivity

  private static func checkPairedWatch(result: @escaping FlutterResult) {
    guard WCSession.isSupported() else {
      result(false)
      return
    }

    let session = WCSession.default
    if session.activationState == .activated {
      result(session.isPaired)
      return
    }

    // Activate the session, then answer once activation completes.
    WatchSessionActivator.shared.activate { paired in
      DispatchQueue.main.async {
        result(paired)
      }
    }
  }
}

/// Activates the shared WCSession once and reports `isPaired`.
private final class WatchSessionActivator: NSObject, WCSessionDelegate {
  static let shared = WatchSessionActivator()

  private var completion: ((Bool) -> Void)?

  func activate(completion: @escaping (Bool) -> Void) {
    self.completion = completion
    let session = WCSession.default
    session.delegate = self
    session.activate()
  }

  func session(
    _ session: WCSession,
    activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {
    let paired = activationState == .activated && session.isPaired
    completion?(paired)
    completion = nil
  }

  func sessionDidBecomeInactive(_ session: WCSession) {}

  func sessionDidDeactivate(_ session: WCSession) {
    // Reactivate so a newly paired watch is picked up.
    session.activate()
  }
}
