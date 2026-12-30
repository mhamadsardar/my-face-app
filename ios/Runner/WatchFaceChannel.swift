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
