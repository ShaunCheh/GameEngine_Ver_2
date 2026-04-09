//
//  InputQueue.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import Foundation

@MainActor
final class InputQueue {
    private var pendingEvents: [RawInputEvent] = []

    func enqueue(_ event: RawInputEvent) {
        pendingEvents.append(event)
    }

    func drainPendingEvents() -> [RawInputEvent] {
        let drainedEvents = pendingEvents
        pendingEvents.removeAll(keepingCapacity: true)
        return drainedEvents
    }

    func clear() {
        pendingEvents.removeAll(keepingCapacity: true)
    }
}
