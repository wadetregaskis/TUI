//  🖥️ TUI — A Terminal UI framework for Swift
//  _ToggleCore+Sizing.swift
//
//  Draw-free natural sizing for built-in toggle styles with rigid `Text` labels
//  or hidden labels, falling back to `MeasureWalk.measureFixedByRendering` otherwise.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

extension _ToggleCore {
    /// Measures the toggle, avoiding a full render for built-in styles without
    /// governed content when the label is hidden or is a rigid natural `Text`.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // Inside an open pop-up menu this toggle IS a menu row — see
        // ``menuRow(context:)`` — so it is the row that gets measured, not a
        // checkbox the menu would then not draw.
        if context.environment.menuRowSink != nil {
            return measureChild(
                menuRow(context: context), proposal: proposal,
                context: menuRowContext(context))
        }
        if context.environment.rendersForRegistrationsOnly {
            return ViewSize(width: 0, height: 0)
        }
        let toggleStyle = context.environment.toggleStyle
        let drawsBuiltInStyle =
            toggleStyle is DefaultToggleStyle || toggleStyle is CheckboxToggleStyle || toggleStyle is SwitchToggleStyle
        var measuredTextFills: Bool?
        if drawsBuiltInStyle, content == nil {
            let measureContext = context.fixedMeasureContext(proposal: proposal)
            let (effectiveWidth, effectiveHeight) = (measureContext.availableWidth, measureContext.availableHeight)
            let indWidth = indicatorWidth(
                isSwitch: toggleStyle is SwitchToggleStyle, isOnValue: isOn.wrappedValue, context: measureContext)
            if measureContext.environment.controlLabelsAreHidden {
                return ViewSize.fixed(min(indWidth, effectiveWidth), min(1, effectiveHeight))
                    .declaringNaturalSize(1 <= effectiveHeight)
            }
            if Label.self == Text.self || (label as? AnyView)?.erasedViewType == Text.self {
                let disabledContext = _ControlLabel.disablingContent(measureContext, controlDisabled: self.isDisabled)
                let isDisabled = !disabledContext.environment.isEnabled
                let isHovered = proxy.contains(.isProxy)
                    ? proxy.contains(.isHovered) : hover(isDisabled: isDisabled, context: disabledContext).isHovered
                let (titleContext, _) = labelContexts(disabledContext, isDisabled: isDisabled, isHovered: isHovered)
                let indent = indWidth + 1
                let labelWidth = max(1, effectiveWidth - indent)
                let labelSize = measureChild(
                    label, proposal: ProposedViewSize(width: labelWidth, height: nil),
                    context: titleContext.withAvailableWidth(labelWidth))
                measuredTextFills = labelSize.isWidthFlexible
                let totalHeight = max(1, labelSize.height)
                if !labelSize.isWidthFlexible, !labelSize.isHeightFlexible, labelSize.isNaturalSize,
                    labelSize.width <= labelWidth, totalHeight <= effectiveHeight
                {
                    return ViewSize.fixed(min(indent + labelSize.width, effectiveWidth), totalHeight)
                        .declaringNaturalSize()
                }
            }
        }
        let size = MeasureWalk.measureFixedByRendering(self, proposal: proposal, context: context)
        let fills = measuredTextFills ?? labelFills(proposal: proposal, context: context)
        return ViewSize(width: size.width, height: size.height, isWidthFlexible: fills)
    }

    /// The cell width of the built-in indicator glyph(s), matching
    /// ``styledSwitchIndicator`` and ``styledToggleIndicator`` without building
    /// styled strings or animations.
    private func indicatorWidth(isSwitch: Bool, isOnValue: Bool, context: RenderContext) -> Int {
        let style = context.environment.effectiveToggleCharacterSet
        if !isSwitch {
            // The three parts `styledToggleIndicator` draws, the mark as it
            // draws it: the mixed one where the toggle is mixed, and none of
            // them spelled again. (`style.mark(isOn:)` has the brackets in it
            // already, so `[x]` measured five cells.)
            let mark = proxy.contains(.isMixed) ? style.mixedMark : isOnValue ? style.onMark : style.offMark
            return style.openBracket.strippedLength + mark.strippedLength + style.closeBracket.strippedLength
        }
        if !style.openBracket.isEmpty {
            return style.openBracket.strippedLength + SwitchIndicatorGlyphs.asciiKnob.strippedLength + 1
                + style.closeBracket.strippedLength
        }
        if let track = ControlEnds.SwitchTrack(in: context.environment) {
            let knob = String(isOnValue ? ControlEnds.SwitchTrack.onKnob : track.offKnob)
            let caps =
                track.ends.kind != .none
                ? String(track.ends.open).strippedLength + String(track.ends.close).strippedLength : 0
            return caps + knob.strippedLength + 1
        }
        return SwitchIndicatorGlyphs.knob(for: style).strippedLength + 1
    }
}
