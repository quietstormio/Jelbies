//  ToyMenuAutoClose.swift
//  The toy menu (home Play row's picker, the Park's toy strip) closes by itself after 1.5 s with no touch on it.
//  A touch on the menu (finger down, a scroll, a press) restarts the 1.5 s; while a finger is held down it stays open.

import SwiftUI

/// The idle timer: one stored Task, cancelled and restarted on every interaction, cancelled when the menu goes away.
@MainActor final class IdleCloser {
    static let toyMenuDelay: Duration = .milliseconds(1500)
    /// The delay the menus use (dev arguments only: `-ToyMenuIdle <seconds>` lengthens it, to take a still picture of the open menu).
    static var menuDelay: Duration { let v = DevArgs.enabled ? UserDefaults.standard.double(forKey: "ToyMenuIdle") : 0; return v > 0 ? .milliseconds(Int(v * 1000)) : toyMenuDelay }
    private var task: Task<Void, Never>?
    private(set) var held = false
    private let delay: Duration
    var close: () -> Void = {}
    init(delay: Duration? = nil) { self.delay = delay ?? IdleCloser.menuDelay }
    var isArmed: Bool { task != nil }
    /// (Re)start the countdown (the menu just appeared, or a touch just ended).
    func arm() {
        task?.cancel(); task = nil
        guard !held else { return }
        task = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.task = nil
            self.close()
        }
    }
    func touchBegan() { held = true; task?.cancel(); task = nil }
    func touchEnded() { held = false; arm() }
    /// A touch that changed something but is not tracked as held (e.g. a button press): restart.
    func poke() { arm() }
    func cancel() { task?.cancel(); task = nil; held = false }
}

struct ToyMenuAutoClose: ViewModifier {
    let enabled: Bool
    let close: () -> Void
    @State private var closer = IdleCloser()
    @GestureState private var touching = false
    func body(content: Content) -> some View {
        content
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($touching) { _, s, _ in s = true }, including: enabled ? .all : .none)
            .onChange(of: touching) { _, t in if enabled { t ? closer.touchBegan() : closer.touchEnded() } }
            .onAppear { guard enabled else { return }; closer.close = close; closer.arm() }
            .onDisappear { closer.cancel() }
    }
}

extension View {
    /// The toy menu closes itself after 1.5 s with no touch (`enabled` false: no effect).
    func toyMenuAutoClose(enabled: Bool = true, close: @escaping () -> Void) -> some View { modifier(ToyMenuAutoClose(enabled: enabled, close: close)) }
}
