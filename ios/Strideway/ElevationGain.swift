import Foundation

/// Android's distance-windowed height estimator. A segment break keeps total gain but drops its reference.
struct ElevationGain {
    private var window: [(distance: Double, height: Double)] = []
    private var first = 0
    private var sum = 0.0
    private var reference: Double?
    private(set) var gain = 0.0

    mutating func resetWindow() {
        window.removeAll(keepingCapacity: true)
        first = 0
        sum = 0
        reference = nil
    }

    mutating func add(distance: Double, height: Double) {
        guard distance.isFinite && height.isFinite else { return }
        window.append((distance, height))
        sum += height
        while first + 1 < window.count && distance - window[first].distance > 100 {
            sum -= window[first].height
            first += 1
        }
        if first > 256 && first > window.count / 2 {
            window.removeFirst(first)
            first = 0
        }
        let mean = sum / Double(window.count - first)
        if let reference {
            let delta = mean - reference
            if delta >= 3 { gain += delta - 3; self.reference = mean - 3 }
            else if delta <= -3 { self.reference = mean + 3 }
        } else { reference = mean }
    }
}
