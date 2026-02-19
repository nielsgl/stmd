protocol HotkeyManaging: AnyObject {
    var onToggleRequested: (() -> Void)? { get set }

    func start() throws
    func stop()
}
