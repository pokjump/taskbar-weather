Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
exe = dir & "\TaskbarWeather.exe"
If fso.FileExists(exe) Then
  cmd = """" & exe & """"
Else
  cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File """ & dir & "\TaskbarWeather.ps1"""
End If
CreateObject("WScript.Shell").Run cmd, 0, False
