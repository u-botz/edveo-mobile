import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  // lib/core/screen_guard.dart: iOS cannot refuse screen recording, so cover the screen during it.
  private var screenChannel: FlutterMethodChannel?
  private var captureCover: UILabel?
  private var guarding = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      screenChannel = FlutterMethodChannel(name: "edveo/screen", binaryMessenger: controller.binaryMessenger)
      screenChannel?.setMethodCallHandler { [weak self] call, result in
        guard call.method == "secure" else { return result(FlutterMethodNotImplemented) }
        self?.guarding = call.arguments as? Bool ?? false
        self?.updateCaptureCover()
        result(nil)
      }
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(updateCaptureCover), name: UIScreen.capturedDidChangeNotification, object: nil)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  @objc private func updateCaptureCover() {
    let captured = guarding && UIScreen.main.isCaptured
    if captured, captureCover == nil, let window = window {
      let cover = UILabel(frame: window.bounds)
      cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      cover.backgroundColor = .black
      cover.textColor = .white
      cover.textAlignment = .center
      cover.numberOfLines = 0
      cover.text = "Stop screen recording or mirroring to keep watching."
      cover.isUserInteractionEnabled = true  // swallows taps, so nothing underneath can be played
      window.addSubview(cover)
      captureCover = cover
    } else if !captured {
      captureCover?.removeFromSuperview()
      captureCover = nil
    }
    screenChannel?.invokeMethod("captured", arguments: captured)
  }
}
