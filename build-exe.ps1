$ErrorActionPreference = 'Stop'

$dir = $PSScriptRoot
$exe = Join-Path $dir 'TaskbarWeather.exe'
$automation = [PSObject].Assembly.Location

$src = @'
using System;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Management.Automation;
using System.Management.Automation.Runspaces;

public static class TaskbarWeatherHost {
  [STAThread]
  public static void Main() {
    string dir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
    string script = Path.Combine(dir, "TaskbarWeather.ps1");
    try {
      InitialSessionState iss = InitialSessionState.CreateDefault();
      iss.ExecutionPolicy = Microsoft.PowerShell.ExecutionPolicy.Bypass;
      using (Runspace rs = RunspaceFactory.CreateRunspace(iss)) {
        rs.ApartmentState = ApartmentState.STA;
        rs.ThreadOptions = PSThreadOptions.UseCurrentThread;
        rs.Open();
        using (PowerShell ps = PowerShell.Create()) {
          ps.Runspace = rs;
          ps.AddScript("& '" + script.Replace("'", "''") + "'");
          ps.Invoke();
          foreach (ErrorRecord e in ps.Streams.Error) { Log(e.ToString()); }
        }
      }
    } catch (Exception ex) {
      Log(ex.GetType().Name + ": " + ex.Message);
    }
  }

  static void Log(string msg) {
    try {
      string path = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "TaskbarWeather");
      Directory.CreateDirectory(path);
      File.AppendAllText(Path.Combine(path, "error.log"),
        DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  host: " + msg + Environment.NewLine);
    } catch { }
  }
}
'@

if (Test-Path $exe) {
  Get-CimInstance Win32_Process -Filter "Name='TaskbarWeather.exe'" |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 400
  Remove-Item $exe -Force
}

Add-Type -TypeDefinition $src -OutputAssembly $exe -OutputType WindowsApplication `
  -ReferencedAssemblies $automation, 'System', 'System.Core'

if (Test-Path $exe) {
  Write-Host ('Gotowe: {0}' -f $exe)
} else {
  throw 'Nie udalo sie zbudowac TaskbarWeather.exe'
}
