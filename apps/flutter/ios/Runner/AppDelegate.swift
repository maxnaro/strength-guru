import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    excludePrivateFolderFromBackup()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func excludePrivateFolderFromBackup() {
    let files = FileManager.default
    guard let documents = files.urls(for: .documentDirectory, in: .userDomainMask).first else {
      return
    }
    var folder = documents.appendingPathComponent("private", isDirectory: true)
    try? files.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? folder.setResourceValues(values)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SGEditor") {
      registrar.register(EditorFactory(registrar.messenger()), withId: "sg/editor")
    }
  }
}

private final class EditorFactory: NSObject, FlutterPlatformViewFactory {
  let messenger: FlutterBinaryMessenger

  init(_ messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments args: Any?)
    -> FlutterPlatformView {
    Editor(frame, FlutterMethodChannel(name: "sg/editor/\(id)", binaryMessenger: messenger),
           args as! [String: Any])
  }
}

private final class Editor: NSObject, FlutterPlatformView, UITextViewDelegate, UITextFieldDelegate {
  private let control: UIView
  private let channel: FlutterMethodChannel

  init(_ frame: CGRect, _ channel: FlutterMethodChannel, _ options: [String: Any]) {
    self.channel = channel
    if options["lines"] as? Int == 1 {
      let field = UITextField(frame: frame)
      field.keyboardType = options["decimal"] as? Bool == true ? .decimalPad : (options["numeric"] as? Bool == true ? .numberPad : .default)
      field.textAlignment = options["center"] as? Bool == true ? .center : .natural
      field.returnKeyType = .done
      control = field
    } else {
      let area = UITextView(frame: frame)
      area.textContainerInset = .zero
      area.textContainer.lineFragmentPadding = 0
      control = area
    }
    super.init()
    control.backgroundColor = .clear
    if let field = control as? UITextField {
      field.delegate = self
      field.addTarget(self, action: #selector(changed), for: .editingChanged)
      field.addTarget(self, action: #selector(focused), for: .editingDidBegin)
      field.addTarget(self, action: #selector(blurred), for: .editingDidEnd)
    } else {
      (control as? UITextView)?.delegate = self
    }
    update(options)
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "focus" {
        self?.control.becomeFirstResponder()
        result(nil)
        return
      }
      guard call.method == "update", let options = call.arguments as? [String: Any] else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.update(options)
      result(nil)
    }
    if options["autofocus"] as? Bool == true {
      DispatchQueue.main.async { [weak self] in
        self?.control.becomeFirstResponder()
        if options["selectAll"] as? Bool == true {
          (self?.control as? UITextField)?.selectAll(nil)
        }
      }
    }
  }

  deinit { channel.setMethodCallHandler(nil) }

  func view() -> UIView { control }

  private func update(_ options: [String: Any]) {
    control.accessibilityLabel = options["label"] as? String
    let size = CGFloat(options["size"] as! Double)
    let font = UIFont.systemFont(ofSize: size, weight: options["bold"] as? Bool == true ? .bold : .regular)
    let argb = options["color"] as! Int
    func component(_ shift: Int) -> CGFloat { CGFloat((argb >> shift) & 255) / 255 }
    let color = UIColor(red: component(16), green: component(8), blue: component(0), alpha: component(24))
    if let field = control as? UITextField {
      field.font = font
      field.textColor = color
      if let text = options["text"] as? String { field.text = text }
    } else if let area = control as? UITextView {
      area.font = font
      area.textColor = color
      if let text = options["text"] as? String { area.text = text }
    }
  }

  @objc private func changed(_ field: UITextField) {
    channel.invokeMethod("change", arguments: field.text ?? "")
  }

  @objc private func focused() { channel.invokeMethod("focus", arguments: true) }
  @objc private func blurred() { channel.invokeMethod("focus", arguments: false) }

  func textFieldShouldReturn(_ field: UITextField) -> Bool {
    field.resignFirstResponder()
    channel.invokeMethod("submit", arguments: field.text ?? "")
    return true
  }

  func textViewDidChange(_ area: UITextView) {
    channel.invokeMethod("change", arguments: area.text ?? "")
  }

  func textViewDidBeginEditing(_ area: UITextView) { focused() }
  func textViewDidEndEditing(_ area: UITextView) { blurred() }
}
