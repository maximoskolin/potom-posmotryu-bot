. (Join-Path $PSScriptRoot 'tg-common.ps1')
. (Join-Path $PSScriptRoot 'ai.ps1')
. (Join-Path $PSScriptRoot 'links.ps1')

# Only one copy may poll Telegram at a time.
$created = $false
$mutex = New-Object Threading.Mutex $true, 'Local\chto-sohranil-bot', ([ref]$created)
if (-not $created) { Write-Output 'The bot is already running.'; return }

$owner = "$(Get-Content $chatPath -Raw)".Trim()
$digests = Join-Path $PSScriptRoot 'digests'

$btnLast = 'Свежее'
$btnDays = 'Архив'
$months = 'января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря'

function Get-Days {
    @(Get-ChildItem $digests -Filter '*.md' | Where-Object { $_.BaseName -match '^\d{4}-\d{2}-\d{2}$' } | Sort-Object Name -Descending)
}

function Show-Last {
    $days = Get-Days
    if ($days.Count) { Send-Digest $owner $days[0].FullName }
    else { Send-Text $owner 'Пока нет ни одной сводки.' $menu }
}

function Show-Days {
    $days = Get-Days | Select-Object -First 30
    if (-not $days) { Send-Text $owner 'Пока нет ни одной сводки.' $menu; return }
    $rows = @()
    foreach ($d in $days) {
        $date = [datetime]::ParseExact($d.BaseName, 'yyyy-MM-dd', $null)
        $label = '{0} {1}' -f $date.Day, $months[$date.Month - 1]
        $rows += , @(@{ text = $label; callback_data = "d:$($d.BaseName)" })
    }
    Send-Text $owner '<b>АРХИВ</b>' @{ inline_keyboard = $rows }
}

$btnFav = 'Избранное'

function Show-Favorites {
    $files = @(Get-ChildItem $favDir -Filter '*.md' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)
    if (-not $files.Count) { Send-Text $owner 'В избранном пока пусто. Нажми «☆ В избранное» под любым видео.' $menu; return }
    Send-Text $owner "<b>ИЗБРАННОЕ: $($files.Count)</b>" $menu
    foreach ($f in $files) { Send-Paragraph $owner "$(Get-Content $f.FullName -Raw -Encoding UTF8)".Trim() $false }
}

# Newest first, one entry per post.
function Get-AllPosts {
    $known = @{}
    # A digest entry wins over an added link with the same code.
    $posts = @(foreach ($day in (Get-Days)) {
            # A digest arrives in the morning, so links sent later that day are newer.
            $date = [datetime]::ParseExact($day.BaseName, 'yyyy-MM-dd', $null).AddHours(8)
            $place = 0
            foreach ($p in (Get-Paragraphs $day.FullName)) {
                if ($p -notmatch '^\d{2} — ') { continue }
                $code = Get-PostCode $p
                if ($code -and -not $known.ContainsKey($code)) { $known[$code] = $true; [pscustomobject]@{ Code = $code; Text = $p; Date = $date; Place = $place++ } }
            }
        })
    $posts += @(foreach ($f in (Get-AddedFiles)) {
            if (-not $known.ContainsKey($f.BaseName)) { [pscustomobject]@{ Code = $f.BaseName; Text = "$(Get-Content $f.FullName -Raw -Encoding UTF8)".Trim(); Date = $f.CreationTime; Place = 0 } }
        })
    # Place keeps the order inside one digest.
    $posts | Sort-Object @{ Expression = 'Date'; Descending = $true }, @{ Expression = 'Place' }
}

function Find-Posts([string]$Query) {
    $words = @($Query.ToLower() -split '\s+' | Where-Object { $_ })
    $found = @(Get-AllPosts | Where-Object {
            $hay = ("$($_.Text)`n$(Get-Note $_.Code)").ToLower()
            @($words | Where-Object { -not $hay.Contains($_) }).Count -eq 0
        })
    if (-not $found.Count) { Send-Text $owner "По запросу «$(Protect-Html $Query)» ничего не нашёл." $menu; return }
    $shown = @($found | Select-Object -First 8)
    Send-Text $owner "<b>ПОИСК: $(Protect-Html $Query)</b>`nНайдено: $($found.Count), показываю: $($shown.Count)" $menu
    foreach ($post in $shown) { Send-Paragraph $owner $post.Text $false }
}

# The post code is hidden in the link behind the pencil, so the reply needs no stored state.
function Request-Note([string]$Code) {
    $post = Get-AllPosts | Where-Object { $_.Code -ceq $Code } | Select-Object -First 1
    $name = 'видео'
    if ($post -and $post.Text -match '^\d{2} — ([^\r\n]+)') { $name = '«' + (Protect-Html $Matches[1]) + '»' }
    Send-Text $owner "<a href=`"https://t.me/chto_sohranil_bot?start=note_$Code`">✎</a> Заметка к $name`nНапиши её ответом на это сообщение." @{ force_reply = $true; input_field_placeholder = 'Например: попробовать на выходных' }
}

function Get-NoteCode($Prompt) {
    if (-not $Prompt.from.is_bot) { return }
    foreach ($e in $Prompt.entities) { if ($e.url -cmatch '\?start=note_([A-Za-z0-9_-]{5,40})$') { return $Matches[1] } }
}

function Save-Note([string]$Code, [string]$Text) {
    $path = Join-Path $noteDir "$Code.txt"
    if ($Text.Trim() -eq '-') { Remove-Item $path -ErrorAction SilentlyContinue; Send-Text $owner 'Заметку удалил.' $menu; return }
    New-Item -ItemType Directory -Force $noteDir | Out-Null
    $short = if ($Text.Length -gt 500) { $Text.Substring(0, 500) } else { $Text }
    [IO.File]::WriteAllText($path, $short.Trim(), (New-Object Text.UTF8Encoding $false))
    Send-Text $owner '✎ Заметку сохранил.' $menu
}

# Links written in a message, including ones hidden under words.
function Get-Links($Message) {
    $text = if ($Message.text) { $Message.text } else { $Message.caption }
    $entities = if ($Message.text) { $Message.entities } else { $Message.caption_entities }
    $links = foreach ($e in $entities) {
        if ($e.type -eq 'text_link') { $e.url }
        elseif ($e.type -eq 'url') { $text.Substring($e.offset, $e.length) }
    }
    @($links | ForEach-Object { if ($_ -notmatch '^[a-z]+://') { "https://$_" } else { $_ } } |
            Where-Object { $_ -match '^https?://\S+$' } | Select-Object -Unique)
}

function Show-Notes {
    $files = @(Get-ChildItem $noteDir -Filter '*.txt' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)
    if (-not $files.Count) { Send-Text $owner 'Заметок пока нет. Нажми «✎ Заметка» под любым видео.' $menu; return }
    Send-Text $owner "<b>ЗАМЕТКИ: $($files.Count)</b>" $menu
    $posts = @(Get-AllPosts)
    foreach ($f in $files) {
        $post = $posts | Where-Object { $_.Code -ceq $f.BaseName } | Select-Object -First 1
        # Send-Paragraph adds the note itself under the post.
        if ($post) { Send-Paragraph $owner $post.Text $false }
        else { Send-Text $owner ('✎ <i>' + (Protect-Html (Get-Note $f.BaseName)) + '</i>') @{ inline_keyboard = @(, @(, @{ text = '✕ Удалить заметку'; callback_data = "x:$($f.BaseName)" })) } }
    }
}

function Add-Favorite([string]$Code) {
    $post = Get-AllPosts | Where-Object { $_.Code -ceq $Code } | Select-Object -First 1
    if (-not $post) { return $false }
    New-Item -ItemType Directory -Force $favDir | Out-Null
    [IO.File]::WriteAllText((Join-Path $favDir "$Code.md"), $post.Text, (New-Object Text.UTF8Encoding $false))
    $true
}

function Show-Welcome {
    Send-Text $owner "<b>ПОТОМ ПОСМОТРЮ</b>`n`nКаждое утро: новые видео из «Сохранённого», ссылки и что это такое.`n`n<tg-emoji emoji-id='5303403695587767445'>⚡</tg-emoji> Свежее: последняя сводка`n<tg-emoji emoji-id='5305320737060466797'>📦</tg-emoji> Архив: прошлые дни`n<tg-emoji emoji-id='5305639840245657132'>🔖</tg-emoji> Избранное: что отложено`n<tg-emoji emoji-id='5303436229965035790'>✏️</tg-emoji> Заметки: что ты записал`n<tg-emoji emoji-id='5305735257239106014'>📎</tg-emoji> Ссылки: то, что ты прислал`n`nНапиши слово, и я найду его в сводках и заметках.`nЗадай вопрос фразой, и ответит DeepSeek.`nОтветь на карточку, и вопрос будет именно о ней.`nПришли или перешли ссылку, и я разберу её и добавлю в «Ссылки»." $menu
}

$offset = 0
while ($true) {
    try {
        $updates = Invoke-Tg 'getUpdates' @{ offset = $offset; timeout = 50 } 70
        foreach ($u in $updates) {
            $offset = $u.update_id + 1
            if ($u.callback_query) {
                $q = $u.callback_query
                if ("$($q.from.id)" -ne $owner) { continue }
                if ($q.data -cmatch '^x:([A-Za-z0-9_-]{5,40})$') {
                    $code = $Matches[1]
                    Remove-Item (Join-Path $noteDir "$code.txt") -ErrorAction SilentlyContinue
                    Invoke-Tg 'answerCallbackQuery' @{ callback_query_id = $q.id; text = 'Заметку удалил' } | Out-Null
                    $keys = if (Get-AllPosts | Where-Object { $_.Code -ceq $code }) { Get-PostButtons $code } else { @{ inline_keyboard = @() } }
                    Invoke-Tg 'editMessageReplyMarkup' @{ chat_id = $owner; message_id = $q.message.message_id; reply_markup = $keys } | Out-Null
                    Send-Text $owner '✕ Заметку удалил.' $menu
                    continue
                }
                if ($q.data -cmatch '^r:([A-Za-z0-9_-]{5,40})$') {
                    $code = $Matches[1]
                    Remove-Added $code
                    Invoke-Tg 'answerCallbackQuery' @{ callback_query_id = $q.id; text = 'Удалил из ссылок' } | Out-Null
                    # Telegram refuses to delete old messages; then only the buttons go.
                    try { Invoke-Tg 'deleteMessage' @{ chat_id = $owner; message_id = $q.message.message_id } | Out-Null }
                    catch { Invoke-Tg 'editMessageReplyMarkup' @{ chat_id = $owner; message_id = $q.message.message_id; reply_markup = @{ inline_keyboard = @() } } | Out-Null }
                    Send-Text $owner '✕ Удалил из ссылок.' $menu
                    continue
                }
                if ($q.data -cmatch '^n:([A-Za-z0-9_-]{5,40})$') {
                    $code = $Matches[1]
                    Invoke-Tg 'answerCallbackQuery' @{ callback_query_id = $q.id } | Out-Null
                    Request-Note $code
                    continue
                }
                if ($q.data -cmatch '^([fu]):([A-Za-z0-9_-]{5,40})$') {
                    $action = $Matches[1]; $code = $Matches[2]
                    if ($action -eq 'f') { $note = if (Add-Favorite $code) { 'Добавил в избранное' } else { 'Не нашёл это видео в сводках' } }
                    else { Remove-Item (Join-Path $favDir "$code.md") -ErrorAction SilentlyContinue; $note = 'Убрал из избранного' }
                    Invoke-Tg 'answerCallbackQuery' @{ callback_query_id = $q.id; text = $note } | Out-Null
                    Invoke-Tg 'editMessageReplyMarkup' @{ chat_id = $owner; message_id = $q.message.message_id; reply_markup = (Get-PostButtons $code) } | Out-Null
                    continue
                }
                Invoke-Tg 'answerCallbackQuery' @{ callback_query_id = $q.id } | Out-Null
                if ($q.data -match '^d:(\d{4}-\d{2}-\d{2})$') {
                    $file = Join-Path $digests "$($Matches[1]).md"
                    if (Test-Path $file) { Send-Digest $owner $file }
                }
                continue
            }
            # Messages from anyone but the owner are ignored.
            if ("$($u.message.chat.id)" -ne $owner) { continue }
            $m = $u.message
            $text = "$($m.text)".Trim()
            # Keyboards sent earlier still have an icon before the word.
            $button = $text -replace '^[●○▪▫★✎✚] ', ''
            if ($button -eq $btnFav -or $text -eq '/fav') { Show-Favorites }
            elseif ($button -eq 'Заметки' -or $text -eq '/notes') { Show-Notes }
            elseif ($button -eq $btnLast -or $text -eq '/last') { Show-Last }
            elseif ($button -eq $btnDays -or $text -eq '/days') { Show-Days }
            elseif ($button -eq 'Ссылки' -or $button -eq 'Добавленное' -or $text -eq '/links' -or $text -eq '/added') { Show-Added }
            elseif ($code = Get-NoteCode $m.reply_to_message) { if ($text) { Save-Note $code $text } }
            else {
                $links = Get-Links $m
                if ($links.Count) { Add-Links $links }
                elseif ($text -and -not $text.StartsWith('/') -and (Get-AiKey) -and ($focus = Get-RepliedText $m)) { Ask-Posts $text $focus }
                elseif ($text -and -not $text.StartsWith('/') -and -not $m.forward_origin) {
                    # One word is a plain search; a phrase or a question goes to DeepSeek.
                    if ($text -match '\s|\?' -and (Get-AiKey)) { Ask-Posts $text } else { Find-Posts $text }
                }
                else { Show-Welcome }
            }
        }
    } catch {
        Write-Output "$(Get-Date -Format s) error: $($_.Exception.Message)"
        Start-Sleep -Seconds 5
    }
}
