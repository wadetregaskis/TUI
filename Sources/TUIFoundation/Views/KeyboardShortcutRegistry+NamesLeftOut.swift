//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyboardShortcutRegistry+NamesLeftOut.swift
//
//  The names of keys that only the list of shortcuts reads, found when it asks.
//
//  Created by Wade Tregaskis
//  License: MIT

extension KeyboardShortcutRegistry {
    /// A place in the frame's order of registrations, kept for names found later.
    package struct Place {
        /// ``KeyboardShortcutRegistry/registrationCount`` as the place was kept.
        let serial: Int

        /// The menu the names are listed under (``KeyboardShortcutRegistry/currentCommandMenu``).
        let menu: String?
    }

    /// How many names a place has room for: more than a group of a menu has items.
    private static let namesPerPlace = 1 << 12

    /// Keeps a place in the frame's order for the names of menu items that are
    /// not drawn now, which ``name(at:_:)`` fills.
    package func placeForNames() -> Place {
        let place = Place(serial: registrationCount, menu: currentCommandMenu)
        registrationCount += Self.namesPerPlace
        return place
    }

    /// Leaves out of the frame what `naming` would do, which is only to say
    /// what keys are called (``noteHint(_:title:menu:section:)``), each at a
    /// place kept for it (``placeForNames()``).
    ///
    /// Nothing but the list of what is in force reads those names, and it is
    /// seldom asked for, where the menu bar found them every frame. So `naming`
    /// runs when ``listing(activePane:reachesPage:modalSection:reporting:)`` is
    /// asked, and not at all if the next frame begins first. It must bind
    /// nothing: whether a key has a shortcut is asked while a frame is drawn,
    /// and answered without it.
    package func leaveNamesOut(_ naming: @escaping @MainActor () -> Void) {
        namesLeftOut.append(naming)
    }

    /// Runs `body`, in which what registers is named at `place`, as if it had
    /// registered there.
    package func name(at place: Place, _ body: () -> Void) {
        let count = registrationCount
        let bound = boundKeyCount
        registrationCount = place.serial
        namingCommandMenu(place.menu) { registeringCommands(body) }
        assert(registrationCount <= place.serial + Self.namesPerPlace, "more names than the place has room for")
        assert(bound == boundKeyCount, "a menu item left out of the frame bound a key")
        registrationCount = count
    }

    /// Finds the names the frame left out, if any (``leaveNamesOut(_:)``).
    func nameWhatWasLeftOut() {
        guard !namesLeftOut.isEmpty else { return }
        let left = namesLeftOut
        namesLeftOut = []
        MainActor.assumeIsolated { for naming in left { naming() } }
    }
}
