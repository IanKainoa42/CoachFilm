import PencilKit
import SwiftUI

struct ToolPaletteView: View {
    @Binding var selectedTool: DrawingTool
    @Binding var isDrawingEnabled: Bool
    let onClear: () -> Void

    @State private var showShapes: Bool = false

    var body: some View {
        HStack(spacing: 14) {
            drawToggle

            Divider().frame(height: 28).background(Color.white.opacity(0.2))

            toolButton(.yellowPen, label: "Pen", color: .yellow, systemImage: "pencil.tip")
            toolButton(.cyanHighlighter, label: "Highlight", color: .cyan, systemImage: "highlighter")
            toolButton(.redPen, label: "Red", color: .red, systemImage: "pencil.tip")
            toolButton(.eraser, label: "Erase", color: .white, systemImage: "eraser")

            shapesButton

            Button(action: onClear) {
                Label("Clear", systemImage: "trash")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 22, weight: .semibold))
                    .frame(width: 56, height: 56)
                    .foregroundStyle(.white)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
            .accessibilityLabel("Clear canvas")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.black.opacity(0.55), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.1), lineWidth: 1))
    }

    private var drawToggle: some View {
        Button {
            isDrawingEnabled.toggle()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: isDrawingEnabled ? "scribble.variable" : "hand.tap")
                    .font(.system(size: 22, weight: .semibold))
                Text(isDrawingEnabled ? "Draw" : "Off")
                    .font(.caption2)
            }
            .frame(width: 56, height: 56)
            .foregroundStyle(isDrawingEnabled ? .green : .white.opacity(0.7))
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isDrawingEnabled ? Color.green.opacity(0.18) : Color.white.opacity(0.08))
            )
        }
        .accessibilityLabel("Toggle drawing mode")
    }

    private func toolButton(_ tool: DrawingTool, label: String, color: Color, systemImage: String) -> some View {
        let isSelected = selectedTool == tool && isDrawingEnabled
        return Button {
            selectedTool = tool
            if !isDrawingEnabled { isDrawingEnabled = true }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .semibold))
                Text(label)
                    .font(.caption2)
            }
            .frame(width: 56, height: 56)
            .foregroundStyle(isSelected ? color : .white.opacity(0.85))
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? color.opacity(0.22) : Color.white.opacity(0.08))
            )
        }
        .accessibilityLabel(label)
    }

    private var shapesButton: some View {
        let activeShape = selectedTool.shapeTool
        let isSelected = activeShape != nil && isDrawingEnabled
        return Button {
            showShapes = true
        } label: {
            VStack(spacing: 2) {
                Image(systemName: activeShape?.systemImage ?? "square.on.circle")
                    .font(.system(size: 22, weight: .semibold))
                Text(activeShape?.displayName ?? "Shapes")
                    .font(.caption2)
                    .lineLimit(1)
            }
            .frame(width: 64, height: 56)
            .foregroundStyle(isSelected ? .orange : .white.opacity(0.85))
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.orange.opacity(0.22) : Color.white.opacity(0.08))
            )
        }
        .accessibilityLabel("Shape tools")
        .popover(isPresented: $showShapes, arrowEdge: .top) {
            ShapesPopover(
                selectedTool: $selectedTool,
                isDrawingEnabled: $isDrawingEnabled,
                onPick: { showShapes = false }
            )
        }
    }
}

private struct ShapesPopover: View {
    @Binding var selectedTool: DrawingTool
    @Binding var isDrawingEnabled: Bool
    let onPick: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(ShapeTool.allCases) { tool in
                Button {
                    selectedTool = .shape(tool)
                    if !isDrawingEnabled { isDrawingEnabled = true }
                    onPick()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: tool.systemImage)
                            .frame(width: 22)
                        Text(tool.displayName)
                            .font(.body)
                        Spacer()
                        if selectedTool == .shape(tool) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.orange)
                        }
                    }
                    .frame(minWidth: 200)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                if tool != ShapeTool.allCases.last {
                    Divider()
                }
            }
        }
        .presentationCompactAdaptation(.popover)
    }
}
