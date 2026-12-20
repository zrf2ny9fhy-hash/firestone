import SwiftUI

struct ConstructedRankingView: View {
    @EnvironmentObject private var backend: ConstructedRankingBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                filterMenu($backend.format, backend.formatOptions, 105)
                filterMenu($backend.category, backend.categoryOptions, 135)
                filterMenu($backend.grouping, backend.groupingOptions, 120)
                filterMenu($backend.timeRange, backend.timeOptions, 120)
                Image(systemName: "questionmark.circle").foregroundStyle(FS.accent.opacity(0.8)).font(.system(size: 17))
                Spacer()
            }
            if backend.isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(backend.summaryText).font(.system(size: 13)).foregroundStyle(FS.textDim)
                        RankChartView(points: backend.displayedPoints, axisLabels: backend.axisLabels)
                            .frame(height: 650)
                            .padding(8)
                            .background(FS.surface.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(FS.line.opacity(0.5), lineWidth: 1))
                        Text("Ranked progression grouped by day · UI-only mock data")
                            .font(.system(size: 11)).foregroundStyle(FS.textDim)
                    }
                    .padding(.bottom, 16)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func filterMenu(_ selection: Binding<String>, _ options: [String], _ width: CGFloat) -> some View {
        Menu {
            ForEach(options, id: \.self) { option in Button(option) { selection.wrappedValue = option } }
        } label: {
            HStack(spacing: 12) {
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

struct RankChartView: View {
    let points: [RankSnapshot]
    let axisLabels: [String]

    var body: some View {
        Canvas { context, size in
            guard points.count > 1 else { return }
            let left: CGFloat = 80, right: CGFloat = 18, top: CGFloat = 16, bottom: CGFloat = 44
            let plot = CGRect(x: left, y: top, width: max(10, size.width - left - right), height: max(10, size.height - top - bottom))
            let lineColor = Color(hex: 0xc56abb)

            // horizontal grade grid + Y labels
            for i in 0..<axisLabels.count {
                let y = plot.maxY - CGFloat(i) / CGFloat(axisLabels.count - 1) * plot.height
                var grid = Path()
                grid.move(to: CGPoint(x: plot.minX, y: y))
                grid.addLine(to: CGPoint(x: plot.maxX, y: y))
                context.stroke(grid, with: .color(FS.line.opacity(0.55)), lineWidth: 0.7)
                var yLabel = context.resolve(Text(axisLabels[i]).font(.system(size: 12)))
                yLabel.shading = .color(FS.textBright)
                context.draw(yLabel, at: CGPoint(x: plot.minX - 8, y: y), anchor: .trailing)
            }

            // X labels: one per week
            let step = max(1, (points.count - 1) / 13)
            for i in stride(from: 0, to: points.count, by: step) {
                let x = plot.minX + CGFloat(i) / CGFloat(points.count - 1) * plot.width
                var xLabel = context.resolve(Text(points[i].label).font(.system(size: 10)))
                xLabel.shading = .color(FS.textBright)
                context.draw(xLabel, at: CGPoint(x: x, y: plot.maxY + 8), anchor: .top)
            }

            func pointAt(_ i: Int) -> CGPoint {
                let x = plot.minX + CGFloat(i) / CGFloat(points.count - 1) * plot.width
                let norm = min(1, max(0, points[i].value / Double(axisLabels.count - 1)))
                return CGPoint(x: x, y: plot.maxY - CGFloat(norm) * plot.height)
            }

            var line = Path()
            line.move(to: pointAt(0))
            for i in 1..<points.count { line.addLine(to: pointAt(i)) }

            var area = line
            area.addLine(to: CGPoint(x: pointAt(points.count - 1).x, y: plot.maxY))
            area.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(
                Gradient(colors: [lineColor.opacity(0.52), lineColor.opacity(0.15)]),
                startPoint: CGPoint(x: 0, y: plot.minY), endPoint: CGPoint(x: 0, y: plot.maxY)))
            context.stroke(line, with: .color(lineColor), lineWidth: 1.6)

            for i in stride(from: 0, to: points.count, by: max(1, points.count / 24)) {
                let p = pointAt(i)
                let dot = Path(ellipseIn: CGRect(x: p.x - 1.6, y: p.y - 1.6, width: 3.2, height: 3.2))
                context.fill(dot, with: .color(lineColor))
            }
        }
    }
}
