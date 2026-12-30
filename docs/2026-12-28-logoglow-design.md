# LogoGlow design

Status: approved and built. Charging behaviour changed in 1.1.

## Why
A personal app to control the lit Apple logo on this MacBook Pro, without
paying for one or trusting someone else's.

## Goals
- Menu bar app: on/off, brightness slider, launch at login
- Effects: breathe, pulse, heartbeat
- Battery level display and a charging glow
- Daily on/off schedule
- Music mode
- "Restore Apple defaults" button, and an uninstall script

## Not included
- Sales, mail, notification and AI agent alerts (need private data)
- Control Center button (needs full Xcode)
- App Store or public distribution

## Must never happen
- Any network code, account, analytics or recorded audio
- Asking for an admin password, or installing a root helper or sudoers rule
- Leaving the logo dimmed or stuck after the app goes away

## Approaches considered
1. Own native Swift app using the private CoreBrightness interface. Picked.
   Small and dimmable, but a macOS update can break it.
2. Review LogoLight and build it from source. Less work, but not our own app.
3. Apple's documented command only. Most stable, but no dimming or effects,
   and needs an admin password.

## How it works
- Swift, menu bar only, built with Command Line Tools, signed locally.
  LogoLight's MIT-licensed notes and lid code were the reference.
- LogoController is the only part that talks to the brightness service
  (BrightnessSystemClient). Everything else asks it for on, off or a level.
- One mode runs at a time: Steady, Breathe, Pulse, Heartbeat, Battery, Music.
- Steady at 100% is Apple's own automatic behaviour, untouched.
- Battery: the fuller the battery, the brighter the logo.
- Charging (1.1.0, asked for after first use): breathes while charging, solid
  when done, instead of the current mode. Also with the lid closed: while
  plugged in the app turns lid sleep off, keeps the display awake behind the
  closed lid (a sleeping display always darkens the logo), and locks the
  screen, as the Mac no longer sleeps. Unplugging, quitting or a crash turns
  lid sleep back on. With the lid open and the display asleep it stays dark.
  A display woken behind a closed lid gets only 10 seconds from macOS (staying
  awake needs an Apple-only entitlement), so plugging in with the lid already
  closed glows briefly, then the Mac sleeps. Waking it again made it blink.
- Schedule: one on time and one off time, every day; may cross midnight.
  A manual switch wins until the next scheduled time.
- Effects pause while the display sleeps or in Low Power Mode.
- Music reads system audio loudness in memory only. macOS asks permission
  the first time; a rebuilt app may have to ask again.

## Restoring the logo
- Original values are saved to disk before the first change.
- Quitting restores brightness and fade. "Off" stays until turned on.
- A small companion process (same app, no admin rights) runs only while
  LogoGlow does, and restores the values if the app crashes.
- The next launch also restores anything left over.
- If the service is missing or refuses, the app says so and changes nothing.

## Checked on this Mac, 2026-12-28 (read only)
- MacBook Pro Mac17,13, macOS 27.2.1; service answers without a password
- LEBacklightMode 2, DisplayLogicalState 2, LEPWMFactorFadeDuration unset
- LEPWMBrightnessNitsMapping (display nits, logo nits): (0,0) (0.1,12.5)
  (16.84,12.5) (34.12,28.62) (50,45.37) (69.11,65.52) (140,150) (300,300)
  (600,1000) (3.402823e+38,1000)
- Not yet checked: whether changes work, which needs someone watching the lid

## Build order
1. Test off, dim and restore with someone watching the lid. Stop if it fails.
2. On/off, brightness, restore, companion process
3. Effects, battery, charging glow, schedule
4. Music mode
5. Test quit, crash, sleep and restart
6. Install to /Applications once approved

Automated tests cover effect curves, schedule, battery levels and restore
logic against a fake logo. Real lid behaviour is checked by eye.

## Morse (1.2.0)
Type a message and send it once or on repeat. A dot is 0.3 s. Between flashes
the logo is faint (5% of the level), not dark, because macOS can delay a rise
from fully dark by up to half a second. Each flash is timed from when the logo
is really lit. Messages are never saved.
