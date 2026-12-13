import Foundation

/// Delivers one wall-clock date per tick to all active readouts.
@MainActor
final class LiveClock {
    static let shared = LiveClock()

    private var observers: [UUID: (Date) -> Void] = [:]
    private(set) var timer: Timer?

    func addObserver(_ update: @escaping (Date) -> Void) -> UUID {
        let id = UUID()
        observers[id] = update
        if timer == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.tick()
                }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        return id
    }

    func removeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
        if observers.isEmpty {
            timer?.invalidate()
            timer = nil
        }
    }

    private func tick() {
        let now = Date()
        for id in Array(observers.keys) {
            observers[id]?(now)
        }
    }
}
