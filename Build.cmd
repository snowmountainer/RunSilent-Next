@echo off
setlocal
set "PROJECT=%~dp0src\RunSilent\RunSilent.csproj"
dotnet publish "%PROJECT%" -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o "%~dp0Build"
if errorlevel 1 exit /b %errorlevel%
echo.
echo Build completed: %~dp0Build\RunSilent.exe
exit /b 0
