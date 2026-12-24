<img src="docs/icon.png" width="110" align="left" alt="">

# LibreMagnifier

A magnifier for iPhone, iPad and Mac. Everything the paid ones charge for, free.

<br clear="left">

## What this is for

Every magnifier on the App Store gives you zoom and a torch for nothing, then
puts the features people with poor eyesight actually need behind a purchase:
reading the text aloud, colour filters that make small print legible,
stabilisation for unsteady hands, manual focus.

Charging for an accessibility feature means the people who need it most pay
the most. This app exists so that nobody has to.

**The goal, stated plainly:**

- **Free.** No purchase, ever.
- **Open source.** GPL-3.0, with an App Store exception so anyone can ship it.
- **No ads.** Not now, not later, not "just one banner".
- **No in-app purchases.** No Pro tier, no unlock, no subscription.
- **No tracking.** No analytics, no accounts, no crash reporting, no identifiers.
- **No network access at all.** The app makes no connections. It cannot send
  your images anywhere, because it cannot send anything anywhere.
- **Every advanced feature the others charge for, included and free.**

## Features

| Feature | Typically | Here |
|---|---|---|
| Zoom to the device maximum | Free, capped | Free, uncapped |
| Torch with adjustable brightness | Free | Free |
| Tap to focus, lock focus | Free | Free |
| Freeze the image, then pan and pinch | Free | Free |
| Save the magnified image | Free | Free |
| Front camera as a mirror | Free | Free |
| Runs on iPhone, iPad **and Mac** | Rare | Free |
| Magnify a photo from your library | Sometimes paid | Free |
| **Read text aloud** | **Paid** | **Free** |
| **Large selectable type** | **Paid** | **Free** |
| **Invert, mono, sharpen** | **Paid** | **Free** |
| **High contrast, white-on-black, black-on-white** | **Paid** | **Free** |
| **Yellow-on-black, blue-on-yellow, night red** | **Paid** | **Free** |
| **Stabilisation** | **Paid** | **Free** |
| **Manual focus** | **Paid** | **Free** |
| **Brightness and contrast** | **Paid** | **Free** |
| **Reading guide** | **Paid** | **Free** |
| **Identify a colour** | **Paid** | **Free** |
| **4K and 60 fps capture** | **Paid** | **Free** |

Ten colour filters in all. Read Aloud runs on Vision and
`AVSpeechSynthesizer`, both part of iOS, so there was never anything to
charge for.

## Privacy

There is no privacy policy to read, because there is nothing to disclose.

The app requests the camera, and the photo library only when you tap Save.
Picking a photo to magnify uses `PhotosPicker`, which needs no library
permission at all — iOS hands over the one image you chose and nothing else.

No data leaves the device. There is no networking code in this repository.

## Platforms

One target builds for all three.

| | Status |
|---|---|
| **iPhone** | iOS 17+ |
| **iPad** | iPadOS 17+, native, controls centred rather than stretched across the window |
| **Mac** | Mac Catalyst, with the built-in camera, an external camera, or a nearby iPhone as a Continuity Camera |

On a Mac the torch controls are hidden, since Macs have no torch, and the
camera switch appears only when there is more than one camera to switch
between.

Two things differ enough on a Mac to be worth stating. Every camera there
reports its position as *unspecified*, so asking for the back camera — the
right thing to do on a phone — finds nothing and makes the app conclude the
machine has no camera at all. And a Catalyst app is sandboxed, so it sees no
camera without the `com.apple.security.device.camera` entitlement. Both are
handled.

## Building

Requires Xcode 16 or later.

```
git clone https://github.com/Ozfer/LibreMagnifier.git
cd LibreMagnifier
open LibreMagnifier.xcodeproj
```

Set your own signing team to run it on a device. The camera does not work in
the Simulator; use "Magnify a photo" there instead.

## Licence

GPL-3.0, plus an App Store exception — see [LICENSE](LICENSE) and
[LICENSE-EXCEPTION](LICENSE-EXCEPTION).

The GPL and Apple's distribution terms conflict: Apple imposes limits the GPL
forbids adding, which is why VLC was once pulled from the store. The usual
answers are to relicense permissively, or to ship only as the sole copyright
holder. Neither lets *other people* put a copy on the store.

The exception under GPLv3 section 7 solves it directly: copyleft is intact,
modifications must stay free, the source stays open — and anyone may still
publish it to the App Store or Google Play. Accessibility software is no use
sitting in a repository that its users cannot reach.

## Contributing

Issues and pull requests welcome. Two rules, from the goal above:

1. Nothing that phones home. No analytics, no crash reporting, no remote
   config, no "anonymous" telemetry.
2. No feature behind a payment, ever.
