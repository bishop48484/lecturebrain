@echo off
set "ADB=C:\Users\utkar\AppData\Local\Android\Sdk\platform-tools\adb.exe"
"C:\Users\utkar\AppData\Local\Android\Sdk\platform-tools\adb.exe" shell am force-stop dev.lecturebrain.app
"C:\Users\utkar\LectureBrain\android-app\scrcpy-bin\scrcpy-win64-v5.2\scrcpy.exe" --no-audio --video-bit-rate=20M --max-fps=60 --new-display=720x1600/320 --display-ime-policy=local --start-app=dev.lecturebrain.app --window-title "LectureBrain - Compact Phone (360dp)" --pause-on-exit=if-error
