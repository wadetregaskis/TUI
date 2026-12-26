# Copilot Instructions for TUI

## Hard Constraints (non-negotiable)

- **Swift 6.2**: `swift-tools-version: 6.2`. Language features up to 6.2 are fair game; nothing newer.
- **Cross-platform**: Must build and run on macOS, Linux and Windows. CI tests all three (macOS runners, Linux containers, and native Windows runners on Windows Server 2025 x86_64 and Windows 11 arm64, whose console-layer and test steps are advisory for now). A POSIX-only API needs a Windows arm (`#if os(Windows)`).
- **CI must pass**: All tests and linting must pass before merge.

## Project

TUI is a SwiftUI-like framework for building Terminal User Interfaces in pure Swift: no ncurses or external C dependencies (the only C is in-tree: the `stb_image` decoder fallback where ImageIO is unavailable, and `CWASIStack` for WebAssembly).

## Build, Test & Lint

```bash
# Build
swift build

# Run all tests (Swift Testing framework; prefer parallel_test.py locally)
swift test
Tools/ParallelTest/parallel_test.py -j 8

# Run a single test suite (Swift type name, not display string)
Tools/Dev/quick.py test <TestSuiteName>

# Local CI preflight gate (run on HEAD before pushing)
Tools/Dev/quick.py preflight

# Lint
swiftlint

# Format (configured but not enforced in CI)
swift-format format -i -r Sources Tests
```

## Architecture

### View System

TUI uses a dual rendering system:

1. **Composite views**: Implement `body` to compose other views. The renderer recurses into `body`.
2. **Primitive views**: Conform to `Renderable` and produce a `FrameBuffer` directly. Set `body: Never`.

The `renderToBuffer(_:context:)` function checks `Renderable` first, then falls back to `body`.

### View Architecture Rules

- Every **public** control must be a `View` with a real `body: some View`
- The `body` must return actual Views (not `Never`, not `fatalError()`)
- `Renderable` is only for leaf nodes (`Text`, `Spacer`, `Divider`), private `_*Core` views, layout primitives, and modifier infrastructure — never public controls
- All modifiers must propagate through the entire View hierarchy
- Environment values must flow down automatically

**The `_*Core` pattern:**
```swift
// Public View: real body, environment flows through
public struct MyControl<Content: View>: View {
    let content: Content
    public var body: some View {
        _MyControlCore(content: content)
    }
}

// Private Core: Renderable for terminal-specific rendering
private struct _MyControlCore<Content: View>: View, Renderable {
    let content: Content
    var body: Never { fatalError() }
    func renderToBuffer(context: RenderContext) -> FrameBuffer { ... }
}
```

Prefer pure composition (combining existing Views + modifiers) over `_*Core` + `Renderable`.

### Key Components

- **`FrameBuffer`**: 2D grid of styled cells representing terminal output
- **`RenderContext`**: Carries layout constraints, environment values, and `TUIContext`
- **`TUIContext`**: Central DI container for lifecycle, key events, preferences, state storage
- **`ViewIdentity`**: Structural identity path for `@State` persistence across renders

### Directory Structure

See the [Project structure](../CONTRIBUTING.md#project-structure) section of `CONTRIBUTING.md` for the
authoritative module and directory layout.

## SwiftUI API Parity (non-negotiable)

Public APIs **must** match SwiftUI signatures exactly unless terminal constraints require deviation.

| Aspect | Requirement |
|--------|-------------|
| Parameter names | Exact (`isPresented`, not `isVisible`) |
| Parameter order | Exact (title, binding, actions, message) |
| Parameter types | Match closely (ViewBuilder closures, not pre-built values) |
| Trailing closures | `@ViewBuilder () -> T`, not `String` |

**Before implementing any SwiftUI-equivalent API:** Look up the exact SwiftUI signature first.

## General Rules

- **No singletons**: All state flows through the Environment system
- **Search the codebase** for similar patterns before implementing anything new
- **Consolidate and reuse** before adding new functions or types
- **Never merge PRs autonomously**: Stop after creating, let the user merge

## Testing

- Uses Swift Testing framework (`@Test`, `#expect`, `@Suite`)
- Tests run in parallel
- Tests live in a target per module, the target of the highest module a test needs (`TUIFoundationTests`, `TUIAppTests`, `TUIListsTests`, …; `TUIIntegrationTests`, `TUIListsIntegrationTests` or `TUINumericControlsIntegrationTests` for a test needing two feature modules; `TUIUmbrellaTests` for the umbrella `TUI` itself), and share helpers in support targets (`Tests/TUITestSupport`, `TUIAppTestSupport`, …); CONTRIBUTING.md says which target a test goes in

## Code Style

- Line length: 160 characters (warning), 200 (error)
- 4-space indentation
- Trailing commas in multi-line collections
- See `.swiftlint.yml` and `.swift-format` for full configuration

## Detailed Architecture Rules

For the full non-negotiable rules — profiling requirements, the terminal-compatibility doc, focus & state rules for interactive views, modifier-first API design, and file organisation — see [`.claude/CLAUDE.md`](../.claude/CLAUDE.md).
