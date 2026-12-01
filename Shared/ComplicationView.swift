import SwiftUI
import WidgetKit

struct HealthPanel: View {
    let data: HealthSnapshot
    @Environment(\.widgetRenderingMode) private var renderingMode
    private let orange = Color(red: 1, green: 0.39, blue: 0)
    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 240
            let leftWidth = geometry.size.width * 0.38
            HStack(spacing: compact ? 5 : 10) {
                VStack(spacing: 0) {
                    metric("figure.walk", .green, data.steps, "steps", compact)
                    Spacer(minLength: 2)
                    metric("waveform.path.ecg", .pink, data.hrv, "ms", compact)
                    Spacer(minLength: 2)
                    metric("flame.fill", orange, data.energy, "kcal", compact)
                }.frame(width: leftWidth)
                Rectangle().fill(.gray.opacity(0.45)).frame(width: 0.5)
                DistancePlot(data: data, orange: orange)
            }.padding(.vertical, 2).foregroundStyle(.white).monospacedDigit().privacySensitive()
        }
    }
    private func metric(_ symbol: String, _ color: Color, _ value: Double?, _ unit: String, _ compact: Bool) -> some View {
        HStack(spacing: compact ? 1 : 4) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 17 : 25, weight: .semibold))
                .foregroundStyle(renderingMode == .fullColor ? color : .white)
                .frame(width: compact ? 18 : 29)
            Text(value.map { $0.formatted(.number.grouping(.never).precision(.fractionLength(0))) } ?? "—")
                .font(.system(size: compact ? 13 : 21, weight: .semibold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, alignment: .center)
            Text(unit).font(.system(size: compact ? 7 : 10))
                .foregroundStyle(.gray).fixedSize(horizontal: true, vertical: false)
                .frame(width: compact ? 19 : 28, alignment: .center)
        }
        .accessibilityLabel("\(unit == "steps" ? "Steps" : unit == "ms" ? "Heart rate variability" : "Resting energy"): \(value.map { String(Int($0)) } ?? "Unavailable") \(unit)")
    }
}

struct DistancePlot: View {
    let data: HealthSnapshot
    let orange: Color
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    private var activeColor: Color { mode == .fullColor ? orange : .white }
    // Accented/night rendering recolors opaque black fills too, obscuring the label.
    @ViewBuilder private var labelBackground: some View {
        if mode == .fullColor && !isLuminanceReduced { Color.black }
    }
    var body: some View {
        GeometryReader { g in
            let width = max(1, g.size.width)
            let height = max(1, g.size.height - 11)
            let labelSize: CGFloat = width < 160 ? 9 : 12
            let size = CGSize(width: width, height: height)
            let maximum = max(1, ceil(max(data.today.last?.km ?? 0, data.average.last?.km ?? 0) * 1.1))
            ZStack(alignment: .topLeading) {
                plot(size: size, maximum: maximum)
                Text("\(Int(maximum)) km")
                    .foregroundStyle(.gray)
                    .padding(.horizontal, 2).background { labelBackground }
                    .offset(x: 3, y: 2)
                if let last = data.today.last {
                    let y = height * (1 - last.km / maximum)
                    Text(last.km.formatted(.number.precision(.fractionLength(2))))
                        .foregroundStyle(activeColor)
                        .fontWeight(.semibold)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 2).background { labelBackground }
                        .offset(x: 3, y: max(labelSize + 6, min(height - labelSize - 2, y - labelSize / 2)))
                } else {
                    Text("—").foregroundStyle(.gray)
                        .padding(.horizontal, 2).background { labelBackground }
                        .offset(x: 3, y: height / 2)
                }
                ForEach([0, 6, 12, 18, 24], id: \.self) { hour in
                    Text("\(hour)")
                        .font(.system(size: width < 100 ? 7 : 8))
                        .foregroundStyle(.gray)
                        .position(x: Double(hour) / 24 * width, y: height + 7)
                }
            }.font(.system(size: labelSize))
        }
        .accessibilityLabel("Walking and running distance. Today \(data.today.last?.km.formatted() ?? "unavailable") kilometers. Full-day average \(data.average.last?.km.formatted() ?? "unavailable") kilometers.")
    }
    private func plot(size: CGSize, maximum: Double) -> some View {
        ZStack(alignment: .topLeading) {
            Path { p in
                for fraction in [0.0, 0.5, 1.0] {
                    p.move(to: CGPoint(x: 0, y: size.height * fraction))
                    p.addLine(to: CGPoint(x: size.width, y: size.height * fraction))
                }
                for hour in [0.0, 6, 12, 18, 24] {
                    p.move(to: CGPoint(x: size.width * hour / 24, y: 0))
                    p.addLine(to: CGPoint(x: size.width * hour / 24, y: size.height))
                }
            }.stroke(.gray.opacity(0.3), lineWidth: 0.5)
            curve(data.average, size: size, maximum: maximum).stroke(.gray, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
            if let last = data.today.last {
                let x = last.hour / 24 * size.width
                let y = size.height * (1 - last.km / maximum)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: x, y: y))
                }.stroke(activeColor.opacity(0.8), style: StrokeStyle(lineWidth: 0.6, dash: [2, 2]))
                Circle().fill(activeColor).frame(width: 3, height: 3).position(x: x, y: y)
            }
            curve(data.today, size: size, maximum: maximum).stroke(activeColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            if data.today.isEmpty && data.average.isEmpty {
                Text("Open app").font(.system(size: 8)).frame(width: size.width, height: size.height)
            } else if data.average.isEmpty {
                Text("No history").font(.system(size: 7)).foregroundStyle(.gray).frame(width: size.width, height: size.height)
            }
        }.frame(width: size.width, height: size.height)
    }
    private func curve(_ points: [DistancePoint], size: CGSize, maximum: Double) -> Path {
        Path { path in
            for (index, point) in points.enumerated() {
                let position = CGPoint(x: min(24, max(0, point.hour)) / 24 * size.width, y: size.height * (1 - point.km / maximum))
                if index == 0 { path.move(to: position) } else { path.addLine(to: position) }
            }
        }
    }
}
