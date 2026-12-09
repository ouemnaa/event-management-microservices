param([string]$Path=(Join-Path $PSScriptRoot '../../.application/gateway-credentials.clixml'))
# Explicit human-only local viewer. No console output, browser URL or clipboard write.
# Do not run from a transcript or screen recording when choosing to reveal the password.
$ErrorActionPreference='Stop'
if(-not(Test-Path -LiteralPath $Path)){throw 'No Gateway credential bundle exists'}
$bundle=Import-Clixml -LiteralPath $Path
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$window=New-Object Windows.Forms.Form;$window.Text='Eventra - local Gateway sign-in';$window.Size=New-Object Drawing.Size(470,285);$window.StartPosition='CenterScreen';$window.FormBorderStyle='FixedDialog';$window.MaximizeBox=$false
$userLabel=New-Object Windows.Forms.Label;$userLabel.Text='Username';$userLabel.SetBounds(25,20,400,22)
$userBox=New-Object Windows.Forms.TextBox;$userBox.ReadOnly=$true;$userBox.Text=$bundle.GATEWAY_USERNAME;$userBox.SetBounds(25,44,400,27)
$passwordLabel=New-Object Windows.Forms.Label;$passwordLabel.Text='Password (masked by default)';$passwordLabel.SetBounds(25,85,400,22)
$passwordBox=New-Object Windows.Forms.TextBox;$passwordBox.ReadOnly=$true;$passwordBox.UseSystemPasswordChar=$true;$passwordBox.Text=[Net.NetworkCredential]::new('',$bundle.GATEWAY_PASSWORD).Password;$passwordBox.SetBounds(25,110,400,27)
$reveal=New-Object Windows.Forms.CheckBox;$reveal.Text='Reveal in this local dialog';$reveal.SetBounds(25,150,400,25);$reveal.Add_CheckedChanged({$passwordBox.UseSystemPasswordChar=-not$reveal.Checked})
$close=New-Object Windows.Forms.Button;$close.Text='Close';$close.SetBounds(325,190,100,30);$close.Add_Click({$window.Close()})
$window.Controls.AddRange(@($userLabel,$userBox,$passwordLabel,$passwordBox,$reveal,$close));$window.CancelButton=$close
try{$null=$window.ShowDialog()}finally{$passwordBox.Text='';$window.Dispose()}
