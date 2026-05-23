import PencilKit
import SwiftUI

struct ToolPaletteView: View {
    @Binding var selectedTool: DrawingTool
    @Binding var isDrawingEnabled: Bool
    @Binding var isLiveMode: Bool
    let onClear: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var isExpanded: Bool = false
    @State private var showShapes: Bool = false
    @State private var showColors: Bool = false
    
    // Default colors for the picker
    private let colors: [UIColor] = [
        .systemYellow, .systemRed, .systemBlue, .systemGreen, .systemOrange, .systemPurple, .white, .black
    ]

    var body: some View {
        if sizeClass == .compact {
            compactView
        } else {
            regularView
        }
    }

    private var regularView: some View {
        HStack(spacing: 14) {
            drawToggle

            Divider().frame(height: 28).background(Color.white.opacity(0.2))

            liveModeToggle

            Divider().frame(height: 28).background(Color.white.opacity(0.2))

            colorPickerButton
            
            toolButton(.pen(currentColor), label: "Pen", color: Color(currentColor), systemImage: "pencil.tip")
            toolButton(.highlighter(currentColor), label: "Highlight", color: Color(currentColor), systemImage: "highlighter")
            toolButton(.eraser, label: "Erase", color: .white, systemImage: "eraser")

            shapesButton

            Button(action: onClear) {
                Label("Clear All", systemImage: "trash.fill")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 22, weight: .semibold))
                    .frame(width: 56, height: 56)
                    .foregroundStyle(.white)
                    .background(Color.red.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
            }
            .accessibilityLabel("Clear all annotations")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.black.opacity(0.55), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.1), lineWidth: 1))
    }

    private var compactView: some View {
        VStack(alignment: .trailing, spacing: 12) {
            if isExpanded {
                VStack(spacing: 12) {
                    colorPickerButton
                    toolButton(.pen(currentColor), label: "Pen", color: Color(currentColor), systemImage: "pencil.tip")
                    toolButton(.eraser, label: "Erase", color: .white, systemImage: "eraser")
                    shapesButton
                    liveModeToggle
                    drawToggle
                    Button(action: onClear) {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .foregroundStyle(.white)
                            .background(Color.red.opacity(0.3), in: Circle())
                    }
                }
                .padding(8)
                .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 24))
                .transition(.scale.combined(with: .opacity))
            }

            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    isExpanded.toggle()
                }
            } label: {
                Image(systemName: isExpanded ? "xmark" : (isDrawingEnabled ? "scribble.variable" : "hand.tap"))
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 60, height: 60)
                    .background(isLiveMode ? Color.orange : Color.blue, in: Circle())
                    .shadow(radius: 4)
            }
        }
    }

    private var currentColor: UIColor {
        selectedTool.inkColor ?? .systemYellow
    }

    private var colorPickerButton: some View {
        Button {
            showColors = true
        } label: {
            Circle()
                .fill(Color(currentColor))
                .frame(width: 32, height: 32)
                .overlay(Circle().stroke(Color.white, lineWidth: 2))
                .frame(width: sizeClass == .compact ? 44 : 56, height: sizeClass == .compact ? 44 : 56)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
        .popover(isPresented: $showColors) {
            ColorPickerGrid(selectedColor: currentColor) { color in
                if case .pen = selectedTool {
                    selectedTool = .pen(color)
                } else if case .highlighter = selectedTool {
                    selectedTool = .highlighter(color)
                } else {
                    selectedTool = .pen(color) // Default to pen if current is eraser/shape
                }
                showColors = false
            }
        }
    }

    private var drawToggle: some View {
        Button {
            isDrawingEnabled.toggle()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: isDrawingEnabled ? "scribble.variable" : "hand.tap")
                    .font(.system(size: 22, weight: .semibold))
                if sizeClass != .compact {
                    Text(isDrawingEnabled ? "Draw" : "Off")
                        .font(.caption2)
                }
            }
            .frame(width: sizeClass == .compact ? 44 : 56, height: sizeClass == .compact ? 44 : 56)
            .foregroundStyle(isDrawingEnabled ? .green : .white.opacity(0.7))
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isDrawingEnabled ? Color.green.opacity(0.18) : Color.white.opacity(0.08))
            )
        }
    }

    private var liveModeToggle: some View {
        Button {
            isLiveMode.toggle()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: isLiveMode ? "flame.fill" : "flame")
                    .font(.system(size: 22, weight: .semibold))
                if sizeClass != .compact {
                    Text("Live")
                        .font(.caption2)
                }
            }
            .frame(width: sizeClass == .compact ? 44 : 56, height: sizeClass == .compact ? 44 : 56)
            .foregroundStyle(isLiveMode ? .orange : .white.opacity(0.7))
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isLiveMode ? Color.orange.opacity(0.18) : Color.white.opacity(0.08))
            )
        }
    }

    private func toolButton(_ tool: DrawingTool, label: String, color: Color, systemImage: String) -> some View {
        let isSelected: Bool
        switch (selectedTool, tool) {
        case (.pen, .pen): isSelected = isDrawingEnabled
        case (.highlighter, .highlighter): isSelected = isDrawingEnabled
        case (.eraser, .eraser): isSelected = isDrawingEnabled
        default: isSelected = false
        }
        
        return Button {
            selectedTool = tool
            if !isDrawingEnabled { isDrawingEnabled = true }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .semibold))
                if sizeClass != .compact {
                    Text(label)
                        .font(.caption2)
                }
            }
            .frame(width: sizeClass == .compact ? 44 : 56, height: sizeClass == .compact ? 44 : 56)
            .foregroundStyle(isSelected ? color : .white.opacity(0.85))
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? color.opacity(0.22) : Color.white.opacity(0.08))
            )
        }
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
                if sizeClass != .compact {
                    Text(activeShape?.displayName ?? "Shapes")
                        .font(.caption2)
                        .lineLimit(1)
                }
            }
            .frame(width: sizeClass == .compact ? 44 : 64, height: sizeClass == .compact ? 44 : 56)
            .foregroundStyle(isSelected ? .orange : .white.opacity(0.85))
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.orange.opacity(0.22) : Color.white.opacity(0.08))
            )
        }
        .popover(isPresented: $showShapes, arrowEdge: .top) {
            ShapesPopover(
                selectedTool: $selectedTool,
                isDrawingEnabled: $isDrawingEnabled,
                onPick: { showShapes = false }
            )
        }
    }
}

struct ColorPickerGrid: View {
    let selectedColor: UIColor
    let onSelect: (UIColor) -> Void
    
    private let colors: [UIColor] = [
        .systemYellow, .systemRed, .systemBlue, .systemGreen, .systemOrange, .systemPurple, .white, .black
    ]
    
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 12) {
            ForEach(colors, id: \.self) { color in
                Button {
                    onSelect(color)
                } label: {
                    Circle()
                        .fill(Color(color))
                        .frame(width: 32, height: 32)
                        .overlay(
                            Circle()
                                .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                        )
                        .overlay(
                            Circle()
                                .stroke(Color.white, lineWidth: selectedColor == color ? 3 : 0)
                        )
                }
            }
        }
        .padding()
        .frame(width: 200)
        .presentationCompactAdaptation(.popover)
    }
}

struct ShapesPopover: View {
    @Binding var selectedTool: DrawingTool
    @Binding var isDrawingEnabled: Bool
    let onPick: () -> Void
    var visibleShapes: [ShapeTool] = ShapeTool.allCases

    var body: some View {
        VStack(spacing: 0) {
            if visibleShapes.isEmpty {
                Text("No shapes enabled\nEnable some in Customize")
                    .font(.system(size: 13, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 20)
                    .frame(minWidth: 200)
            } else {
                ForEach(visibleShapes) { tool in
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
                            if case .shape(let s) = selectedTool, s == tool {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.orange)
                            }
                        }
                        .frame(minWidth: 200)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if tool != visibleShapes.last {
                        Divider()
                    }
                }
            }
        }
        .presentationCompactAdaptation(.popover)
    }
}
