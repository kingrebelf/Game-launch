; Autbot Games Launcher - Windows installer (NSIS 3, Modern UI 2)
; Installs the launcher only (about 25 MB). The launcher signs the player in, then
; downloads the latest build of the game and keeps it up to date.
;
; Build (from this folder, after exporting the launcher: see README.md):
;   makensis -DVERSION=1.0.0 -DLAUNCHER=..\launcher\build\GameLauncher.exe \
;            -DOUT_FILE=..\launcher\build\GameLauncherSetup.exe launcher.nsi
;
; Per-user: no admin prompt, installed under %LOCALAPPDATA%\Programs (like Steam's and
; Discord's own updaters), so the launcher can update the game without asking Windows.

Unicode true
SetCompressor /SOLID lzma
ManifestDPIAware true
RequestExecutionLevel user

!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"
!include "nsDialogs.nsh"
!include "WinMessages.nsh"

!ifndef VERSION
  !define VERSION "1.0.0"
!endif
!ifndef LAUNCHER
  !define LAUNCHER "..\launcher\build\GameLauncher.exe"
!endif
!ifndef OUT_FILE
  !define OUT_FILE "..\launcher\build\GameLauncherSetup.exe"
!endif

!define APP_NAME "Autbot Games Launcher"
!define APP_EXE "GameLauncher.exe"
!define USER_DIR "Autbot Games Launcher"  ; the launcher's config/custom_user_dir_name
!define PUBLISHER "Autbot Games"
!define HOMEPAGE "https://zombiestore.nghtmare.com"
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\AutbotGamesLauncher"
!define SETTINGS_KEY "Software\Autbot Games\Launcher"

Name "${APP_NAME}"
OutFile "${OUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\${APP_NAME}"
InstallDirRegKey HKCU "${SETTINGS_KEY}" "InstallDir"
BrandingText "${PUBLISHER}"

VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "${APP_NAME}"
VIAddVersionKey "CompanyName" "${PUBLISHER}"
VIAddVersionKey "FileDescription" "${APP_NAME} installer"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "© 2026 ${PUBLISHER}"

; --- Interface --------------------------------------------------------------
!define MUI_ICON "icon.ico"
!define MUI_UNICON "icon.ico"
!define MUI_ABORTWARNING
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_RIGHT
!define MUI_HEADERIMAGE_BITMAP "header.bmp"
!define MUI_WELCOMEFINISHPAGE_BITMAP "wizard.bmp"
!define MUI_UNWELCOMEFINISHPAGE_BITMAP "wizard.bmp"
!define MUI_BGCOLOR "161718"
!define MUI_TEXTCOLOR "E6DCC3"
!define MUI_WELCOMEPAGE_TITLE "Welcome"
!define MUI_WELCOMEPAGE_TEXT "This puts the ${APP_NAME} on your PC.$\r$\n$\r$\nThe launcher signs you in with Google, downloads the game and keeps it up to date, with the news, deals and every build's patch notes on its front page.$\r$\n$\r$\nClick Next to continue."
!define MUI_FINISHPAGE_TITLE "All set"
!define MUI_FINISHPAGE_TEXT "The launcher is installed. Start it, sign in, and it fetches the game."
!define MUI_FINISHPAGE_RUN "$INSTDIR\${APP_EXE}"
!define MUI_FINISHPAGE_RUN_TEXT "Start the launcher"
!define MUI_FINISHPAGE_SHOWREADME ""
!define MUI_FINISHPAGE_SHOWREADME_TEXT "Put a shortcut on the desktop"
!define MUI_FINISHPAGE_SHOWREADME_FUNCTION DesktopShortcut
!define MUI_UNCONFIRMPAGE_TEXT_TOP "The launcher will be removed from your PC. Your account and everything you own stay with your Google account."

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
UninstPage custom un.GameFilesPage un.GameFilesLeave
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"

; --- Install ----------------------------------------------------------------
Function .onInit
  ; one installer at a time
  System::Call 'kernel32::CreateMutex(p 0, i 0, t "AutbotGamesLauncherSetupMutex") p .r1 ?e'
  Pop $R0
  ${If} $R0 != 0
    MessageBox MB_OK|MB_ICONEXCLAMATION "The ${APP_NAME} installer is already running."
    Abort
  ${EndIf}
FunctionEnd

Function DesktopShortcut
  CreateShortcut "$DESKTOP\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\icon.ico"
FunctionEnd

Section "Launcher" SecCore
  SectionIn RO
  SetOutPath "$INSTDIR"
  ; the launcher may be open (an update from the website): ask to close it, don't kill it
  retry:
  ClearErrors
  ${If} ${FileExists} "$INSTDIR\${APP_EXE}"
    Delete "$INSTDIR\${APP_EXE}"
    ${If} ${Errors}
      MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "The launcher is running. Close it, then press Retry." IDRETRY retry
      Abort
    ${EndIf}
  ${EndIf}
  File "/oname=${APP_EXE}" "${LAUNCHER}"
  File "icon.ico"

  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "${SETTINGS_KEY}" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "${SETTINGS_KEY}" "Version" "${VERSION}"

  CreateDirectory "$SMPROGRAMS\${APP_NAME}"
  CreateShortcut "$SMPROGRAMS\${APP_NAME}\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\icon.ico"
  CreateShortcut "$SMPROGRAMS\${APP_NAME}\Uninstall ${APP_NAME}.lnk" "$INSTDIR\Uninstall.exe"

  ; Apps & Features
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayName" "${APP_NAME}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINST_KEY}" "Publisher" "${PUBLISHER}"
  WriteRegStr HKCU "${UNINST_KEY}" "URLInfoAbout" "${HOMEPAGE}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayIcon" "$INSTDIR\icon.ico"
  WriteRegStr HKCU "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINST_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "${UNINST_KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoRepair" 1
  WriteRegDWORD HKCU "${UNINST_KEY}" "EstimatedSize" 60000
SectionEnd

; --- Uninstall --------------------------------------------------------------
Var KeepGame
Var KeepGameBox

Function un.GameFilesPage
  !insertmacro MUI_HEADER_TEXT "The game's files" "Keep the downloaded game?"
  nsDialogs::Create 1018
  Pop $0
  ${NSD_CreateLabel} 0 0 100% 36u "The launcher downloaded the game. Keep it if you're reinstalling the launcher, so it doesn't have to download it all again."
  Pop $0
  ${NSD_CreateCheckbox} 0 44u 100% 12u "Keep the game's files"
  Pop $KeepGameBox
  ${NSD_SetState} $KeepGameBox ${BST_UNCHECKED}
  nsDialogs::Show
FunctionEnd

Function un.GameFilesLeave
  ${NSD_GetState} $KeepGameBox $KeepGame
FunctionEnd

Section "Uninstall"
  Delete "$INSTDIR\${APP_EXE}"
  Delete "$INSTDIR\icon.ico"
  Delete "$INSTDIR\Uninstall.exe"
  ${If} $KeepGame != ${BST_CHECKED}
    ; the default game folder, and the one the player picked (the launcher's settings)
    RMDir /r "$INSTDIR\Game"
    ReadINIStr $0 "$APPDATA\${USER_DIR}\launcher.cfg" "launcher" "install_dir"
    ${If} $0 != ""
      StrCpy $1 $0 1
      ${If} $1 == '"'
        StrCpy $0 $0 "" 1
        StrCpy $0 $0 -1
      ${EndIf}
      ; only a folder that holds the launcher's install record, never anything else
      ${If} ${FileExists} "$0\.zmlauncher\installed.json"
        Delete "$0\*.exe"
        Delete "$0\*.pck"
        Delete "$0\*.dll"
        RMDir /r "$0\.zmlauncher"
        RMDir "$0"
      ${EndIf}
    ${EndIf}
    RMDir /r "$APPDATA\${USER_DIR}"
  ${EndIf}
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\${APP_NAME}\${APP_NAME}.lnk"
  Delete "$SMPROGRAMS\${APP_NAME}\Uninstall ${APP_NAME}.lnk"
  RMDir "$SMPROGRAMS\${APP_NAME}"
  Delete "$DESKTOP\${APP_NAME}.lnk"
  DeleteRegKey HKCU "${UNINST_KEY}"
  DeleteRegKey HKCU "${SETTINGS_KEY}"
SectionEnd
