import SwiftUI

/// Multi-touch overlay: floating analog stick on one side, fire and restart on
/// the other, pause at the top. Writes straight into InputHub's touch state.
struct TouchControls: View {
    let input: InputHub
    let onPause: () -> Void
    @ObservedObject private var settings = AppSettings.shared
    @State private var stickOrigin: CGPoint?
    @State private var stickKnob: CGSize = .zero
    @State private var firing = false

    private var radius: CGFloat { 56 * settings.controlScale }

    var body: some View {
        GeometryReader { geo in
            let leftStick = !settings.swapSides
            ZStack {
                // stick zone: half of the screen
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: geo.size.width / 2, height: geo.size.height)
                    .position(x: leftStick ? geo.size.width / 4 : geo.size.width * 3 / 4, y: geo.size.height / 2)
                    .gesture(stickGesture)
                if let o = stickOrigin {
                    Circle().strokeBorder(.white.opacity(0.35), lineWidth: 2)
                        .frame(width: radius * 2, height: radius * 2)
                        .position(o)
                    Circle().fill(.white.opacity(0.55))
                        .frame(width: radius * 0.9, height: radius * 0.9)
                        .position(x: o.x + stickKnob.width, y: o.y + stickKnob.height)
                } else {
                    Circle().strokeBorder(.white.opacity(0.18), lineWidth: 2)
                        .frame(width: radius * 2, height: radius * 2)
                        .position(x: leftStick ? 110 * settings.controlScale + geo.safeAreaInsets.leading : geo.size.width - 110 * settings.controlScale,
                                  y: geo.size.height - 100 * settings.controlScale)
                        .allowsHitTesting(false)
                }
                // buttons
                let bx = leftStick ? geo.size.width - 90 * settings.controlScale : 90 * settings.controlScale
                let by = geo.size.height - 90 * settings.controlScale
                holdButton(symbol: "scope", size: 84, active: firing)
                    .accessibilityIdentifier("fire")
                    .position(x: bx, y: by)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { _ in if !firing { firing = true; input.touchFire = true } }
                        .onEnded { _ in firing = false; input.touchFire = false })
                holdButton(symbol: "arrow.counterclockwise", size: 52, active: false)
                    .position(x: bx + (leftStick ? -86 : 86) * settings.controlScale, y: by + 18 * settings.controlScale)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { _ in input.touchRestart = true }
                        .onEnded { _ in input.touchRestart = false })
                Button(action: onPause) {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 40, height: 40)
                        .background(.white.opacity(0.14), in: Circle())
                }
                .foregroundStyle(.white)
                .accessibilityIdentifier("pause")
                .accessibilityLabel("Jeda")
                .position(x: geo.size.width / 2, y: 28)
            }
            .coordinateSpace(name: "controls")
            .opacity(settings.controlOpacity)
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func holdButton(symbol: String, size: CGFloat, active: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.36 * settings.controlScale, weight: .semibold))
            .frame(width: size * settings.controlScale, height: size * settings.controlScale)
            .background(.white.opacity(active ? 0.38 : 0.16), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.3)))
            .foregroundStyle(.white)
    }

    private var stickGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("controls"))
            .onChanged { v in
                if stickOrigin == nil { stickOrigin = v.startLocation }
                guard let o = stickOrigin else { return }
                var dx = v.location.x - o.x, dy = v.location.y - o.y
                let len = (dx * dx + dy * dy).squareRoot()
                if len > radius { dx *= radius / len; dy *= radius / len }
                stickKnob = CGSize(width: dx, height: dy)
                input.touchStick = CGVector(dx: dx / radius, dy: dy / radius)
            }
            .onEnded { _ in
                stickOrigin = nil
                stickKnob = .zero
                input.touchStick = .zero
            }
    }
}
