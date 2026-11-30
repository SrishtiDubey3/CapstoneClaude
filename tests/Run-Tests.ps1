# DocSync test runner (KAN-4, Q1). Pins Pester 5.7.1 and runs the unit and integration suites.
# Usage (process-scoped bypass only; never Set-ExecutionPolicy):
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
$ErrorActionPreference = 'Stop'
Import-Module Pester -RequiredVersion 5.7.1 -Force

$configuration = New-PesterConfiguration
$configuration.Run.Path = @(
    (Join-Path -Path $PSScriptRoot -ChildPath 'unit'),
    (Join-Path -Path $PSScriptRoot -ChildPath 'integration')
)
$configuration.Run.Exit = $true
$configuration.Output.Verbosity = 'Detailed'

"Pester version: " + (Get-Module Pester).Version
Invoke-Pester -Configuration $configuration
