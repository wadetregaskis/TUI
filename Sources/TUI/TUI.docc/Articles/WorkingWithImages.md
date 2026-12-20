# Working with Images

Show a picture from a file or the web, size it, and choose how it looks in terminals that draw it in text.

## Overview

You'll start with a picture on the screen, then learn how to size it and how to show one that takes time to load. At the end, you can see how to change its look.

```swift
struct Photo: View {
    var body: some View {
        Image(.file("photo.png"))
            .resizable()
            .scaledToFit()
            .frame(width: 40, height: 20)
    }
}
```

Those three modifiers are all most pictures need: `.resizable()` lets the picture change size, `.scaledToFit()` keeps its shape, and `.frame` says how many cells it can use.

A relative path starts from the folder you ran the app in. If the picture can't be loaded, you'll see a line of text where it should be, starting with `Error:` (or the word for it in your app's language, such as `Fehler:` in German).

There are two other places a picture can come from:

```swift
// From the web. It's downloaded while the app keeps running.
Image(.url("https://example.com/photo.png"))

// From your package's resources.
// In Package.swift: resources: [.process("Resources")]
Image("logo", bundle: .module)
```

`Image("logo", bundle: .module)` looks first for `logo.imageset` in an asset catalogue among the bundle's resources, as SwiftUI does, and failing that for a plain image file called `logo`, with or without its extension. Loading from files and URLs lives in the `TUIBitmaps` product, which `TUI` includes; an app that depends on smaller products adds it (<doc:ChoosingProducts>).

PNG, JPEG, GIF and BMP files work everywhere. On a Mac, so does anything else the system can read, such as HEIC and TIFF.

## Real pixels and text characters

Every terminal is a grid of character cells, so there are two ways to show a picture in one:

- **Real pixels.** Terminals with the Kitty graphics protocol, such as Ghostty, iTerm2 and Warp, draw the picture itself, as sharp as your screen allows. Warp can't draw part of a picture, so while something covers or clips part of one there, its cells are empty until it's whole again.
- **Sixel.** A terminal with no Kitty graphics that says it has Sixel, such as foot and mintty, draws real pixels too. Its pictures have at most 256 colours, and TUI sends them again whenever they change or move, so one that moves a lot may go a frame or two late. A translucent picture is blended with the page's background rather than what's behind it. This has been run on iTerm2 only.
- **Text characters.** Everywhere else, including Apple's Terminal and tmux, TUI draws the picture in coloured block characters. Each cell shows two pixels of colour, one above the other, so it's blocky but easy to recognise.

You don't need to do anything to choose. TUI asks the terminal when your app starts, and uses the best it can. The picture takes up the same cells either way, so your layout doesn't change. To see the text version in a terminal that has real pixels, run your app with `TUI_GRAPHICS=0`.

Some designs use the blocky look on purpose. To keep it everywhere, turn off real pixels for that part of your app:

```swift
Image(.file("logo.png"))
    .resizable()
    .scaledToFit()
    .terminalGraphics(false)
```

## Choosing a size

Sizes are in cells, and a cell is about twice as tall as it is wide. So a square takes up about twice as many columns as rows.

| You write | What happens |
|---|---|
| `.resizable().scaledToFit()` | Fits inside the frame and keeps its shape, leaving space around it if the shapes differ |
| `.resizable().scaledToFill()` | Fills the frame and keeps its shape, cutting off what doesn't fit |
| `.resizable()` | Stretches to fill the frame exactly |
| Nothing | Takes its natural size where TUI knows how big a cell is, and otherwise fits the space it's offered |

Write `.resizable().scaledToFit()` with a frame unless you have a reason not to, because it looks the same in every terminal. A picture with no `.resizable()` can come out a very different size from one terminal to the next, and a frame smaller than the picture cuts it off instead of shrinking it.

To let a picture use all the width it can, write only the frame's limit:

```swift
Image(.file("photo.png"))
    .resizable()
    .scaledToFit()
    .frame(maxWidth: .infinity)
```

## Pictures your program makes

A sprite, a chart or anything else you compute can be an image too. Give ``Image/init(pixels:scale:)`` an `RGBAImage` of your pixels:

```swift
let green = RGBA(r: 0, g: 200, b: 0)
let clear = RGBA(r: 0, g: 0, b: 0, a: 0)
let invader = RGBAImage(width: 5, height: 3, pixels: [
    green, clear, green, clear, green,
    clear, green, green, green, clear,
    green, clear, clear, clear, green,
])

Image(pixels: invader)
    .resizable()
    .interpolation(.none)
    .frame(width: 5, height: 2)
```

It's drawn like any other picture: in real pixels where the terminal has them, and in coloured half blocks elsewhere. Clear pixels let what's behind show through. With `.interpolation(.none)`, every pixel stays a crisp square however large you draw it, which is what pixel art wants. Leave it out, and the picture is smoothed as it grows.

The terminal is sent the pixels once. After that, moving the image, or drawing it in fifty places, only tells the terminal where to put it, so a game can move its sprites every frame for very little. An image is known by its pixels, so making it again from the same pixels costs a read of them and nothing more. For a large picture that's different every frame, draw the pixels in a ``Canvas`` with ``GraphicsContext/drawPixels(_:width:height:in:)`` instead.

## Animated pictures

An animated file plays by itself, with no code of its own:

```swift
Image(.file("waving.gif"))
```

It shows each frame for as long as the file says, and repeats as many times as the file says. GIF plays everywhere. Animated WebP plays on a Mac and on Windows, and APNG on a Mac; elsewhere they show their first frame, or an error if that platform can't read the format at all. So does a picture from a URL: only files play.

It plays only while someone can see it. Scrolled out of view it stops, and carries on from where it stopped when it comes back. A view that has gone starts again from the first frame if it returns. With Reduce Motion on, whether set in your system's settings, by `TUI_REDUCE_MOTION`, from the View menu or with ``Scene/reduceMotion(_:)``, it shows its first frame and doesn't move.

That suits a picture that is chrome: a mascot or a decoration that nobody came for. A picture that is the app's content, such as the GIF in a message or the file a viewer was opened on, probably should play regardless, and ``View/imageAnimationRespectsReduceMotion(_:)`` says so for a view or a whole subtree:

```swift
Image(.file(attachment.path))
    .imageAnimationRespectsReduceMotion(false)
```

To choose for yourself, read the setting as you would in SwiftUI, and the view updates when it changes:

```swift
@Environment(\.accessibilityReduceMotion) private var reduceMotion

var body: some View {
    Image(.file(reduceMotion ? "waving.png" : "waving.gif"))
}
```

Drawn as text, the frames are converted in the background, ahead of when they show, and kept, up to 16 MiB of them. When a setting changes, such as ``View/imageShapeAware(_:)`` or a dither, the picture goes on playing as it was until every frame is ready, then changes all at once, so a slow setting delays the change rather than making the animation stutter.

One picture keeps at most 64 MiB of frames in memory, and views playing the same file share one copy, decoded once, while each keeps its own place in it. A larger file has every frame scaled down evenly to fit, and one with more than 1,024 frames keeps only every so many, each showing for as long as the ones it replaces. In real pixels, a frame is sent to the terminal once and kept there for the next time round, up to 64 MiB of them. Frames beyond that are sent again each time they show.

Each time a frame shows, its cells are written again, about 12 bytes a cell. A terminal with Kitty's animation commands could play the picture itself, at no cost at all after the first time round. `TUI_GRAPHICS_PLAYBACK=1` asks for that. It isn't on by default yet, because its drawing hasn't been checked by eye on any terminal.

## Pictures that take time to load

A small file loads straight away, on the frame that first draws it. A larger file, or a URL, loads in the background. Meanwhile your app keeps running, and the image shows a spinner in its frame.

You can change what it shows while loading:

```swift
Image(.url("https://example.com/photo.png"))
    .resizable()
    .scaledToFit()
    .frame(width: 40, height: 20)
    .imagePlaceholder("Loading the photo…")
```

``View/imagePlaceholderSpinner(_:)`` with `false` leaves out the spinner, and ``View/imagePlaceholderSpinner(style:color:)`` chooses another.

To show views of your own while it loads, or if it fails, use ``AsyncImage``, as in SwiftUI:

```swift
struct Avatar: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFit()
            case .failure:
                Text("No picture")
            default:
                Spinner()
            }
        }
        .frame(width: 20, height: 10)
    }
}
```

Downloads give up after 30 seconds. Use `.imageURLTimeout(10)` to change that, and `.imageMaxPixelCount(4_000_000)` to refuse pictures that are too big. A download is gathered whole, however long it is, unless `.imageMaxDownloadByteCount(16 << 20)` (16 MiB) or another limit stops it.

### The cache

Your app keeps recently loaded pictures in memory, so a picture that comes back into view draws at once. An edited file is noticed and read again. You don't have to set anything up.

Views that ask for one picture while it's loading share the load. A list of fifty rows showing one avatar downloads it once, decodes it once, and sends the terminal one picture. A row that scrolls away while it waits leaves the load to the others, and the download stops only when no view is waiting for it.

The cache holds 64 MiB of decoded pictures, and drops the ones used least recently once it's full. For a photo browser, you may want more. The person running the app can set `TUI_IMAGE_CACHE_SIZE=256M`, or you can give your views a cache of your own:

```swift
@main
struct Viewer: App {
    let imageCache = URLImageCache(byteLimit: 256 << 20)

    var body: some Scene {
        WindowGroup {
            Text("Your views here")
                .urlImageCache(imageCache)
        }
    }
}
```

Make the cache somewhere that lasts, as here, and not inside a `body`, which would make a new, empty one each time.

`TUI_IMAGE_CACHE_SIZE=0`, or a cache of no bytes, turns the sharing off: each view keeps the picture it shows, and a picture shown in two views, or shown again after it left the screen, is read from its file again. Views asking for it at the same moment still share that one read.

A picture from a file is kept at the size it's drawn, not the size it is. A 1,000-pixel photo drawn as an icon four cells wide keeps a few kilobytes, not four megabytes, and on macOS it's read at that size, so it never takes the full size in memory even while it loads. When it's drawn larger, it's read from its file again at the new size, and the cache keeps both. The picture is still laid out at its own size, so this changes nothing about where it goes, only how much memory it takes.

## Advanced: changing how a picture is drawn

These settings apply to a view and everything inside it. You don't need any of them to get a good picture, and the defaults are the most faithful.

### Glyph sets

``View/imageCharacterSet(_:)`` chooses which characters draw the text version of a picture. It makes no difference where real pixels are drawn, so add `.terminalGraphics(false)` if the look matters everywhere.

| Character set | Look |
|---|---|
| `.blocks(.fine)` | Half blocks, two pixels to a cell. The default |
| `.blocks(.solid)` | One colour per cell. Coarser, but never shows gaps between rows, which some fonts do |
| `.blocks(.braille)` | Braille dots, the most detail for line art and text |
| `.blocks(.coarse)` | Shade characters that show tone even with no colour |
| `.blocks(.ramp)` | The fifteen eighth blocks, for a stylised look rather than a faithful one |
| `.ascii` | Letters and punctuation, for the classic look |
| `.unicode` | A wider range of symbols |
| `.customRamp(" .:-=+*#%@")` | Your own characters, from least ink to most |

``View/imageShapeAware(_:)`` picks each character for the shape of what's in its cell, instead of just how bright the cell is, so edges come out cleaner:

```swift
Image(.file("logo.png"))
    .resizable()
    .scaledToFit()
    .imageCharacterSet(.ascii)
    .imageShapeAware()
    .terminalGraphics(false)
```

### Colours and palettes

``View/imageColorMode(_:)`` chooses the colours, in both real pixels and text:

| Colour mode | Look |
|---|---|
| `.trueColor` | Full colour. The default |
| `.ansi256`, `.ansi16` | Limited to the terminal's standard colours, for a retro look |
| `.grayscale` | Shades of grey |
| `.mono`, `.mono(threshold:)` | Two colours: the view's foreground and background styles, split automatically or at a `0...1` luminance pivot |
| `.palette(ASCIIPalette([.red, .white, .blue]))` | Only the colours you list |

`ASCIIPalette.shades(8)` gives you eight shades of grey, and `ASCIIPalette.spread(32)` gives you colours spread evenly. ``ASCIIPalette`` can also choose colours to suit each picture.

### Dithering

Reducing a picture to a few colours leaves flat bands. ``View/imageDithering(_:)`` mixes neighbouring colours to hide them — pass `.floydSteinberg` for full diffusion or `.floydSteinberg(strength:)` (`0...1`) to dial the texture back. It has no effect at full colour unless posterisation reduces the levels first:

```swift
Image(.file("photo.png"))
    .resizable()
    .scaledToFit()
    .imageColorMode(.ansi16)
    .imageDithering(.floydSteinberg)
```

### Size and detail

- ``View/imageFitTarget(_:)`` chooses the box a picture scales to: its natural size, the size it's offered, or the visible part of a scroll view.
- ``View/imageZoom(_:)`` scales a picture beyond its fitted size.
- ``View/imageSupersampling(_:)``, ``View/imageEdgeThreshold(_:)`` and ``View/imageInkThreshold(_:)`` tune how the text version samples pixels and finds edges and ink.
- ``View/imageCellPixels(_:)`` and ``View/imageCellPoints(_:)`` say how big a cell is, for a terminal that doesn't report it or reports it wrongly.
- ``View/imageSynchronousDecodeLimit(_:)`` sets how large a file still loads on the frame that first draws it. A picture of more than about a megapixel loads in a task whatever its file's size.

### Changing the picture itself

These change the picture before anything is drawn, in both real pixels and text:

- ``View/imageToneCurve(_:)`` remaps tones. `.imageToneCurve(.inverted)` makes a negative.
- ``View/imageAdjustments(_:)`` sets exposure, black point, highlights and contrast.
- ``View/imagePosterization(levels:)`` limits each colour channel to a few levels.
- ``View/imageEdgeContrast(_:)`` sharpens local detail. Around `0.6` is a visible lift.

## Copying a picture

Right-clicking (or Control-clicking) a loaded raster picture offers **Copy Image**, sending its pixels as a PNG (`image/png`) over OSC 5522 on terminals that support rich clipboard writes, unless the enclosing list row or an app's own `.contextMenu` claims the click.

From the keyboard, Shift+F10 offers the same menu, unless your app has a shortcut of its own on Shift+F10, through what the picture sits in: a list's highlighted row with no menu of its own, or a view you made focusable with ``View/focusable(_:)``. A picture is no Tab stop of its own, and the row or the view needs to hold just the one picture. In a list that offers Copy (``View/listCopyCommands(_:)``), the row's menu is the list's, with **Copy Image** after **Copy**. To let people copy a picture that sits on its own, make it focusable:

```swift
Image(.file(path))
    .resizable()
    .focusable()
```

## See Also

- <doc:TerminalSupport>
- <doc:ChoosingProducts>
- ``Image``
- ``AsyncImage``
- ``URLImageCache``
