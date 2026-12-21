# Age of Empires 1 Remake — Windows GUI Installer (User or Global, custom folder, Desktop/StartMenu, Uninstall)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$SrcDir = $ScriptDir
if (-not (Test-Path (Join-Path $SrcDir "AoE-Remake.exe"))) {
    $Alt = Join-Path $ScriptDir "..\dist\windows"
    if (Test-Path (Join-Path $Alt "AoE-Remake.exe")) { $SrcDir = (Resolve-Path $Alt).Path }
}

$Form = New-Object System.Windows.Forms.Form
$Form.Text = "AoE 1 Remake — Setup"
$Form.Size = New-Object System.Drawing.Size(500, 340)
$Form.StartPosition = "CenterScreen"
$Form.FormBorderStyle = "FixedDialog"
$Form.MaximizeBox = $false

$LblTitle = New-Object System.Windows.Forms.Label
$LblTitle.Text = "Age of Empires 1 Remake installieren"
$LblTitle.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
$LblTitle.Location = New-Object System.Drawing.Point(20, 15)
$LblTitle.AutoSize = $true
$Form.Controls.Add($LblTitle)

$RbUser = New-Object System.Windows.Forms.RadioButton
$RbUser.Text = "Nur für aktuellen Benutzer (kein Admin nötig)"
$RbUser.Location = New-Object System.Drawing.Point(24, 52)
$RbUser.Size = New-Object System.Drawing.Size(440, 22)
$RbUser.Checked = $true
$Form.Controls.Add($RbUser)

$RbAll = New-Object System.Windows.Forms.RadioButton
$RbAll.Text = "Global für alle Benutzer (C:\Program Files\AoE-Remake)"
$RbAll.Location = New-Object System.Drawing.Point(24, 78)
$RbAll.Size = New-Object System.Drawing.Size(440, 22)
$Form.Controls.Add($RbAll)

$LblDir = New-Object System.Windows.Forms.Label
$LblDir.Text = "Zielordner:"
$LblDir.Location = New-Object System.Drawing.Point(24, 112)
$LblDir.AutoSize = $true
$Form.Controls.Add($LblDir)

$TxtDir = New-Object System.Windows.Forms.TextBox
$TxtDir.Text = Join-Path $env:LOCALAPPDATA "AoE-Remake"
$TxtDir.Location = New-Object System.Drawing.Point(24, 134)
$TxtDir.Size = New-Object System.Drawing.Size(348, 24)
$Form.Controls.Add($TxtDir)

$BtnBrowse = New-Object System.Windows.Forms.Button
$BtnBrowse.Text = "Durchsuchen..."
$BtnBrowse.Location = New-Object System.Drawing.Point(380, 132)
$BtnBrowse.Size = New-Object System.Drawing.Size(90, 26)
$BtnBrowse.Add_Click({
    $Dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $Dlg.SelectedPath = $TxtDir.Text
    if ($Dlg.ShowDialog() -eq "OK") { $TxtDir.Text = $Dlg.SelectedPath }
})
$Form.Controls.Add($BtnBrowse)

$RbUser.Add_CheckedChanged({ if ($RbUser.Checked) { $TxtDir.Text = Join-Path $env:LOCALAPPDATA "AoE-Remake" } })
$RbAll.Add_CheckedChanged({ if ($RbAll.Checked) { $TxtDir.Text = "C:\Program Files\AoE-Remake" } })

$ChkDesktop = New-Object System.Windows.Forms.CheckBox
$ChkDesktop.Text = "Desktop-Symbol erstellen"
$ChkDesktop.Checked = $true
$ChkDesktop.Location = New-Object System.Drawing.Point(24, 174)
$ChkDesktop.Size = New-Object System.Drawing.Size(260, 22)
$Form.Controls.Add($ChkDesktop)

$ChkMenu = New-Object System.Windows.Forms.CheckBox
$ChkMenu.Text = "Startmenü-Eintrag erstellen"
$ChkMenu.Checked = $true
$ChkMenu.Location = New-Object System.Drawing.Point(24, 198)
$ChkMenu.Size = New-Object System.Drawing.Size(260, 22)
$Form.Controls.Add($ChkMenu)

$ChkOrig = New-Object System.Windows.Forms.CheckBox
$ChkOrig.Text = "Vorhandenen 'original_assets/'-Ordner mitkopieren"
$ChkOrig.Checked = (Test-Path (Join-Path $SrcDir "original_assets"))
$ChkOrig.Enabled = (Test-Path (Join-Path $SrcDir "original_assets"))
$ChkOrig.Location = New-Object System.Drawing.Point(24, 222)
$ChkOrig.Size = New-Object System.Drawing.Size(380, 22)
$Form.Controls.Add($ChkOrig)

$BtnInstall = New-Object System.Windows.Forms.Button
$BtnInstall.Text = "Installieren"
$BtnInstall.Location = New-Object System.Drawing.Point(280, 256)
$BtnInstall.Size = New-Object System.Drawing.Size(95, 32)
$BtnInstall.Add_Click({
    $Dest = $TxtDir.Text.Trim()
    if (-not (Test-Path (Join-Path $SrcDir "AoE-Remake.exe"))) {
        [System.Windows.Forms.MessageBox]::Show("AoE-Remake.exe wurde nicht gefunden.", "Fehler")
        return
    }
    New-Item -ItemType Directory -Force -Path $Dest | Out-Null
    Copy-Item (Join-Path $SrcDir "AoE-Remake.exe") $Dest -Force
    Copy-Item (Join-Path $SrcDir "aoe_godot.dll") $Dest -Force
    if (Test-Path (Join-Path $SrcDir "aoe-server.exe")) { Copy-Item (Join-Path $SrcDir "aoe-server.exe") $Dest -Force }
    if ($ChkOrig.Checked -and (Test-Path (Join-Path $SrcDir "original_assets"))) {
        Copy-Item (Join-Path $SrcDir "original_assets") $Dest -Recurse -Force
    }
    $Wsh = New-Object -ComObject WScript.Shell
    if ($ChkDesktop.Checked) {
        $Desk = if ($RbAll.Checked) { [Environment]::GetFolderPath("CommonDesktopDirectory") } else { [Environment]::GetFolderPath("Desktop") }
        $Lnk = $Wsh.CreateShortcut((Join-Path $Desk "AoE 1 Remake.lnk"))
        $Lnk.TargetPath = Join-Path $Dest "AoE-Remake.exe"
        $Lnk.WorkingDirectory = $Dest
        $Lnk.Save()
    }
    if ($ChkMenu.Checked) {
        $MenuRoot = if ($RbAll.Checked) { [Environment]::GetFolderPath("CommonPrograms") } else { [Environment]::GetFolderPath("Programs") }
        $MenuDir = Join-Path $MenuRoot "AoE 1 Remake"
        New-Item -ItemType Directory -Force -Path $MenuDir | Out-Null
        $Lnk = $Wsh.CreateShortcut((Join-Path $MenuDir "AoE 1 Remake.lnk"))
        $Lnk.TargetPath = Join-Path $Dest "AoE-Remake.exe"
        $Lnk.WorkingDirectory = $Dest
        $Lnk.Save()
    }
    $Uninst = Join-Path $Dest "Uninstall-AoE-Remake.ps1"
    "Remove-Item -Recurse -Force '$Dest'; Write-Host 'Deinstalliert.'" | Set-Content $Uninst -Encoding UTF8
    [System.Windows.Forms.MessageBox]::Show("Installation nach $Dest abgeschlossen!", "AoE 1 Remake Setup")
    $Form.Close()
})
$Form.Controls.Add($BtnInstall)

$BtnCancel = New-Object System.Windows.Forms.Button
$BtnCancel.Text = "Abbrechen"
$BtnCancel.Location = New-Object System.Drawing.Point(382, 256)
$BtnCancel.Size = New-Object System.Drawing.Size(90, 32)
$BtnCancel.Add_Click({ $Form.Close() })
$Form.Controls.Add($BtnCancel)

[void]$Form.ShowDialog()
