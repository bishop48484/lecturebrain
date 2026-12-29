@echo off
set "ADB=C:\Users\utkar\AppData\Local\Android\Sdk\platform-tools\adb.exe"
"C:\Users\utkar\AppData\Local\Android\Sdk\platform-tools\adb.exe" shell am force-stop dev.lecturebrain.app
"C:\Users\utkar\LectureBrain\android-app\scrcpy-bin\scrcpy-win64-v5.2\scrcpy.exe" --no-audio --video-bit-rate=24M --max-fps=60 --new-display=1920x1200/240 --display-ime-policy=local --start-app=dev.lecturebrain.app --window-title "LectureBrain - Tablet Landscape (Crisp)" --pause-on-exit=if-error
