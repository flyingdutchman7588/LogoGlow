# LogoGlow

A small menu bar app that controls the light-up Apple logo on the lid of a
MacBook Pro: brightness, on/off, breathing and other effects, a daily schedule,
and a glow that shows when the Mac is charging.

It has no accounts, no tracking and no internet access, and never asks for your
password.

> **Unplug before you put the Mac in a bag.** With "Breathe while charging" on,
> the Mac stays awake while it's plugged in, even with the lid closed.

## Will it work on my Mac?

You need a MacBook Pro with a light-up logo. So far it has only been tested on
one: Mac17,13 with macOS 27.2.1. If the app can't find the logo controls, it
says so and changes nothing. It uses parts of macOS that Apple doesn't document,
so a macOS update could stop it working.

## Install

1. Download `LogoGlow-1.2.0.zip` from the **Releases** section of this page and
   open it.
2. Drag **LogoGlow** into your **Applications** folder, then open it there.
3. macOS will block it, because the app isn't registered with Apple. Open
   **System Settings > Privacy & Security**, scroll down, and click
   **Open Anyway** next to LogoGlow. You only do this once per version.
4. Click the laptop icon in the menu bar.

## Use

| Setting | What it does |
|---|---|
| Logo light | Turns the logo on or off |
| Slider | Brightness |
| Mode | Steady, Breathe, Pulse, Heartbeat, Battery (fuller is brighter), Music or Morse |
| Breathe while charging | Breathes while charging, solid when done, whatever the mode |
| Daily schedule | Turns the logo on and off at set times |
| Launch at login | Opens LogoGlow when you log in |
| Restore Apple defaults | Puts the logo back to normal |

**Charging with the lid closed:** plug in first, then close the lid while the
screen is on. If you plug in with the lid already closed, macOS only allows a
glow of about 10 seconds. The screen locks when you close the lid.

**When the screen is off** with the lid open, the logo is dark. macOS does that.

**Morse mode** flashes a short message (up to 100 characters: letters, numbers
and common punctuation). Type it and click **Send**. It's slow: "SOS" takes about
8 seconds. The menu shows the letter being sent, and the logo then goes back to
your last mode. **Repeat** loops it for up to 10 minutes or until you click
**Stop**. The screen stays on while it's sending. Anyone who can see the lid can
read it, so it's silent but not secret. Don't rely on it in an emergency.

**Music mode** hasn't been tested yet. macOS asks for permission to listen to
the Mac's sound; the app only measures how loud it is and records nothing.

## Update

LogoGlow doesn't update itself. Quit it, download the new version, and replace
the one in Applications.

See [CHANGELOG.md](CHANGELOG.md) for what changed in each version.

## Remove

1. In the menu, untick **Launch at login**, click **Restore Apple defaults**,
   then **Quit**.
2. Move LogoGlow from Applications to the Trash.

## Build it yourself

Needs Apple's Command Line Tools (`xcode-select --install`).

```
scripts/test.sh        # checks, on a simulated logo
scripts/build.sh       # makes build/LogoGlow.app
```

## Feedback and suggestions

Found a problem or have an idea? Open the
[Issues](https://github.com/flyingdutchman7588/LogoGlow/issues) page and click
**New issue**. You need a free GitHub account. For a problem, please include:

- your MacBook model and macOS version (Apple menu > About This Mac)
- the LogoGlow version (click **About** in its menu)
- what you did, what you expected and what happened

Issues can be seen by anyone who can see this page, so leave out anything
private. Suggestions are welcome, but only the owner changes the app, and not
every idea will be added.

## Using this app

LogoGlow is free to download and use. It's a personal project, provided as is,
with no warranty or promise of support. You use it at your own risk.

## Credit

The way macOS controls the logo was worked out by
[LogoLight](https://github.com/Ark0N/LogoLight) (MIT license, Ark0N). LogoGlow
relies on its published notes, and its lid handling follows LogoLight's
approach. See [licenses/LogoLight-MIT.txt](licenses/LogoLight-MIT.txt).
LogoGlow isn't connected to LogoLight or Apple.
