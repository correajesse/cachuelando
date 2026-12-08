#!/bin/bash
# Ayudas para manejar y grabar el celular por adb:  source cel.sh
A=~/.local/opt/android-sdk/platform-tools/adb
DEMO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tap() { $A shell input tap "$1" "$2"; sleep "${3:-1.2}"; }
txt() { $A shell input text "$(echo "$1" | sed 's/ /%s/g')"; sleep 0.6; }
back() { $A shell input keyevent KEYCODE_BACK; sleep "${1:-1}"; }
swipe_up() { $A shell input swipe 540 1700 540 ${1:-900} 400; sleep 1; }
shot() { $A exec-out screencap -p > $DEMO/fotos/$1.png; python3 -c "from PIL import Image; Image.open('$DEMO/fotos/$1.png').resize((540,1200)).save('${TMPDIR:-/tmp}/cel-vista.png')"; }
rec() { $A shell rm -f /sdcard/$1.mp4; ($A shell screenrecord --size 540x1200 --bit-rate 6000000 /sdcard/$1.mp4 >/dev/null 2>&1 &); sleep 1.5; }
stop() { sleep 1; $A shell pkill -INT -x screenrecord; sleep 2; $A pull /sdcard/$1.mp4 $DEMO/rec/$1.mp4 >/dev/null && $A shell rm -f /sdcard/$1.mp4; ls -la $DEMO/rec/$1.mp4 | awk '{print $5, $9}'; }
