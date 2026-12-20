import SwiftUI

struct BattlegroundsRatingView: View {
    @EnvironmentObject private var backend: BattlegroundsRatingBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                menu($backend.grouping, backend.groupingOptions, 160)
                menu($backend.timeRange, backend.timeOptions, 135)
                Spacer()
                Text(backend.peakLabel).font(.system(size: 12)).foregroundStyle(FS.textDim)
                Text(backend.currentLabel).font(.system(size: 12, weight: .semibold)).foregroundStyle(FS.accent)
            }
            Text("MMR / Matches").font(.system(size: 12)).foregroundStyle(FS.textDim)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                ScrollView {
                    BGMMRChartView(points: backend.displayedPoints, maxRating: backend.maxRating)
                        .frame(height: 660).padding(.bottom, 18)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func menu(_ selection: Binding<String>, _ options: [String], _ width: CGFloat) -> some View {
        Menu {
            ForEach(options, id: \.self) { option in Button(option) { selection.wrappedValue = option } }
        } label: {
            HStack(spacing: 10) {
                Text(selection.wrappedValue).font(.system(size: 13)).foregroundStyle(FS.textBright).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "triangle.fill").font(.system(size: 6)).rotationEffect(.degrees(180)).foregroundStyle(FS.accent)
            }
            .padding(.horizontal, 10).frame(width: width, height: 30)
            .background(FS.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.lineStrong, lineWidth: 1))
        }.menuStyle(.borderlessButton).fixedSize()
    }
}

private struct BGMMRChartView: View {
    let points: [Int]
    let maxRating: Int

    var body: some View {
        Canvas { context, size in
            guard points.count > 1 else { return }
            let left: CGFloat = 60, right: CGFloat = 16, top: CGFloat = 8, bottom: CGFloat = 30
            let plot = CGRect(x: left, y: top, width: max(10, size.width - left - right), height: max(10, size.height - top - bottom))
            let lineColor = Color(hex: 0xc879c4)
            for i in 0...10 {
                let value = maxRating - i * 500
                let y = plot.minY + CGFloat(i) / 10 * plot.height
                var grid = Path(); grid.move(to: CGPoint(x: plot.minX, y: y)); grid.addLine(to: CGPoint(x: plot.maxX, y: y))
                context.stroke(grid, with: .color(FS.line.opacity(0.45)), lineWidth: 0.7)
                var label = context.resolve(Text("\(value)").font(.system(size: 11)))
                label.shading = .color(FS.textBright)
                context.draw(label, at: CGPoint(x: plot.minX - 7, y: y), anchor: .trailing)
            }
            let strideN = max(1, points.count / 13)
            for i in stride(from: 0, to: points.count, by: strideN) {
                let x = plot.minX + CGFloat(i) / CGFloat(points.count - 1) * plot.width
                var grid = Path(); grid.move(to: CGPoint(x: x, y: plot.minY)); grid.addLine(to: CGPoint(x: x, y: plot.maxY))
                context.stroke(grid, with: .color(FS.line.opacity(0.25)), lineWidth: 0.5)
                var label = context.resolve(Text("\(i + 1)").font(.system(size: 10)))
                label.shading = .color(FS.textDim)
                context.draw(label, at: CGPoint(x: x, y: plot.maxY + 9), anchor: .top)
            }
            func pointAt(_ i: Int) -> CGPoint {
                let x = plot.minX + CGFloat(i) / CGFloat(points.count - 1) * plot.width
                let y = plot.maxY - CGFloat(points[i]) / CGFloat(maxRating) * plot.height
                return CGPoint(x: x, y: y)
            }
            var line = Path(); line.move(to: pointAt(0))
            for i in 1..<points.count { line.addLine(to: pointAt(i)) }
            var area = line
            area.addLine(to: CGPoint(x: pointAt(points.count - 1).x, y: plot.maxY))
            area.addLine(to: CGPoint(x: plot.minX, y: plot.maxY)); area.closeSubpath()
            context.fill(area, with: .linearGradient(
                Gradient(colors: [lineColor.opacity(0.40), lineColor.opacity(0.10)]),
                startPoint: CGPoint(x: 0, y: plot.minY), endPoint: CGPoint(x: 0, y: plot.maxY)))
            context.stroke(line, with: .color(lineColor), lineWidth: 1.5)
        }
    }
}
