@echo off
set "ADB=C:\Users\utkar\AppData\Local\Android\Sdk\platform-tools\adb.exe"
"C:\Users\utkar\LectureBrain\android-app\scrcpy-bin\scrcpy-win64-v5.2\scrcpy.exe" --no-audio --video-bit-rate=24M --max-fps=60 --stay-awake --window-title "LectureBrain - iQOO 15R Live" --pause-on-exit=if-error
