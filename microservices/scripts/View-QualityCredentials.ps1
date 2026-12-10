# Human-operated local viewer. No credentials/tokens are printed or copied.
$ErrorActionPreference='Stop'
$bundle=Import-Clixml (Join-Path $PSScriptRoot '../../.application/quality-credentials.clixml')
Add-Type -AssemblyName System.Windows.Forms
$form=New-Object Windows.Forms.Form;$form.Text='Local SonarQube access';$form.Width=550;$form.Height=220;$form.StartPosition='CenterScreen'
$url=New-Object Windows.Forms.Label;$url.Text=$bundle.url;$url.Left=20;$url.Top=15;$url.Width=490;$form.Controls.Add($url)
$login=New-Object Windows.Forms.Label;$login.Text='Username: '+$bundle.username;$login.Left=20;$login.Top=45;$login.Width=490;$form.Controls.Add($login)
$password=New-Object Windows.Forms.TextBox;$password.Left=20;$password.Top=75;$password.Width=490;$password.ReadOnly=$true;$password.UseSystemPasswordChar=$true;$password.Text=[Net.NetworkCredential]::new('',$bundle.password).Password;$form.Controls.Add($password)
$show=New-Object Windows.Forms.CheckBox;$show.Text='Show password locally';$show.Left=20;$show.Top=110;$show.Width=250;$show.Add_CheckedChanged({$password.UseSystemPasswordChar=-not$show.Checked});$form.Controls.Add($show)
try{[void]$form.ShowDialog()}finally{$password.Text='';$form.Dispose()}
