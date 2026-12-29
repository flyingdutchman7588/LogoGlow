#!/bin/bash
# Removes the installed app, its login item, preferences and audio permission. Keeps the source code.
APP=/Applications/LogoGlow.app
pkill -TERM -f 'LogoGlow.app/Contents/MacOS/LogoGlow$'; sleep 3
[ -x "$APP/Contents/MacOS/LogoGlow" ] && "$APP/Contents/MacOS/LogoGlow" --unregister-login
[ -d "$APP" ] && mv "$APP" "$HOME/.Trash/LogoGlow-$(date +%s).app"
defaults delete local.logoglow 2>/dev/null
tccutil reset AudioCapture local.logoglow 2>/dev/null
echo "LogoGlow is removed. If the logo is off and you want it on:"
echo "  sudo defaults delete com.apple.CoreBrightness LEBacklightMode"
