import Cocoa
import FlutterMacOS
import Security

final class MainFlutterWindow: NSWindow {
  private var pickerChannel: FlutterMethodChannel?
  private var vaultChannel: FlutterMethodChannel?
  private var windowChannel: FlutterMethodChannel?
  private var headerObservers: [NSObjectProtocol] = []
  private let headerHeight: CGFloat = 52
  private let vaultQueue = DispatchQueue(label: "LogFinder.ConnectionVault", qos: .userInitiated)

  func configure() {
    let controller = FlutterViewController(project: nil)
    contentViewController = controller
    setContentSize(NSSize(width: 1180, height: 760))
    contentMinSize = NSSize(width: 880, height: 580)
title = "Epilogue"
styleMask.insert(.fullSizeContentView)
titleVisibility = .hidden
titlebarAppearsTransparent = true
titlebarSeparatorStyle = .none
isMovableByWindowBackground = false
appearance = NSAppearance(named: .darkAqua)
backgroundColor = NSColor(srgbRed: 36 / 255, green: 38 / 255, blue: 41 / 255, alpha: 1)
for name in [NSWindow.didResizeNotification, NSWindow.didExitFullScreenNotification] {
  headerObservers.append(NotificationCenter.default.addObserver(forName: name, object: self, queue: .main) { [weak self] _ in
    self?.layoutHeaderButtons()
  })
}
layoutHeaderButtons()
    center()

RegisterGeneratedPlugins(registry: controller)

let windowControls = FlutterMethodChannel(name: "logfinder/window", binaryMessenger: controller.engine.binaryMessenger)
windowControls.setMethodCallHandler { [weak self] call, result in
  guard call.method == "drag" else {
    result(FlutterMethodNotImplemented)
    return
  }
  guard let window = self, let event = NSApp.currentEvent,
    event.type == .leftMouseDown || event.type == .leftMouseDragged else {
    result(nil)
    return
  }
  result(nil)
  window.performDrag(with: event)
}
windowChannel = windowControls

    let channel = FlutterMethodChannel(
      name: "logfinder/picker",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "pick" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let window = self, let args = call.arguments as? [String: Bool],
        let directory = args["directory"] else {
        result(FlutterError(code: "picker", message: "Invalid picker request.", details: nil))
        return
      }

      let panel = NSOpenPanel()
      panel.canChooseFiles = !directory
      panel.canChooseDirectories = directory
      panel.allowsMultipleSelection = false
      panel.showsHiddenFiles = true
      panel.beginSheetModal(for: window) { response in
        result(response == .OK ? panel.url?.path : nil)
      }
    }
pickerChannel = channel
let vault = FlutterMethodChannel(name: "logfinder/vault", binaryMessenger: controller.engine.binaryMessenger)
vault.setMethodCallHandler { [weak self] call, result in
  guard call.method == "read" || call.method == "write" else {
    result(FlutterMethodNotImplemented)
    return
  }
  guard let window = self else { return }
  let method = call.method
  let payload = call.arguments as? String
  if method == "write" && (payload == nil || payload!.utf8.count > 2 * 1024 * 1024) {
    result(FlutterError(code: "vault", message: "Invalid vault payload or storage limit exceeded.", details: nil))
    return
  }
  window.vaultQueue.async {
    let response = ConnectionKeychain.handle(method: method, payload: payload)
    DispatchQueue.main.async { result(response) }
  }
}
vaultChannel = vault
  }
override func update() {
  super.update()
  layoutHeaderButtons()
}

private func layoutHeaderButtons() {
  guard !styleMask.contains(.fullScreen), let content = contentView,
    let close = standardWindowButton(.closeButton),
    let titlebar = close.superview, let container = titlebar.superview else { return }
  let headerFrame = NSRect(x: 0, y: frame.height - headerHeight, width: 84, height: headerHeight)
  if container.frame != headerFrame { container.frame = headerFrame }
  if titlebar.frame != container.bounds { titlebar.frame = container.bounds }
  let centerY = content.isFlipped ? headerHeight / 2 : content.bounds.height - headerHeight / 2
  for (index, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
    guard let button = standardWindowButton(kind), let parent = button.superview else { continue }
    let center = parent.convert(NSPoint(x: 16 + CGFloat(index) * 20, y: centerY), from: content)
    let origin = NSPoint(x: center.x, y: center.y - button.frame.height / 2)
    if button.frame.origin != origin { button.setFrameOrigin(origin) }
  }
}

  deinit {
    for observer in headerObservers { NotificationCenter.default.removeObserver(observer) }
  }
}

private enum ConnectionKeychain
 {
  private static var query: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: "LogFinder.ConnectionVault",
     kSecAttrAccount as String: "connections.v1",
     kSecAttrSynchronizable as String: false]
  }

  static func handle(method: String, payload: String?) -> Any? {
    if method == "read" {
      var request = query
      request[kSecReturnData as String] = true
      request[kSecMatchLimit as String] = kSecMatchLimitOne
      var item: CFTypeRef?
      let status = SecItemCopyMatching(request as CFDictionary, &item)
      if status == errSecItemNotFound { return nil }
      guard status == errSecSuccess else { return failure(status) }
      guard let data = item as? Data, let text = String(data: data, encoding: .utf8) else {
        return FlutterError(code: "vault", message: "Keychain entry is not valid UTF-8 data.", details: nil)
      }
      return text
    }
    guard let payload = payload else {
      return FlutterError(code: "vault", message: "Missing vault payload.", details: nil)
    }
    let attributes = [kSecValueData as String: Data(payload.utf8)]
    var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      var item = query
      item[kSecValueData as String] = Data(payload.utf8)
      item[kSecAttrLabel as String] = "LogFinder — saved connections"
      status = SecItemAdd(item as CFDictionary, nil)
    }
    return status == errSecSuccess ? nil : failure(status)
  }

  private static func failure(_ status: OSStatus) -> FlutterError {
    let message = SecCopyErrorMessageString(status, nil) as String? ?? "Keychain operation failed."
    return FlutterError(code: "vault", message: "Keychain: \(message)", details: status)
  }
}
