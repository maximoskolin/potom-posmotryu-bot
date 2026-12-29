param(
    [string]$File,
    [switch]$Setup
)

. (Join-Path $PSScriptRoot 'tg-common.ps1')

if ($Setup) {
    $updates = (Invoke-RestMethod -Uri "$api/getUpdates").result
    $last = $updates | Where-Object { $_.message.chat.type -eq 'private' } | Select-Object -Last 1
    if (-not $last) { throw 'The bot has no messages. Open your bot in Telegram, press Start, then run this again.' }
    $chat = $last.message.chat
    Set-Content -Path $chatPath -Value $chat.id -Encoding ascii
    Send-Text "$($chat.id)" 'OK: the morning digest will arrive here.'
    Write-Output "Connected to: $($chat.first_name) @$($chat.username). A test message was sent."
    return
}

if (-not $File) { throw 'Use -Setup or -File <path>.' }
if (-not (Test-Path $chatPath)) { throw 'Not connected yet. Run send-telegram.ps1 -Setup first.' }
Send-Digest "$(Get-Content $chatPath -Raw)".Trim() $File
Write-Output 'Sent.'
