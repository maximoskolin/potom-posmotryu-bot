<img src="docs/header.png" alt="Потом посмотрю" width="100%">

# Потом посмотрю

Личный Telegram-бот для того, что сохраняешь «на потом» и не открываешь: видео из Instagram и ссылки.

*Watch later: a personal Telegram bot for saved Instagram videos and links, with notes, favourites, search and AI answers (DeepSeek via OpenRouter). Written in PowerShell. The bot speaks Russian.*

## Что умеет

- Показывает сводки по сохранённым видео: о чём они и какие там ссылки.
- Принимает ссылки: читает страницу и кратко описывает её через DeepSeek.
- Избранное, заметки, архив и поиск по словам.
- Отвечает на вопросы о сохранённом (DeepSeek через OpenRouter, с поиском в интернете).

## Как устроен

PowerShell 5.1, Telegram Bot API (long polling), OpenRouter. Данные хранятся в обычных текстовых файлах, без базы данных.

Сами сводки из Instagram бот не собирает: их готовит отдельная запланированная задача Claude через браузер. В этом репозитории её нет.

| Файл | Назначение |
|---|---|
| `bot.ps1` | кнопки, команды, заметки, избранное |
| `ai.ps1` | вопросы к DeepSeek и проверка ссылок в ответе |
| `links.ps1` | разбор присланных ссылок |
| `tg-common.ps1` | запросы к Telegram и оформление сообщений |
| `send-telegram.ps1` | первое подключение и отправка сводки |
| `setup-profile.ps1` | описание, команды и аватарка бота |

## Защита

- Бот отвечает только владельцу.
- Ключи лежат в отдельных файлах, которых нет в репозитории.
- При чтении ссылок локальные и домашние адреса отклоняются.
- В ответах ИИ остаются только адреса из поиска или из сохранённых записей.

## Запуск

1. Создай бота у [@BotFather](https://t.me/BotFather) и положи токен в `telegram-token.txt`.
2. Для вопросов к ИИ и описания ссылок положи ключ OpenRouter в `openrouter-key.txt` (запросы платные).
3. Напиши своему боту `/start`, затем выполни:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\send-telegram.ps1 -Setup
```

4. Запусти бота:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\bot.ps1
```

В коде остались настройки под моего бота: имя `chto_sohranil_bot` в `bot.ps1`, обращение по имени в `ai.ps1`, номера значков на кнопках в `tg-common.ps1` и в приветствии в `bot.ps1`. Для своего бота замени их. Свои значки работают, только если у владельца бота есть Telegram Premium: без него убери `icon_custom_emoji_id` и теги `tg-emoji`.

Аватарка не входит в репозиторий: чтобы `setup-profile.ps1` поставил её, положи рядом свой `avatar.mp4`.
