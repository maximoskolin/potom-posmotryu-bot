$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$tokenPath = Join-Path $PSScriptRoot 'telegram-token.txt'
$chatPath = Join-Path $PSScriptRoot 'telegram-chat.txt'

if (-not (Test-Path $tokenPath)) { throw 'No telegram-token.txt. Put the BotFather token into it.' }
$token = "$(Get-Content $tokenPath -Raw)".Trim()
if (-not $token) { throw 'telegram-token.txt is empty. Put the BotFather token into it.' }
$api = "https://api.telegram.org/bot$token"

function Invoke-Tg([string]$Method, $Params, [int]$TimeoutSec = 30) {
    $json = $Params | ConvertTo-Json -Depth 8
    $body = [Text.Encoding]::UTF8.GetBytes($json)
    (Invoke-RestMethod -Uri "$api/$Method" -Method Post -ContentType 'application/json; charset=utf-8' -Body $body -TimeoutSec $TimeoutSec).result
}

function Send-Text([string]$ChatId, [string]$Text, $Markup) {
    $p = @{ chat_id = $ChatId; text = $Text; parse_mode = 'HTML'; disable_web_page_preview = $true }
    if ($Markup) { $p.reply_markup = $Markup }
    Invoke-Tg 'sendMessage' $p | Out-Null
}

# Digest files are plain text with a few marks:
#   first line          title, bold
#   "01 — Name"         post heading, bold
#   "> text"            goes into a collapsible quote
#   "▸ Label | URL"     a link hidden under the label
function Protect-Html([string]$s) { $s.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;') }

function ConvertTo-TgBlocks([string]$Text, [bool]$Title) {
    $blocks = @()
    $quote = @()
    $first = $Title
    foreach ($line in ($Text -split "`r?`n")) {
        if ($line.Length -gt 900) { $line = $line.Substring(0, 900) + '...' }
        if ($line.StartsWith('> ')) {
            $quote += Protect-Html $line.Substring(2)
            if (($quote -join "`n").Length -lt 2500) { continue }
            $line = $null
        }
        if ($quote.Count) { $blocks += '<blockquote expandable>' + ($quote -join "`n") + '</blockquote>'; $quote = @() }
        if ($null -eq $line) { continue }
        if ($first -or $line -match '^\d{2} — ') { $blocks += '<b>' + (Protect-Html $line) + '</b>' }
        elseif ($line -match '^▸ (.+?) \| (https?://\S+)$') { $blocks += '▸ <a href="' + (Protect-Html $Matches[2]) + '">' + (Protect-Html $Matches[1]) + '</a>' }
        else { $blocks += Protect-Html $line }
        $first = $false
    }
    if ($quote.Count) { $blocks += '<blockquote expandable>' + ($quote -join "`n") + '</blockquote>' }
    $blocks
}

$favDir = Join-Path $PSScriptRoot 'favorites'
# Icons come from the bot's emoji set icons_by_chto_sohranil_bot; they need the owner's Telegram Premium.
$menu = @{ keyboard = @(@(@{ text = 'Свежее'; icon_custom_emoji_id = '5303403695587767445' }, @{ text = 'Архив'; icon_custom_emoji_id = '5305320737060466797' }), @(@{ text = 'Избранное'; icon_custom_emoji_id = '5305639840245657132' }, @{ text = 'Заметки'; icon_custom_emoji_id = '5303436229965035790' }), @(, @{ text = 'Ссылки'; icon_custom_emoji_id = '5305735257239106014' })); resize_keyboard = $true; is_persistent = $true }

$noteDir = Join-Path $PSScriptRoot 'notes'

$iconBookmark = '5305639840245657132'
$iconPencil = '5303436229965035790'
$iconCross = '5303226339208247703'
# The same icons inside message text; the letter between the tags is shown without Premium.
$markBookmark = "<tg-emoji emoji-id='$iconBookmark'>🔖</tg-emoji>"
$markPencil = "<tg-emoji emoji-id='$iconPencil'>✏️</tg-emoji>"
$markCross = "<tg-emoji emoji-id='$iconCross'>❌</tg-emoji>"

# A post is identified by its Instagram code, or by a hash of its first link.
function Get-PostCode([string]$Post) {
    if ($Post -match 'instagram\.com/(?:p|reel)/([A-Za-z0-9_-]{5,40})') { return $Matches[1] }
    if ($Post -match '(?m)^▸ .+? \| (https?://\S+)') {
        $sha = [Security.Cryptography.SHA1]::Create()
        $hash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Matches[1]))
        return 'x' + (($hash[0..5] | ForEach-Object { $_.ToString('x2') }) -join '')
    }
}

function Get-Note([string]$Code) {
    $path = Join-Path $noteDir "$Code.txt"
    if (Test-Path $path) { "$(Get-Content $path -Raw -Encoding UTF8)".Trim() }
}

function Get-PostButtons([string]$Code) {
    if (Test-Path (Join-Path $favDir "$Code.md")) { $fav = @{ text = 'Из избранного'; icon_custom_emoji_id = $iconCross; callback_data = "u:$Code" } }
    else { $fav = @{ text = 'В избранное'; icon_custom_emoji_id = $iconBookmark; callback_data = "f:$Code" } }
    $rows = @(, @($fav, @{ text = 'Заметка'; icon_custom_emoji_id = $iconPencil; callback_data = "n:$Code" }))
    if (Get-Note $Code) { $rows += , @(, @{ text = 'Удалить заметку'; icon_custom_emoji_id = $iconCross; callback_data = "x:$Code" }) }
    if (Test-Path (Join-Path $PSScriptRoot "added\$Code.md")) { $rows += , @(, @{ text = 'Удалить из ссылок'; icon_custom_emoji_id = $iconCross; callback_data = "r:$Code" }) }
    @{ inline_keyboard = $rows }
}

# Paragraphs of a digest file: the header, one per post, closing notes.
function Get-Paragraphs([string]$File) {
    $text = "$(Get-Content $File -Raw -Encoding UTF8)".Trim()
    @($text -split '\r?\n\s*\r?\n' | Where-Object { $_.Trim() })
}

# Sends one paragraph; a post gets the favourites button under its last message.
function Send-Paragraph([string]$ChatId, [string]$Paragraph, [bool]$Title) {
    $markup = $null
    if ($Paragraph -match '^\d{2} — ') {
        $code = Get-PostCode $Paragraph
        if ($code) { $markup = Get-PostButtons $code }
    }
    $blocks = @(ConvertTo-TgBlocks $Paragraph.Trim() $Title)
    if ($markup) {
        $note = Get-Note $code
        if ($note) { $blocks += $markPencil + ' <i>' + (Protect-Html $note) + '</i>' }
    }
    $part = ''
    foreach ($block in $blocks) {
        # An empty message is refused, so a long first block does not flush.
        if ($part -and $part.Length + $block.Length + 1 -gt 4000) { Send-Text $ChatId $part; $part = '' }
        $part += $block + "`n"
    }
    if ($part.Trim()) { Send-Text $ChatId $part $markup }
}

function Send-Digest([string]$ChatId, [string]$File) {
    $paragraphs = Get-Paragraphs $File
    if (-not $paragraphs.Count) { throw 'The digest file is empty.' }
    $title = $true
    foreach ($paragraph in $paragraphs) { Send-Paragraph $ChatId $paragraph $title; $title = $false }
}
