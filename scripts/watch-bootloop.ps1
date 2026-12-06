param([int]$Seconds = 200)
$end = (Get-Date).AddSeconds($Seconds)
$prev = ''
while ((Get-Date) -lt $end) {
  $cur = (Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
     Where-Object { $_.InstanceId -match 'VID_1782|VID_18D1' } |
     ForEach-Object { $_.FriendlyName + ' | ' + $_.InstanceId }) -join ' ;; '
  if ($cur -ne $prev) {
    $ts = Get-Date -Format 'HH:mm:ss.fff'
    if ($cur -eq '') { "$ts  <none>" } else { "$ts  $cur" }
    $prev = $cur
  }
  Start-Sleep -Milliseconds 400
}
'MONITOR END'