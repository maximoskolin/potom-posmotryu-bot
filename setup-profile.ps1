. (Join-Path $PSScriptRoot 'tg-common.ps1')

Invoke-Tg 'setMyDescription' @{ description = 'Каждое утро присылаю сводку по новым сохранённым видео из Instagram: о чём они, какие там ссылки и что это такое.' } | Out-Null
Invoke-Tg 'setMyShortDescription' @{ short_description = 'Утренняя сводка по сохранённым видео из Instagram' } | Out-Null
Invoke-Tg 'setMyCommands' @{ commands = @(
        @{ command = 'last'; description = 'Последняя сводка' },
        @{ command = 'days'; description = 'Прошлые дни' },
        @{ command = 'fav'; description = 'Избранное' },
        @{ command = 'notes'; description = 'Заметки' },
        @{ command = 'links'; description = 'Ссылки, которые ты прислал' },
        @{ command = 'help'; description = 'Что умеет бот' },
        @{ command = 'start'; description = 'Начало и кнопки' }) } | Out-Null
Write-Output 'Description and commands: ok'

$photo = Join-Path $PSScriptRoot 'avatar.mp4'
if (-not (Test-Path $photo)) { Write-Output 'Avatar: no avatar.mp4, skipped.'; return }
$answer = & curl.exe -s -m 60 -F 'photo={\"type\":\"animated\",\"animation\":\"attach://file\"}' -F "file=@$photo;type=video/mp4" "$api/setMyProfilePhoto"
Write-Output "Avatar: $answer"
