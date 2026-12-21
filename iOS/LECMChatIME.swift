#if LECM_ENGINE_DIRECT_START
import UIKit

/// A real UITextInput responder so iOS owns marked text and native IME
/// candidates. Only committed snapshots are forwarded to Horizon.
@MainActor
private final class LECMChatIME: NSObject, UITextFieldDelegate {
    static var active: LECMChatIME?

    struct Snapshot: Equatable {
        let text: String
        let cursor: Int
        let anchor: Int
    }

    let session: UInt64
    let field = UITextField()
    private var forwarded: Snapshot?
    private var queued = false
    private var applying = false
    private var finishing = false

    init(session: UInt64) {
        self.session = session
        super.init()
        field.delegate = self
        field.borderStyle = .roundedRect
        field.overrideUserInterfaceStyle = .dark
        field.placeholder = "输入聊天或指令"
        field.accessibilityLabel = "游戏聊天"
        field.returnKeyType = .send
        let dismiss = UIButton(type: .system)
        dismiss.setTitle("收起", for: .normal)
        dismiss.frame = CGRect(x: 0, y: 0, width: 56, height: 44)
        dismiss.addTarget(self, action: #selector(dismissChat), for: .touchUpInside)
        field.rightView = dismiss
        field.rightViewMode = .always
        // No custom inputView, secure entry or ASCII-only restriction:
        // system and installed third-party Chinese keyboards use this field.
        field.keyboardType = .default
        field.isSecureTextEntry = false
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.addTarget(self, action: #selector(changed), for: .editingChanged)
        NotificationCenter.default.addObserver(self, selector: #selector(textDidChange(_:)),
                                               name: UITextField.textDidChangeNotification, object: field)
    }

    func mount(in view: UIView, snapshot: Snapshot) -> Bool {
        guard view.window != nil else { return false }
        field.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            field.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -4),
            field.heightAnchor.constraint(equalToConstant: 34),
        ])
        apply(snapshot)
        guard field.becomeFirstResponder() else { return false }
        // UITextField may move the caret when it first becomes the responder.
        apply(snapshot)
        return true
    }

    func close() {
        NotificationCenter.default.removeObserver(self, name: UITextField.textDidChangeNotification, object: field)
        field.delegate = nil
        if field.isFirstResponder && !field.resignFirstResponder() {
            _ = field.endEditing(true)
        }
        field.removeFromSuperview()
    }

    func apply(_ snapshot: Snapshot) {
        guard !finishing else { return }
        applying = true
        defer { applying = false }
        if field.text != snapshot.text { field.text = snapshot.text }
        let low = min(snapshot.cursor, snapshot.anchor)
        let high = max(snapshot.cursor, snapshot.anchor)
        func utf16Offset(_ count: Int) -> Int {
            snapshot.text.unicodeScalars.prefix(count).reduce(0) { $0 + ($1.value > 0xffff ? 2 : 1) }
        }
        let startOffset = utf16Offset(low)
        let endOffset = utf16Offset(high)
        if let start = field.position(from: field.beginningOfDocument, offset: startOffset),
           let end = field.position(from: field.beginningOfDocument, offset: endOffset) {
            field.selectedTextRange = field.textRange(from: start, to: end)
        }
        forwarded = currentSnapshot()
    }

    private func currentSnapshot() -> Snapshot {
        let text = field.text ?? ""
        let unicode = text as NSString
        guard let range = field.selectedTextRange else {
            let end = text.unicodeScalars.count
            return Snapshot(text: text, cursor: end, anchor: end)
        }
        let low = field.offset(from: field.beginningOfDocument, to: range.start)
        let high = field.offset(from: field.beginningOfDocument, to: range.end)
        func scalarOffset(_ offset: Int) -> Int {
            unicode.substring(to: min(unicode.length, max(0, offset))).unicodeScalars.count
        }
        return Snapshot(text: text, cursor: scalarOffset(high), anchor: scalarOffset(low))
    }

    @objc private func dismissChat() { field.resignFirstResponder() }

    @objc private func changed() { scheduleCommittedSnapshot() }
    @objc private func textDidChange(_ notification: Notification) { scheduleCommittedSnapshot() }

    func textFieldDidChangeSelection(_ textField: UITextField) { scheduleCommittedSnapshot() }

    private func scheduleCommittedSnapshot() {
        guard !finishing, !applying, !queued, Self.active === self else { return }
        queued = true
        // UIKit can send both selection and editing callbacks within the same
        // input update. Read markedTextRange after both have settled.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.queued = false
            self.sendCommittedSnapshot()
        }
    }

    private func sendCommittedSnapshot(force: Bool = false) {
        guard !finishing, !applying, Self.active === self, field.markedTextRange == nil else { return }
        let snapshot = currentSnapshot()
        guard force || forwarded != snapshot else { return }
        forwarded = snapshot
        let utf8 = Array(snapshot.text.utf8)
        utf8.withUnsafeBufferPointer {
            lecm_horizon_chat_event(session, 0, $0.baseAddress, $0.count, snapshot.cursor, snapshot.anchor)
        }
    }

    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
        let old = (textField.text ?? "") as NSString
        guard string.utf8.count <= 4096, range.location <= old.length,
              range.length <= old.length - range.location else { return false }
        return old.replacingCharacters(in: range, with: string).utf8.count <= 4096
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        guard !finishing, Self.active === self, textField === field else { return false }
        if textField.markedTextRange != nil {
            // A Return used to finish composition must not send the chat.
            textField.unmarkText()
            scheduleCommittedSnapshot()
            return false
        }
        guard !applying, let text = field.text, !text.isEmpty, text.utf8.count <= 4096 else {
            return false
        }
        // Freeze this message before accepting edits for the next frame.
        sendCommittedSnapshot(force: true)
        lecm_horizon_chat_event(session, 1, nil, 0, 0, 0)
        apply(Snapshot(text: "", cursor: 0, anchor: 0))
        return false
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        guard !finishing, Self.active === self else { return }
        sendCommittedSnapshot()
        finishing = true
        lecm_horizon_chat_event(session, 2, nil, 0, 0, 0)
    }
}

@MainActor
@_cdecl("lecm_swift_chat_show")
func lecmSwiftChatShow(_ rawView: UnsafeMutableRawPointer?, _ session: UInt64,
                      _ bytes: UnsafePointer<UInt8>?, _ length: Int,
                      _ cursor: Int, _ anchor: Int) -> Int32 {
    guard let rawView, let snapshot = lecmChatSnapshot(bytes, length, cursor, anchor) else { return 0 }
    if let previous = LECMChatIME.active {
        LECMChatIME.active = nil
        previous.close()
    }
    let view = Unmanaged<UIView>.fromOpaque(rawView).takeUnretainedValue()
    let controller = LECMChatIME(session: session)
    LECMChatIME.active = controller
    if controller.mount(in: view, snapshot: snapshot) { return 1 }
    LECMChatIME.active = nil
    controller.close()
    return 0
}

@MainActor
@_cdecl("lecm_swift_chat_update")
func lecmSwiftChatUpdate(_ session: UInt64, _ bytes: UnsafePointer<UInt8>?, _ length: Int,
                        _ cursor: Int, _ anchor: Int) -> Int32 {
    guard let controller = LECMChatIME.active, controller.session == session,
          controller.field.markedTextRange == nil,
          let snapshot = lecmChatSnapshot(bytes, length, cursor, anchor) else { return 0 }
    controller.apply(snapshot)
    return 1
}

@MainActor
@_cdecl("lecm_swift_chat_hide")
func lecmSwiftChatHide(_ session: UInt64) {
    guard let controller = LECMChatIME.active, controller.session == session else { return }
    LECMChatIME.active = nil
    controller.close()
}

@MainActor
private func lecmChatSnapshot(_ bytes: UnsafePointer<UInt8>?, _ length: Int,
                              _ cursor: Int, _ anchor: Int) -> LECMChatIME.Snapshot? {
    guard (0...4096).contains(length), cursor >= 0, anchor >= 0, length == 0 || bytes != nil else { return nil }
    let text = String(decoding: UnsafeBufferPointer(start: bytes, count: length), as: UTF8.self)
    return .init(text: text, cursor: cursor, anchor: anchor)
}
#endif
