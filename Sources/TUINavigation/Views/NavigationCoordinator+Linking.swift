//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationCoordinator+Linking.swift
//
//  The stack's side of NavigationViewLinking: what a control in a module below
//  this one, a `.navigationLink` picker, pushes its own screen through.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUIView

extension NavigationCoordinator: NavigationViewLinking {
    /// A `NavigationLink` to `destination`, drawn as `label` with its
    /// disclosure indicator: a link like any other, so it pushes, pops and
    /// gives the focus back as every link in the stack does.
    func link(to destination: AnyView, label: AnyView) -> AnyView {
        AnyView(
            NavigationLink(destination: { destination }, label: { label })
                .navigationLinkIndicatorVisibility(.visible))
    }
}
