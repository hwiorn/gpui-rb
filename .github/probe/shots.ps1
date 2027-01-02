param($Folder, $Seconds)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
New-Item -ItemType Directory -Force $Folder | Out-Null
for ($i = 0; $i -lt $Seconds; $i++) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $m = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($m)
  try { $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size); $m.Save("$Folder/$('{0:d3}' -f $i).png") } catch { Write-Output $_ }
  $g.Dispose(); $m.Dispose(); Start-Sleep -Milliseconds 900
}
