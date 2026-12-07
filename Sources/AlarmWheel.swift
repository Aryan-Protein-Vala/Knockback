import AppKit
import SwiftUI

struct AlarmWheel: NSViewRepresentable {
    struct Option: Equatable {
        let value: Int
        let title: String
    }

    let title: String
    let options: [Option]
    @Binding var selection: Int
    var wraps = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> WheelView { WheelView() }

    func updateNSView(_ view: WheelView, context: Context) {
        view.configure(title: title, options: options, selection: selection, wraps: wraps,
                       reduceMotion: reduceMotion) { value in
            if selection != value { selection = value }
        }
    }

    final class WheelView: NSView {
        private static let rowHeight: CGFloat = 35
        private var options: [Option] = []
        private var position: CGFloat = 0
        private var selectedIndex = 0
        private var wraps = false
        private var reduceMotion = false
        private var change: ((Int) -> Void)?
        private var settle: Timer?
        private var animation: Timer?
        private var downPoint: CGPoint = .zero
        private var lastPoint: CGPoint = .zero
        private var lastDragTime: TimeInterval = 0
        private var velocity: CGFloat = 0
        private var dragging = false

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            clipsToBounds = true
            setAccessibilityElement(true)
            setAccessibilityRole(.incrementor)
        }

        required init?(coder: NSCoder) { super.init(coder: coder) }

        deinit {
            settle?.invalidate()
            animation?.invalidate()
        }

        func configure(title: String, options: [Option], selection: Int, wraps: Bool, reduceMotion: Bool,
                       change: @escaping (Int) -> Void) {
            self.change = change
            setAccessibilityLabel(title)
            guard let index = options.firstIndex(where: { $0.value == selection }) else { return }
            let replacedOptions = self.options != options || self.wraps != wraps
            if replacedOptions || index != selectedIndex {
                cancelMotion()
                self.options = options
                self.wraps = wraps
                position = CGFloat(index)
                selectedIndex = index
                setAccessibilityValue(options[index].title)
                needsDisplay = true
            }
            if reduceMotion && !self.reduceMotion && animation != nil {
                snap(to: position.rounded(), animated: false)
            }
            self.reduceMotion = reduceMotion
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            guard !options.isEmpty else { return }

            let middle = bounds.midY
            let centered = Int(position.rounded())
            for row in (centered - 3)...(centered + 3) {
                guard wraps || options.indices.contains(row) else { continue }
                let distance = CGFloat(row) - position
                let curve = max(0, cos(distance * 0.40))
                let opacity = max(0, 1 - abs(distance) * 0.32)
                guard opacity > 0 else { continue }
                let text = options[index(for: row)].title as NSString
                let pointSize = 14 + 13 * curve
                let weight: NSFont.Weight = abs(distance) < 0.5 ? .semibold : .regular
                let font = NSFont.monospacedDigitSystemFont(ofSize: pointSize, weight: weight)
                let measuredWidth = text.size(withAttributes: [.font: font]).width
                let fittedSize = max(11, pointSize * min(1, (bounds.width - 10) / max(1, measuredWidth)))
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: fittedSize == pointSize ? font : NSFont.monospacedDigitSystemFont(ofSize: fittedSize, weight: weight),
                    .foregroundColor: NSColor(calibratedRed: 0.965, green: 0.948, blue: 0.914, alpha: opacity)
                ]
                let size = text.size(withAttributes: attributes)
                let y = middle + sin(distance * 0.40) * (Self.rowHeight / sin(0.40))
                text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: y - size.height / 2),
                          withAttributes: attributes)
            }

            if window?.firstResponder === self {
                NSColor(calibratedRed: 0.98, green: 0.57, blue: 0.46, alpha: 1).setStroke()
                let focus = NSBezierPath(roundedRect: bounds.insetBy(dx: 3, dy: 3), xRadius: 7, yRadius: 7)
                focus.lineWidth = 2
                focus.stroke()
            }
        }

        override func becomeFirstResponder() -> Bool {
            needsDisplay = true
            return super.becomeFirstResponder()
        }

        override func resignFirstResponder() -> Bool {
            needsDisplay = true
            return super.resignFirstResponder()
        }

        override func scrollWheel(with event: NSEvent) {
            let delta = event.scrollingDeltaY
            guard !options.isEmpty, delta != 0, abs(delta) > abs(event.scrollingDeltaX) else {
                super.scrollWheel(with: event)
                return
            }
            cancelMotion()
            let distance = event.hasPreciseScrollingDeltas ? delta / Self.rowHeight : delta
            move(to: position - distance)
            let delay = event.momentumPhase.contains(.ended) ? 0.015 : 0.095
            let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.snap(to: self.position.rounded())
                }
            }
            settle = timer
            RunLoop.main.add(timer, forMode: .common)
        }

        override func mouseDown(with event: NSEvent) {
            guard !options.isEmpty else { return }
            window?.makeFirstResponder(self)
            cancelMotion()
            let point = convert(event.locationInWindow, from: nil)
            downPoint = point
            lastPoint = point
            lastDragTime = event.timestamp
            velocity = 0
            dragging = false
        }

        override func mouseDragged(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            guard dragging || abs(point.y - downPoint.y) > 2 else { return }
            dragging = true
            let change = (lastPoint.y - point.y) / Self.rowHeight
            let seconds = max(1.0 / 120, event.timestamp - lastDragTime)
            velocity = velocity * 0.4 + change / seconds * 0.6
            move(to: position + change)
            lastPoint = point
            lastDragTime = event.timestamp
        }

        override func mouseUp(with event: NSEvent) {
            if dragging {
                let timeSinceLastMove = event.timestamp - lastDragTime
                let coast = !reduceMotion && timeSinceLastMove < 0.12 ? min(5, max(-5, velocity * 0.14)) : 0
                snap(to: (position + coast).rounded())
            } else {
                let point = convert(event.locationInWindow, from: nil)
                let fraction = max(-0.99, min(0.99, (point.y - bounds.midY) * sin(0.40) / Self.rowHeight))
                snap(to: (position + asin(fraction) / 0.40).rounded())
            }
            dragging = false
        }

        override func keyDown(with event: NSEvent) {
            switch event.keyCode {
            case 126: _ = step(by: -1) // Up
            case 125: _ = step(by: 1)  // Down
            case 116: _ = step(by: -5) // Page Up
            case 121: _ = step(by: 5)  // Page Down
            case 115: snap(to: 0)
            case 119: snap(to: CGFloat(options.count - 1))
            case 123: window?.selectPreviousKeyView(self)
            case 124: window?.selectNextKeyView(self)
            default: super.keyDown(with: event)
            }
        }

        override func accessibilityPerformIncrement() -> Bool { step(by: 1) }
        override func accessibilityPerformDecrement() -> Bool { step(by: -1) }

        private func step(by count: Int) -> Bool {
            guard !options.isEmpty else { return false }
            let target = limit(position.rounded() + CGFloat(count))
            guard target != position.rounded() else { return false }
            snap(to: target, animated: false)
            return true
        }

        private func snap(to target: CGFloat, animated: Bool = true) {
            cancelMotion()
            guard !options.isEmpty else { return }
            let destination = limit(target)
            let start = position
            guard animated, !reduceMotion, abs(destination - start) > 0.02 else {
                finish(at: destination)
                return
            }
            let duration = min(0.29, 0.13 + Double(abs(destination - start)) * 0.025)
            let began = ProcessInfo.processInfo.systemUptime
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated {
                    guard let self else { timer.invalidate(); return }
                    let elapsed = (ProcessInfo.processInfo.systemUptime - began) / duration
                    if elapsed >= 1 {
                        self.finish(at: destination)
                        timer.invalidate()
                        self.animation = nil
                    } else {
                        let eased = 1 - pow(1 - elapsed, 3)
                        self.move(to: start + (destination - start) * eased)
                    }
                }
            }
            animation = timer
            RunLoop.main.add(timer, forMode: .common)
        }

        private func move(to target: CGFloat) {
            guard !options.isEmpty else { return }
            position = limit(target)
            let visibleIndex = index(for: Int(position.rounded()))
            if visibleIndex != selectedIndex {
                selectedIndex = visibleIndex
                let option = options[visibleIndex]
                setAccessibilityValue(option.title)
                NSAccessibility.post(element: self, notification: .valueChanged)
                change?(option.value)
            }
            needsDisplay = true
        }

        private func finish(at target: CGFloat) {
            move(to: CGFloat(index(for: Int(target.rounded()))))
        }

        private func cancelMotion() {
            settle?.invalidate()
            settle = nil
            animation?.invalidate()
            animation = nil
        }

        private func limit(_ value: CGFloat) -> CGFloat {
            wraps ? value : min(CGFloat(options.count - 1), max(0, value))
        }

        private func index(for row: Int) -> Int {
            (row % options.count + options.count) % options.count
        }
    }
}
