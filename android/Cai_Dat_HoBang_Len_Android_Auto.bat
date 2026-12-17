@echo off
chcp 65001 >nul
echo ====================================================
echo   CAI DAT HOBANG v1.5 LEN DIEN THOAI (ANDROID AUTO)
echo ====================================================
echo.
echo Hay chac chan:
echo 1. Da cam dien thoai Android vao may tinh qua cap USB.
echo 2. Da bat "Go loi USB (USB Debugging)" va bam "Cho phep" tren dien thoai.
echo 3. Da bat "Nguon khong xac dinh (Unknown sources)" trong Cai dat nha phat trien Android Auto.
echo.
pause
echo Dang kiem tra ket noi dien thoai...
"C:\Users\admin\.gemini\antigravity\scratch\android-build-env\sdk\platform-tools\adb.exe" devices
echo.
echo Dang cai dat HoBang.apk voi nguon CH Play cho Android Auto...
"C:\Users\admin\.gemini\antigravity\scratch\android-build-env\sdk\platform-tools\adb.exe" install -i "com.android.vending" -r "%~dp0HoBang.apk"
echo.
if %ERRORLEVEL% EQU 0 (
    echo [THANH CONG] Da cai xong HoBang! Hay mo HoBang tren dien thoai 1 lan truoc khi cam len xe.
) else (
    echo [LOI] Khong cai duoc. Hay kiem tra cap USB hoac bat Go loi USB tren dien thoai.
)
pause
