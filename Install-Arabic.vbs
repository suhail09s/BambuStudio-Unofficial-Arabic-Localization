Option Explicit
Dim shell, fso, folder, script, command
Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
folder = fso.GetParentFolderName(WScript.ScriptFullName)
script = fso.BuildPath(folder, "Install-Arabic.ps1")
If Not fso.FileExists(script) Then
    MsgBox "Please extract all files from the ZIP archive before starting the installer.", 48, "BambuStudio-Arabic"
    WScript.Quit 1
End If
command = "powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File " & Chr(34) & script & Chr(34)
On Error Resume Next
shell.Run command, 0, False
If Err.Number <> 0 Then
    MsgBox "Could not start the installer: " & Err.Description, 16, "BambuStudio-Arabic"
    WScript.Quit 1
End If
