#Requires -Version 7.3
<#
.SYNOPSIS
Registers the scheduled task that starts localswim when this Windows user signs in.

.DESCRIPTION
Compiles scripts\LocalswimTaskLauncher.cs into -LauncherDirectory, by default
%LOCALAPPDATA%\localswim-v2\bin, and registers a task that runs it at every logon of the current
user. The launcher starts scripts\Start-Localswim.ps1 in PowerShell with no window, waits for it,
and returns its exit code, so the task's Last Run Result is the script's own. It tries PowerShell
3 times, 20 seconds apart, and writes each failure to the start log.

The task runs 15 seconds after sign-in, at standard rights as an interactive principal, because
the launch credentials are protected with this user's DPAPI key, and at normal priority, which
the service inherits. If Windows fails to start the launcher, Task Scheduler retries up to 3
times, a minute apart; a nonzero exit from the script is not retried.
It has no time limit, ignores a second start while one runs, and runs on battery. Running this
again rebuilds the launcher and replaces the task.

-StartArguments passes arguments to Start-Localswim.ps1; tests use it with -Disposable, a
different -TaskName and their own -LauncherDirectory. -NoStart registers the task without running
it now.

Uninstall with: Unregister-ScheduledTask -TaskName 'localswim service' -Confirm:$false

.EXAMPLE
pwsh -NoProfile -File scripts\Install-LocalswimLogonTask.ps1
#>
[CmdletBinding()]
param(
    [string]$TaskName = 'localswim service',
    [string[]]$StartArguments = @(),
    [string]$LauncherDirectory = (Join-Path $env:LOCALAPPDATA 'localswim-v2\bin'),
    [switch]$NoStart
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'The logon task exists only on Windows.' }

$pwsh = (Get-Command pwsh).Source
$script = Join-Path $PSScriptRoot 'Start-Localswim.ps1'
$log = Join-Path $env:LOCALAPPDATA 'localswim-v2\logs\start.log'
for ($i = 0; $i -lt $StartArguments.Count; $i++) {
    if ($StartArguments[$i] -match '^-LogFile:(.+)$') {
        $log = $Matches[1]
    }
    elseif ($StartArguments[$i] -eq '-LogFile' -and $i + 1 -lt $StartArguments.Count) {
        $log = $StartArguments[$i + 1]
    }
}
# Quoting stays simple by refusing the values Windows argument rules treat specially.
foreach ($value in @($log, $pwsh, $script) + $StartArguments) {
    if ($value -eq '' -or $value.Contains('"') -or $value.EndsWith('\')) {
        throw "Argument '$value' is empty, contains a quote, or ends in a backslash, which the task's command line cannot carry."
    }
}

# Build the task launcher beside any earlier copy and rename it over that copy only after the
# compile succeeds, so a failed compile never replaces a working launcher. While the task is
# running, Windows refuses the rename; the installer then stops here and keeps the old launcher.
$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc)) { throw "The C# compiler is missing at $csc." }
New-Item -ItemType Directory -Path $LauncherDirectory -Force | Out-Null
$launcher = Join-Path $LauncherDirectory 'LocalswimTaskLauncher.exe'
$built = "$launcher.new"
& $csc /nologo /target:winexe "/out:$built" (Join-Path $PSScriptRoot 'LocalswimTaskLauncher.cs')
if ($LASTEXITCODE -ne 0) { throw "The C# compiler exited $LASTEXITCODE." }
Move-Item -LiteralPath $built -Destination $launcher -Force

$quoted = @(@($log, $pwsh, $script) + $StartArguments | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } })
$user = "$env:USERDOMAIN\$env:USERNAME"
$action = New-ScheduledTaskAction -Execute $launcher -Argument ($quoted -join ' ') -WorkingDirectory (Split-Path $PSScriptRoot)
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
$trigger.Delay = 'PT15S'
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
# Priority 4 is in Task Scheduler's normal band; the default, 7, would run the service below normal.
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -StartWhenAvailable -Priority 4 `
    -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal `
    -Settings $settings -Description "Starts localswim at sign-in ($script)." -Force | Out-Null
Write-Output "Registered '$TaskName' with the launcher $launcher."
if (-not $NoStart) {
    Start-ScheduledTask -TaskName $TaskName
    Write-Output "Started '$TaskName'. Its outcome is in $log."
}
