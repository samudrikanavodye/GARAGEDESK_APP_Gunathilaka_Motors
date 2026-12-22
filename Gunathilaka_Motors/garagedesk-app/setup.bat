@echo off
REM Generates the Android/iOS platform folders around the provided source (Windows).
REM Existing files (lib\, test\, pubspec.yaml, AndroidManifest.xml) are kept.
cd /d "%~dp0"
call flutter create -a java --org lk.gunathilakamotors --project-name garagedesk --platforms=android,ios .
if errorlevel 1 exit /b 1
call flutter pub get
echo.
echo Done. Start an emulator or connect a phone, then run:  flutter run
