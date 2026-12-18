# Runs tb_latency under Vivado xsim for rtl / rtl_fixed at depths 128, 64, 2.
# Usage: powershell -ExecutionPolicy Bypass -File sim_latency\run_all.ps1
$ErrorActionPreference = 'Continue'
$bin  = 'C:\Xilinx\Vivado\2024.1\bin'
$root = Split-Path -Parent $PSScriptRoot            # g9_uvm_questa_v2
$tb   = Join-Path $root 'tb\standalone\tb_latency.sv'
$wdir = Join-Path $root 'dut\rtl\fullyconnected\Data'
$hex  = Join-Path $root 'dut\data\mnist_sample6_input_u8.hex'
$lists = @{ 'rtl' = 'rtl\rtl_files.f'; 'rtl_fixed' = 'rtl\rtl_files_fixed.f' }

foreach ($ver in 'rtl', 'rtl_fixed') {
  foreach ($depth in 128, 64, 2) {
    $run = Join-Path $PSScriptRoot ("{0}_d{1}" -f $ver, $depth)
    New-Item -ItemType Directory -Force $run | Out-Null
    $lines = Get-Content (Join-Path $root $lists[$ver]) | Select-Object -Skip 1 | Where-Object { $_.Trim() -ne '' }
    $abs = foreach ($l in $lines) { '"' + (Join-Path $root ($l.Trim() -replace '/', '\')) + '"' }
    $abs += '"' + $tb + '"'
    Set-Content -Encoding ascii (Join-Path $run 'files.f') $abs
    Copy-Item (Join-Path $wdir 'weights_*.txt') $run -Force
    Copy-Item $hex $run -Force
    Push-Location $run
    $inc = Join-Path $root "dut\$ver\conv"
    "=== $ver depth $depth" | Write-Output
    # Run through cmd so the quotes around DEPTH=<n> survive (cmd splits on '=' otherwise).
    cmd /c "`"$bin\xvlog.bat`" --sv -i `"$inc`" -f files.f > xvlog.out 2>&1";  "xvlog exit $LASTEXITCODE"
    cmd /c "`"$bin\xelab.bat`" tb_latency -generic_top `"DEPTH=$depth`" -timescale 1ns/1ps -s lat > xelab.out 2>&1"; "xelab exit $LASTEXITCODE"
    cmd /c "`"$bin\xsim.bat`" lat -runall -log sim.log > xsim.out 2>&1"; "xsim exit $LASTEXITCODE"
    if (Test-Path sim.log) { Select-String -Path sim.log -Pattern '^RESULT' | ForEach-Object { $_.Line } }
    Pop-Location
  }
}
