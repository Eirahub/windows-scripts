<#
  Kjører Pester-testene. Krever Pester 5 (Windows har bare 3.4 innebygd):

    Install-Module Pester -Scope CurrentUser -Force -SkipPublisherCheck -MinimumVersion 5.0

  Kjør i begge PowerShell-versjonene:

    powershell -NoProfile -File tests\kjor-tester.ps1
    pwsh -NoProfile -File tests\kjor-tester.ps1

  Med -PesterPath kan en lagret Pester (Save-Module) brukes i stedet for en installert.
#>
param([string]$PesterPath)
$ErrorActionPreference = "Stop"
if ($PesterPath) { Import-Module $PesterPath } else { Import-Module Pester -MinimumVersion 5.0 }
$c = New-PesterConfiguration
$c.Run.Path = $PSScriptRoot
$c.Run.PassThru = $true
$c.Output.Verbosity = "Normal"
$r = Invoke-Pester -Configuration $c
Write-Host ("PowerShell {0}: {1} bestått, {2} feilet, {3} hoppet over" -f $PSVersionTable.PSVersion, $r.PassedCount, $r.FailedCount, $r.SkippedCount)
exit $r.FailedCount
