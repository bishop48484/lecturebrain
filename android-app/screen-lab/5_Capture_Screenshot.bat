@echo off
set "OUT=%USERPROFILE%\Desktop\lb_android_%RANDOM%.png"
"C:\Users\utkar\AppData\Local\Android\Sdk\platform-tools\adb.exe" exec-out screencap -p > "%OUT%"
echo Saved screenshot: %OUT%
explorer /select,"%OUT%"
pause
