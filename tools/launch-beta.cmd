@echo off
rem Start the RuneScape plugin beta client through the Jagex Launcher.
rem The launcher only picks up the beta config on a fresh start, so it and the game must be closed.
rem Keep the literal [ ]: the launcher does not decode %5B/%5D and would start the live game.

set "LAUNCHER=C:\Program Files (x86)\Jagex Launcher\JagexLauncher.exe"

tasklist /FI "IMAGENAME eq JagexLauncher.exe" 2>nul | find /I "JagexLauncher.exe" >nul
if not errorlevel 1 (
	echo The Jagex Launcher is running. Close it and the game fully, then run this again.
	pause
	exit /b 1
)

if not exist "%LAUNCHER%" (
	echo Jagex Launcher not found at "%LAUNCHER%".
	pause
	exit /b 1
)

start "" "%LAUNCHER%" --config="jagex:launch=runescape,args=[configURI=rs-launch://www.runescape.com/jav_config_beta.ws]"
