<div align="center">

# SecretBar

**Секреты, которыми ваш AI-агент пользуется по имени и никогда не видит. Команда `secret` и приложение SecretBar в строке меню хранят их в Secure Enclave вашего Mac.**

[English](README.md) · **Русский** · [Сайт](https://secretbar.github.io/ru/)

![macOS](https://img.shields.io/badge/macOS-only-000000?logo=apple&logoColor=white)
![bash 3.2](https://img.shields.io/badge/bash-3.2-4EAA25?logo=gnubash&logoColor=white)
![deps](https://img.shields.io/badge/dependencies-none-blue)
[![CI](https://github.com/secretbar/secretbar/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/secretbar/secretbar/actions/workflows/release.yml)
![Touch ID](https://img.shields.io/badge/Touch%20ID-optional-lightgrey)

[Быстрый старт](#быстрый-старт) ·
[Как это работает](#как-это-работает) ·
[Возможности](#возможности) ·
[Команды](#команды) ·
[Безопасность](#безопасность) ·
[FAQ](#faq)

</div>

---

```console
$ secret ask GITHUB_TOKEN "Токен из github.com/settings/tokens"   # окно macOS, скрытый ввод
stored: GITHUB_TOKEN

$ secret run --mask GITHUB_TOKEN -- sh -c 'echo "token is $GITHUB_TOKEN"'
token is ***

$ secret ls -l
SHOP_DB_PASSWORD        2026-12-31  shop: пароль учётки PostgreSQL
GITHUB_TOKEN                        GitHub, личный токен для gh
```

Пароли, токены и ключи API лежат в хранилище Secure Enclave: каждое значение зашифровано ключом
из чипа Mac и открывается только после Touch ID или Apple Watch. До переезда они лежат в
отдельном keychain `secrets`, его видно в Keychain Access. Команда `secret` подставляет их в
окружение процесса по имени. Значение человек вводит в окно со скрытым полем, а не в чат агента.
Агент работает только с именами.

## Быстрый старт

```sh
brew install secretbar/tap/secretbar   # команда, оба helper, автодополнение zsh
secret init                               # создать keychain и задать его пароль
secret ask MY_TOKEN                       # положить первый секрет
secret run --mask MY_TOKEN -- ./deploy.sh
```

Хук Claude Code и приложение SecretBar (для него нужен Xcode):

```sh
"$(brew --prefix secretbar)/libexec/install.sh" --claude-hook --app
```

Из исходников:

```sh
git clone https://github.com/secretbar/secretbar && cd secretbar
./install.sh --claude-hook     # symlink в ~/.local/bin, helper, автодополнение zsh, хук
```

Нужен только macOS. Команда работает на `bash` 3.2 и системных `security`, `osascript`,
`perl`, `openssl`, `xxd`. Для Touch ID в файловом keychain нужен `swiftc` из Command Line Tools
(`xcode-select --install`).

Без сертификата Apple Development helper получает подпись ad-hoc. После обновления, которое
меняет helper хранилища Secure Enclave, команда попросит `secret touchid repair`: одно касание
Touch ID.

### Хранилище Secure Enclave

Helper `build/secret-vault` собирает `swiftc` из Command Line Tools. Xcode, Apple ID и
provisioning profile ему не нужны, срока у подписи нет. Если в системе есть сертификат Apple
Development, `install.sh` подписывает helper им: тогда пересборка не меняет доступ к ключу.

```sh
./install.sh                                 # собирает build/secret-vault
secret migrate --backup ~/secrets-before.bak # копия, перенос, сверка, удаление старых копий
secret touchid status                        # store: secure enclave
secret migrate --back                        # обратно в файловый keychain
```

- Файл `~/.local/share/secret/vault` зашифрован целиком: имён и комментариев в нём не видно.
- Каждое значение внутри ещё зашифровано открытым ключом из Secure Enclave. Закрытый ключ
  работает только после Touch ID, Apple Watch или пароля Mac. Запись идёт без Touch ID.
- Ключ файла и grace лежат в записи keychain входа. Без вопроса её читает только helper.
- Если запись keychain изменила другая программа, helper останавливается и окно пароля не
  показывает. `secret touchid repair` после одного касания восстанавливает запись из файла.
- Grace скользящий: 30 минут без запросов, не больше 8 часов. Блокировка экрана, сон и
  `secret lock` заканчивают его сразу.

## Как это работает

```mermaid
sequenceDiagram
    autonumber
    actor H as Человек
    participant A as Агент
    participant S as secret
    participant K as keychain secrets
    A->>S: secret ask DB_PASS
    S->>H: окно macOS, скрытое поле
    H->>S: значение
    S->>K: запись (через stdin, не через argv)
    A->>S: secret run --mask DB_PASS -- psql
    opt Touch ID включён
        S->>H: Touch ID: "use DB_PASS for psql"
    end
    S->>K: чтение
    S->>S: значение в окружение psql
    S-->>A: вывод psql, значение заменено на ***
```

Значение идёт мимо контекста агента и при записи, и при чтении. Если агент всё же
пробует вывести значение (`secret get`, `cat .env`, `security find-generic-password -w`), хук
Claude Code останавливает команду.

## Возможности

| | |
|---|---|
| **Скрытый ввод** | `secret ask` открывает окно macOS. Значение вводит человек, агент видит только `stored: NAME` |
| **Генерация** | `secret gen` создаёт случайный пароль сразу в keychain, его не видит никто |
| **Маскировка вывода** | `secret run --mask` заменяет значения на `***` в stdout и stderr, в том числе в base64 и URL-кодировании. Под Claude Code включена всегда |
| **Ссылки в `.env`** | `TOKEN=secret:MY_TOKEN` вместо значения; `secret import` переносит готовый `.env` |
| **Приложение «Пароли»** | `secret passwords push NAME --site SITE --user USER` кладёт значение в «Пароли» macOS (связка ключей iCloud), `status` сравнивает без значений. Код, который показывает macOS, вводится в окне SecretBar |
| **Cookie Safari** | `secret cookie pull` переносит cookie сессии из Safari в хранилище, и агент работает на сайте без API. Значение не попадает в чат |
| **Вкладка Safari** | `secret safari fill` вставляет значение в форму открытой вкладки Safari, `secret safari fetch` отправляет запрос с сессией этой вкладки. Каждый запуск вы подтверждаете в окне |
| **Журнал доступа** | `secret log`: кто (`agent` или `human`), когда, какие секреты. Значений в журнале нет |
| **Хук Claude Code** | останавливает команды агента, которые печатают значения |
| **Touch ID** | в хранилище Secure Enclave ключ из чипа Mac работает только после Touch ID или Apple Watch. В файловом keychain — защищённый режим: значения читает только подписанный helper |
| **Буфер обмена** | `secret copy` очищает буфер через 30 секунд |
| **Срок жизни** | `-x 2026-12-31`, `secret ls --expiring`, предупреждение при использовании |
| **Поиск по смыслу** | `secret ls --ask "smtp биллинга"`: модель на устройстве из macOS 27, только имена и комментарии, без сети |
| **Бэкап** | `secret export` / `restore`: один файл, AES-256 под отдельным паролем |
| **Автодополнение** | имена секретов по Tab в zsh, без запроса к keychain |

## Команды

**Каждый день**

```sh
secret ask NAME ["подсказка"]        # положить значение через окно
secret run --mask NAME -- cmd        # запустить cmd с секретом в окружении
secret run --mask -e .env -- cmd     # то же, ссылки secret:NAME из .env
secret ls -l                         # имена, сроки, комментарии
secret copy NAME                     # в буфер обмена на 30 секунд
```

**Работа с записями**

```sh
secret gen -l 32 -s symbols -c "комментарий" NAME
secret set -c "комментарий" -x 2026-12-31 NAME < file
secret note NAME "новый комментарий"
secret expire NAME 2027-01-31        # или none
secret mv OLD NEW
secret rm NAME
```

**GitHub Actions**

```sh
secret gh DEPLOY_KEY -R owner/repo             # окно подтверждения, потом gh secret set
secret gh PROD_DB_URL DATABASE_URL -R owner/repo -e production
```

GitHub хранит значение зашифрованным и не отдаёт его обратно. Команде нужен `gh` с
`gh auth login`. Сеть нужна только `secret gh`.

**Приложение «Пароли» (связка ключей iCloud)**

```sh
secret passwords push SHOP_ADMIN_PASSWORD --site shop.example.com --user admin   # создать или обновить запись
secret passwords push SHOP_ADMIN_PASSWORD      # потом: связь сохранена
secret passwords status                        # совпадает, отличается или нет — для каждой связи; без значений
secret passwords pull WIKI_PASSWORD --site wiki.example.com --user editor
```

У Apple нет API для записи в «Пароли». Команда запускает установленный Chrome, Brave, Edge,
Vivaldi, ungoogled-chromium или Helium без окна и с пустым временным профилем. Небольшое
расширение из `helper/passwords/extension` соединяется с помощником «Паролей» macOS — тем же,
с которым работает расширение «Пароли iCloud». Каждый раз macOS показывает 6-значный код, вы
вводите его в окне SecretBar. Значение идёт зашифрованным из stdin помощника в «Пароли».
«Пароли» называют запись по сайту; удалить запись протокол не может.

**Cookie Safari**

```sh
secret cookie ls grafana.example.com                                   # имена, пути, флаги, срок, профиль; значений нет
secret cookie pull grafana.example.com grafana_session --as SHOP_GRAFANA_SESSION
secret cookie pull example.com sid --path /app --as SHOP_SID           # если подходит несколько путей
secret cookie pull example.com sid --profile PROFILE --as SHOP_SID     # только один профиль Safari
secret cookie pull example.com --all --as SHOP_JAR                     # все persistent cookie домена, один jar
```

`pull` пишет значение в хранилище через пайп, с комментарием `safari cookie DOMAIN NAME, profile PROFILE` и датой
протухания cookie, поэтому `secret ls --expiring` предупредит заранее. Что важно:

- Safari хранит cookie в файле, который macOS защищает. Выдайте **Full Disk Access** приложению,
  из которого запускаете `secret` (Terminal, iTerm). Без доступа команда печатает путь файла и
  открывает панель настроек.
- `secret` читает все профили Safari: основной и каждый профиль в `WebsiteDataStore`. `ls` показывает
  профиль в колонке `PROFILE` (`default` или ID профиля). Если один cookie есть в нескольких
  профилях, `pull` берёт тот, что протухает позже. `--profile ID` читает только один профиль.
- В файле лежат только persistent cookie (с датой протухания). Cookie «до закрытия вкладки» (in
  memory) там нет. `sessionStorage` и `localStorage` — не cookie.
- Только Safari. Хелпер cookie собирает `./install.sh` через `swiftc`; без него команда сообщает,
  что возможность недоступна, остальные команды работают.

**Session cookie и cookie-jar**

Некоторые сайты (ASP.NET: `ASP.NET_SessionId`; также `JSESSIONID`, `PHPSESSID`) держат сессию в
HttpOnly cookie без срока. Safari не пишет её на диск, поэтому `pull NAME` её не достанет. Расширение Safari
(`app/extension`) читает такие cookie из вашей настоящей сессии и передаёт их loopback-демону, а тот
вызывает `secret cookie import`; `import` принимает любой cookie-jar в формате Netscape из stdin.
Все cookie домена сохраняются как один cookie-jar. `pull DOMAIN --all` сохраняет persistent cookie
из файлов Safari.

```sh
secret cookie pull shop.example.com --all --as SHOP_SESSION     # persistent cookie, один jar
some-exporter | secret cookie import --as SHOP_SESSION          # jar из stdin (его будет вызывать расширение Safari)
secret cookie ls --jar SHOP_SESSION        # имя, домен, флаги, срок; значений нет
secret cookie orca SHOP_SESSION           # jar в новую вкладку браузера Orca
secret run --mask --cookie-jar SHOP_SESSION --update -- \
  sh -c 'curl -s -b "$SECRET_COOKIE_JAR" -c "$SECRET_COOKIE_JAR" https://shop.example.com/MainPage.aspx'
```

`$SECRET_COOKIE_JAR` задаётся в окружении команды, поэтому оберни команду в `sh -c '...'`:
иначе shell, запускающий `secret run`, раскроет переменную в пустую строку слишком рано.

- jar — файл cookie в формате Netscape (curl, wget, Python `http.cookiejar`; строки HttpOnly
  начинаются с `#HttpOnly_`), в секрете лежит в base64. Комментарий: `cookie jar DOMAIN via safari
  extension, N cookies, session-only: a,b`. Срок — самый ранний среди persistent cookie; если все
  cookie session-only, срока нет.
- `run --cookie-jar` пишет jar во временный файл (права 600), кладёт путь в `$SECRET_COOKIE_JAR` и
  удаляет файл после команды, в том числе по сигналу. `--update` сохраняет jar обратно, если
  сервер выдал новые cookie. `--mask` закрывает значение каждого cookie.
- Хук Claude Code блокирует `cat`, `cp` и подобное по `$SECRET_COOKIE_JAR`.
- `--mask` не маскирует значение короче 4 символов (иначе `302` станет `3***2`) и один раз печатает
  `mask skipped for short value NAME`.
- Демон моста `secret-bridge` (его собирает `./install.sh` через `swiftc`) слушает только
  `127.0.0.1` (порт по умолчанию 17659) и принимает `POST /jar?as=NAME` с заголовком
  `X-Secret-Token`. При верном токене он передаёт тело (jar в формате Netscape) в
  `secret cookie import --as NAME` через stdin; неверный или пустой токен даёт 401/403, другой
  путь даёт 404. Тело в лог не пишется.

  ```sh
  secret cookie bridge token    # один раз создаёт ~/.local/state/secret/bridge.json (0600), печатает токен
  secret cookie bridge start    # запускает демон в фоне
  secret cookie bridge stop
  ```

  Ручные шаги для расширения (его Xcode-обёртка появится следом): включите его в настройках Safari,
  раздел «Расширения»; разрешите доступ к сайту (доступ к cookie по сайтам); откройте настройки
  расширения и вставьте токен из `secret cookie bridge token`, имя секрета и порт; войдите на сайт и
  нажмите кнопку расширения. jar идёт так: расширение, loopback, демон, stdin команды `import`.
- Для persistent cookie берите `pull`, для session cookie — расширение Safari (`import`). Если
  `pull` или `cookie ls` видит известный session cookie, он печатает `session cookie not on disk:
  capture it with the Safari extension (secret cookie import --as NAME)`.

**Открытая вкладка Safari**

```sh
secret safari fill SHOP_ADMIN_PASSWORD --site shop.example             # единственное видимое поле пароля
secret safari fill SHOP_API_TOKEN --site shop.example --field '#token' # поле по CSS-селектору
secret safari fetch --site shop.example /api/orders                    # запрос с вашей сессией
printf '{"paid":true}' | secret safari fetch --site shop.example -X PATCH \
  -H 'Content-Type: application/json' --data-stdin /api/orders/7
secret cookie pull shop.example --all --tab --as SHOP_JAR              # ещё и сессионные cookie без HttpOnly
```

- Один раз включите настройку: Safari, «Настройки», «Дополнения», «Показывать функции для
  веб-разработчиков», затем раздел разработчика, «Allow JavaScript from Apple Events». macOS также
  спросит, может ли терминал управлять Safari. Пока настройка включена, каждое приложение с таким
  доступом может выполнять JavaScript в ваших вкладках.
- Откройте сайт и войдите сами. `--site` — точный хост: `www.shop.example` — уже другой сайт.
  Работает только `https`, а `http` — только для `localhost`.
- Каждый `fill` и каждый `fetch` вы подтверждаете в окне. YOLO убирает это окно.
- `fill` не отправляет форму. Страница получает значение, и её скрипты могут его прочитать.
- `fetch` отправляет и HttpOnly cookie: их добавляет Safari. Агент видит ответ сайта, но не cookie.
  Во время запроса вкладка не реагирует.
- Хук Claude Code останавливает команды `osascript`, которые читают cookie, хранилище или поля
  страницы. Скрипт в файле он не видит.

<details>
<summary><b>Полный справочник</b></summary>

| Команда | Что делает |
|---|---|
| `secret init` | создать keychain, задать пароль, добавить в Keychain Access |
| `secret unlock`, `secret lock` | разблокировать, заблокировать |
| `secret ask NAME [TEXT]` | окно macOS со скрытым вводом, значение сохраняется под NAME |
| `secret set [--new] [-c COMMENT] [-x YYYY-MM-DD] NAME [VALUE]` | сохранить из stdin, из терминала (скрытый ввод) или из VALUE; с `--new` существующее имя вызывает отказ |
| `secret gen [-l LEN] [-s alnum\|symbols\|hex] [-c COMMENT] [-x YYYY-MM-DD] [-f] NAME` | случайное значение, LEN 8–256 (по умолчанию 32); значение не печатается |
| `secret note NAME [COMMENT]` | задать или показать комментарий |
| `secret expire NAME YYYY-MM-DD\|none` | задать или убрать срок жизни |
| `secret ls [-l]` | имена; `-l` — со сроком и комментарием |
| `secret ls --expiring [DAYS]` | истёкшие и те, что истекают за DAYS дней (по умолчанию 30) |
| `secret ls --ask QUERY [-l]` | имена, которые подходят к QUERY на любом языке («пароль базы магазина»); модель на устройстве из macOS 27 (`fm`) видит только имена и комментарии |
| `secret has NAME` | код 0, если секрет есть; ничего не печатает |
| `secret get NAME` | напечатать значение |
| `secret copy NAME [SECONDS]` | в буфер обмена; через SECONDS (по умолчанию 30) буфер очищается, если в нём то же значение |
| `secret gh NAME [GH_NAME] [-R OWNER/REPO] [-e ENV] [-o ORG [-v VISIBILITY]]` | записать значение в GitHub Actions secret GH_NAME (по умолчанию NAME) через `gh secret set`. Каждую отправку человек подтверждает в окне. Флаги идут в `gh` без изменений, `-b` и `-f` запрещены. Без `-R`, `-o` и `-u` значение идёт в репозиторий текущей папки, окно его показывает |
| `secret passwords push NAME [--site SITE --user USER]` \| `push --all` | положить значение в «Пароли»: создать запись SITE и USER или сменить её пароль. Связь NAME → SITE, USER хранится в `~/.local/state/secret/passwords` (права 600), потом хватает NAME. Каждый запуск просит код, который показывает macOS |
| `secret passwords status [NAME...]` | сравнить с «Паролями»: `in sync`, `differs` или `missing`; код выхода 1, если не всё совпадает. Без NAME — все связи |
| `secret passwords pull NAME [--site SITE --user USER]` | сохранить пароль SITE и USER из «Паролей» как NAME |
| `secret passwords ls` \| `forget NAME` | связи (без значений) \| убрать связь; запись в «Паролях» остаётся. `mv` и `rm` меняют связи |
| `secret cookie ls [--profile ID] DOMAIN` | список cookie Safari для DOMAIN во всех профилях (cookie `.example.com` покрывает и поддомены): имя, путь, `Secure`/`HTTPOnly`, срок, профиль. Значений нет. Нужен Full Disk Access |
| `secret cookie pull DOMAIN NAME --as SECRET [--path PATH] [--profile ID]` | записать значение cookie Safari в SECRET с комментарием `safari cookie DOMAIN NAME, profile PROFILE` и датой протухания cookie. `--path` выбирает одну из cookie с одним именем. При нескольких профилях берётся cookie с самой поздней датой; `--profile` выбирает профиль |
| `secret cookie pull DOMAIN --all --as SECRET [--profile ID]` | записать все persistent cookie Safari для DOMAIN как один cookie-jar |
| `secret cookie pull DOMAIN --all --tab --as SECRET` | взять ещё и cookie, которые JavaScript видит в открытой вкладке Safari с точным хостом DOMAIN: сессионные cookie без HttpOnly |
| `secret cookie bridge token\|start\|stop` | loopback-демон для расширения Safari: `token` печатает токен спаривания (создаёт `bridge.json`, 0600), `start` и `stop` запускают и останавливают демон |
| `secret cookie import --as SECRET [--domain D] [--replace]` | прочитать cookie-jar в формате Netscape из stdin и записать как cookie-jar SECRET (base64); источник для session-only cookie — расширение Safari. Если SECRET уже есть, cookie сливаются со старыми (ключ `domain|path|name`, новый побеждает); слияние читает SECRET, поэтому просит Touch ID. `--replace` перезаписывает и SECRET не читает |
| `secret cookie ls --jar SECRET` | список cookie в jar: имя, домен, флаги, срок; значений нет |
| `secret cookie orca SECRET [--page ID] [--ua safari\|keep\|STRING]` | загрузить jar в браузер Orca: новая вкладка на сайте или вкладка ID. Значения идут через файл с правами 600, который сразу удаляется, и никогда через `argv`. Если в jar есть `cf_clearance`, вкладка шлёт User-Agent установленного Safari. Orca хранит эти cookie без HttpOnly, как сессионные |
| `secret run --cookie-jar SECRET [--update] -- CMD` | записать jar во временный файл (права 600), путь в `$SECRET_COOKIE_JAR`, удалить после CMD; `--update` сохраняет изменения |
| `secret safari fill NAME --site SITE [--field CSS]` | вставить значение в поле открытой вкладки Safari с сайтом SITE; без `--field` — в единственное видимое поле пароля. Каждый запуск человек подтверждает в окне |
| `secret safari fetch --site SITE [-X METHOD] [-H 'NAME: VALUE']... [--data-stdin] PATH` | отправить запрос из открытой вкладки Safari с её сессией. Тело ответа идёт в stdout, статус — в stderr; при статусе 400 и выше код выхода 1. Каждый запуск человек подтверждает в окне |
| `secret mv [-f] OLD NEW` | переименовать со значением, комментарием и сроком |
| `secret rm NAME` | удалить |
| `secret run [--mask\|--no-mask] [-e FILE]... [SPEC...] -- CMD` | запустить CMD с секретами в окружении. SPEC — `NAME` или `VAR=NAME`. Без SPEC и `-e` читает `./.env`. Под Claude Code (`CLAUDECODE`) вывод маскируется всегда, `--no-mask` не действует |
| `secret check [FILE]` | для каждого ключа `.env`: `ok`, `MISSING` или `plain`; значения не печатает |
| `secret import [-p PREFIX] [-k] [FILE]` | значения `.env` в keychain, в файле — ссылки; `-k` — файл не менять |
| `secret export [-f] [--pass-stdin] FILE` | все секреты в один шифрованный файл |
| `secret restore [-f] [--pass-stdin] FILE` | восстановить; `-f` заменяет секреты, которые уже есть |
| `secret open [NAME]` | открыть SecretBar, с именем — сразу на этом секрете. Значение не читается |
| `secret log [-n N] [NAME]` | журнал доступа, последние N строк (по умолчанию 20) |
| `secret lease [--for DURATION] NAME... \| -e FILE` | хранилище Secure Enclave: держать названные секреты до 24 часов (`30m`, `6h`; по умолчанию 8h) после одного Touch ID, в окне которого названы эти секреты. Они читаются при заблокированном экране и во сне Mac; любое другое имя сразу даёт `not leased: NAME`. Для агента, который работает в ваше отсутствие |
| `secret lease status` | имена в аренде и конец срока каждого; без значений и без Touch ID |
| `secret lease --revoke` | закончить все аренды (`secret lock` тоже их заканчивает) |
| `secret yolo on\|off\|status` | хранилище Secure Enclave, по умолчанию выключен: после одного Touch ID владельца агенты читают любой секрет, а `secret gh` отправляет без окна, без срока и при заблокированном экране. Заканчивают `yolo off` (без Touch ID), `secret lock`, перезагрузка и выход из системы. Маска и хук остаются |
| `secret touchid on\|off\|status` | защищённый режим: записи переходят к helper, значения — только после Touch ID (`get`, `copy`, `run`, `export`, `mv`) |
| `secret touchid grace SECONDS` | сколько секунд после подтверждения не спрашивать снова: в хранилище Secure Enclave — секунд простоя (по умолчанию 1800), в файловом keychain — от подтверждения (по умолчанию 300); `0` — каждый раз |
| `secret touchid repair` | хранилище Secure Enclave: восстановить запись ключа в keychain из файла хранилища, одно касание |
| `secret touchid pq` | хранилище Secure Enclave: добавить ключ ML-KEM-768 и закрыть каждое значение им и ключом P-256 (постквантовая защита), одно касание, macOS 26 и новее |
| `secret migrate --backup FILE`, `--back` | перенести все секреты в хранилище Secure Enclave (сначала копия в FILE) или обратно в файловый keychain |

VALUE в аргументе виден в `ps` и в истории shell, поэтому лучше stdin или `ask`.

</details>

<details>
<summary><b>Переменные окружения</b></summary>

| Переменная | Что делает |
|---|---|
| `SECRET_KEYCHAIN` | другой файл keychain |
| `SECRET_NO_DIALOG=1` | не открывать окна, а завершаться с ошибкой |
| `SECRET_RUN_MASK=1` | `run` всегда с `--mask`; `--no-mask` отменяет для одного запуска |
| `SECRET_LOG` | файл журнала (по умолчанию `~/.local/state/secret/access.log`), `off` — без журнала |
| `SECRET_NAMES_CACHE` | кэш имён для автодополнения (по умолчанию `~/.local/state/secret/names`) |
| `SECRET_LOCK_TIMEOUT` | при `init`: через сколько секунд без работы keychain блокируется (по умолчанию 28800) |
| `SECRET_AUTH_HELPER`, `SECRET_PBCOPY`, `SECRET_PBPASTE`, `SECRET_GH`, `SECRET_CONFIRM` | только для тестов: работают с keychain, у которого другой inode, чем у keychain по умолчанию |

</details>

## Приложение SecretBar

```sh
./install.sh --app      # сборка, /Applications/SecretBar.app, запуск
```

- **Быстрая панель ⌥⌘S** из любого приложения, в стиле Spotlight. Печатаете имя или слово из
  комментария, ↩ копирует ссылку `secret:NAME`, ⇧↩ — значение, ⌘N — новый секрет, esc закрыть. Поиск понимает строку, набранную не
  в той раскладке: `оутлшты` найдёт `JENKINS_…`.
- **Spotlight.** Секреты ищутся прямо в Spotlight, действие «Скопировать секрет» есть и в
  Shortcuts. В индекс попадают только имена и комментарии, значения — никогда. Настройки →
  «Показывать в Spotlight» выключает и стирает индекс. «Поиск в SecretBar» из Siri, Spotlight или
  Shortcuts открывает главное окно со словами в поле поиска. На macOS 27 Spotlight сам просит
  SecretBar построить индекс заново, когда это нужно.
- **Значок в строке меню** — замок показывает grace: открыт со временем, закрыт или требует
  внимания. По клику открывается окно: статус и поиск. ↩ или клик копирует ссылку, ⇧↩ или ⇧-клик — значение. Кнопка + заводит новый секрет. Если поиск ничего не нашёл, ↩ создаёт секрет с этим именем.
- **Главное окно**: слева проекты (по комментарию «проект: …»), посередине список, справа
  карточка секрета. В карточке комментарий, срок, файлы `.env` со ссылкой `secret:NAME` и
  готовые строки для `secret run` и `.env`. Здесь же добавление, генерация, изменение,
  переименование, удаление, «Активность» и «Настройки».
- **Копирование** кладёт значение в буфер с пометкой `ConcealedType`, поэтому Raycast, Alfred и
  Paste его не сохраняют. Буфер очищается через 30 секунд. У строки меню появляется плашка
  «Скопировано».
- **Активность** — последние обращения (агент или вы) и окна Touch ID из журнала агента.
- **Уведомления** — секреты истекли или истекают за 7 дней.

Приложение само к keychain не обращается. Все действия идут через `secret` и helper, поэтому
Touch ID, grace и журнал работают как в терминале. Значение в память приложения не попадает:
в буфер его кладёт helper. Подпись — сертификат Apple Development без profile (без него —
ad-hoc), entitlements нет. `tests/run.sh` проверяет это по бинарнику. `SecretBar --snapshot DIR
--theme dark` рисует все экраны в PNG на демо-данных.

## Ссылки в `.env`

```sh
export API_TOKEN=secret:MYAPP_API_TOKEN     # значение в keychain
DB_PASS=secret:MYAPP_DB_PASS
PORT=8080                                   # обычное значение, передаётся как есть
```

```sh
secret import -p MYAPP_ .env    # перенести открытые значения в keychain, в файле оставить ссылки
secret check .env               # ok / MISSING / plain по каждому ключу
secret run --mask -- npm start  # читает ./.env
```

Парсер понимает `export`, комментарии, кавычки `"…"` и `'…'`. Многострочные значения не
поддерживаются. Если проект загружает `.env` через `source`, ссылки останутся строками. Тогда
нужен загрузчик, который после `source` заменяет `secret:NAME` значением. Пример —
`ops/lib/load_env.sh`: он делает `source .env` и потом `secret run`.

## Безопасность

| Угроза | Что делает `secret` | Что остаётся |
|---|---|---|
| Значение попадает в чат агента | ввод через окно `ask`, генерация `gen`, маскировка вывода (под Claude Code всегда; значение, его base64 и URL-кодирование), хук | значение внутри другой кодировки: `base64(user:pass)` в `Authorization: Basic`, hex, значение по частям |
| Значение видно в `ps` | значения идут в `security` через stdin, пароль бэкапа — через файловый дескриптор | `set NAME VALUE` с значением в аргументе |
| Агент читает значение в обход правил | хук останавливает `secret get`, `security ... -w`, `cat .env`, `env` внутри `run` | команду можно составить так, что шаблон хука её не узнает |
| Процесс читает секреты без ведома человека | защищённый режим: создатель записи и единственный читатель — helper, Touch ID внутри helper; журнал доступа | в обычном режиме (`touchid off`) — прямой вызов `security`, пока keychain разблокирован |
| Подмена helper | ACL записи привязан к `cdhash` helper; другой или изменённый бинарник получает отказ без окна; hardened runtime отключает `DYLD_*` и отладчик | процесс, который запускает сам helper, в окно grace (300 с) читает без нового Touch ID; `grace 0` — спрашивать каждый раз |
| Подмена записи | helper читает только свои записи: подменённая даёт `not protected` | комментарий, срок и наличие записи может поменять или удалить любой процесс |
| Агент подписывает свой бинарник сертификатом владельца | хранилище Secure Enclave: ключ значения работает только после `.userPresence`, Touch ID требует система для любого процесса с любой подписью | в grace процесс-агент отвечает любому процессу владельца; grace — 30 минут без запросов, не больше 8 часов; блокировка экрана, сон и `secret lock` его заканчивают; аренда (`secret lease`) — явный список, который вы подтвердили Touch ID, до 24 часов, она переживает блокировку экрана и сон: агент читает эти имена, пока вас нет; режим YOLO (`secret yolo on`) — ваш явный отказ от этого вопроса: тогда любой процесс владельца читает любой секрет до `yolo off`, `lock` или перезагрузки |
| Подмена записи ключа хранилища Secure Enclave | helper читает запись только молча; изменённая запись — ошибка без окна; `touchid repair` восстанавливает её из файла после Touch ID | программа владельца может подменить и запись, и файл своим ключом; `repair` с касанием примет его |
| Потеря keychain или Mac | `secret export`: AES-256-CBC, PBKDF2 600 000 итераций, sha256 внутри | пароль keychain и пароль бэкапа не восстанавливаются |
| Значение уходит в «Пароли» | значение идёт в stdin помощника, затем по pipe в браузер без окна и зашифрованным (SRP и AES-GCM) в помощник «Паролей» macOS; код сопряжения новый на каждый запуск, вводит его только человек; временный профиль удаляется | на время команды значение есть в памяти процесса браузера |
| Значение остаётся в буфере обмена | `copy` очищает буфер через 30 секунд | менеджеры буфера (Raycast, Alfred) могут сохранить значение в истории |

**Хранилище Secure Enclave.** Helper `build/secret-vault` держит один файл. Payload (имена,
комментарии, сроки, значения) зашифрован AES-GCM ключом файла. Каждое значение внутри ещё
зашифровано открытыми ключами из Secure Enclave, поэтому запись идёт без Touch ID, а чтение
требует Touch ID. На macOS 26 и новее каждое значение требует два ключа Secure Enclave: P-256 и
ML-KEM-768 (постквантовый). Оба общих секрета идут в один HKDF-SHA256, затем AES-GCM. Квантовый
компьютер, который ломает P-256, копию файла всё равно не откроет. Новое хранилище сразу получает
оба ключа. Старое хранилище остаётся на ECIES P-256 до команды `secret touchid pq`: одно касание
закрывает каждое значение заново. `secret touchid status` показывает `post-quantum: on`. Ключ файла, открытый ключ, обёртка ключа Secure Enclave и grace лежат в записи
keychain входа `secret-cli.vault`. Её создаёт helper, и без вопроса её читает только он. Другая
программа может перезаписать эту запись. Тогда helper её не прочитает молча, остановится с
ошибкой и окно пароля не покажет. Заголовок файла хранит ключ файла под ключом Secure Enclave,
и `secret touchid repair` после Touch ID создаёт запись заново. Grace держит процесс-агент
helper: после Touch ID он открывает значения и держит их в памяти, сокет
`~/.local/state/secret/vault-agent.sock` доступен только владельцу. Hardened runtime без
`get-task-allow` закрывает эту память от отладчика. Grace скользящий: каждый запрос продлевает
его на время простоя (`secret touchid grace N`, по умолчанию 1800 секунд). Общий предел — 8
часов от Touch ID. Блокировка экрана, сон Mac и `secret lock` заканчивают grace сразу. Ключ
Secure Enclave привязан к этому Mac: на другой Mac секреты переносит `export` и `restore`.

Агент, который работает в ваше отсутствие, не получит Touch ID на заблокированном экране. Перед
уходом дайте ему аренду: `secret lease --for 8h SHOP_DB_PASSWORD SHOP_API_KEY`. В окне Touch ID
названы секреты и срок. Аренде нужен собственный Touch ID (grace его не заменяет), срок — до 24
часов от касания. Блокировка экрана и сон заканчивают grace, но не аренду; секрет вне аренды
сразу даёт `not leased`. Аренду заканчивают `secret lease --revoke`, `secret lock`, конец срока,
перезагрузка и выход из системы; изменённый или удалённый секрет выходит из аренды. `secret log`
помечает чтение из аренды как `lease=`.

Если вопросы не нужны совсем, включите режим YOLO: `secret yolo on`. Он один раз спрашивает
Touch ID (без него ключ Secure Enclave не откроется). Дальше любое чтение и любая отправка
`secret gh` идут без окон и без срока, в том числе при заблокированном экране. Новые и
изменённые секреты попадают в режим сразу. Заканчивают его `secret yolo off`, `secret lock`,
перезагрузка и выход из системы. Агент включить его не может: хук останавливает
`secret yolo on`. YOLO убирает подтверждения, но не защиту чата: значения в выводе по-прежнему
замаскированы, а `secret get` для агента закрыт. `secret log` помечает такие чтения как `yolo`.

**Keychain.** Записи — generic password, account `secret-cli`, service — имя секрета, kind
`secret-cli`, комментарий в атрибуте `icmt`, срок — в `gena`. Keychain блокируется при сне и
после 8 часов без работы. Если он заблокирован, команда спрашивает его пароль в терминале или в
окне.

**Touch ID.** `secret touchid on` переводит все записи в защищённый режим. Helper
`build/secret-auth` создаёт их заново, и macOS отдаёт значение без окна только создателю
записи. Любой другой процесс, в том числе `security find-generic-password -w`, получает окно с
запросом. Если такое окно появилось без вашей команды, нажмите Deny. Helper спрашивает Touch ID
(или пароль Mac) перед чтением. Одно подтверждение действует 300 секунд (`secret touchid grace
N`). Отметку времени helper подписывает HMAC ключом из записи политики, поэтому подделать её
нельзя. Для `off` и `grace` нужно свежее подтверждение. Если запись политики удалили, helper
спрашивает Touch ID каждый раз.

**Обновление helper.** ACL привязан к `cdhash`, поэтому новая сборка не читает записи старой.
`./install.sh` собирает helper только при изменении исходника. Новая сборка получает записи от
старой: один Touch ID для чтения и один для политики. Если перенос прервался, повторный
`./install.sh` переносит оставшиеся записи. Без helper команды в защищённом режиме завершаются с
ошибкой. Helper ещё проверяет, заблокирован ли keychain, без системного окна `security wants to
use the keychain`.

**Бэкап.** Файл с правами 600, внутри имена, значения, комментарии и сроки в hex и sha256.
Открытый текст и пароль идут к `openssl` через pipe, на диск не попадают. `restore` проверяет
пароль, заголовок и сумму до первой записи. Чтобы расшифровать файл без `secret`, выполните
`openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -md sha256 -in FILE`.

## Агент

`./install.sh --claude-hook` подключает Claude Code. Повторный запуск заменяет прежние записи, а
не добавляет вторые.

- Хук `hooks/claude-pretooluse.sh` записывается в `~/.claude/settings.json`. Хук смотрит на
  начало команды (начало строки, после `;`, `&&`, `|`, `$(`). Слова в тексте и в сообщениях
  коммитов он пропускает. Текст heredoc для `cat`, `tee` и `git` хук тоже пропускает: это
  содержимое файла. Команды с `!` в Claude Code человек запускает без хука.
- Правила `docs/claude-md-secrets.md` подключаются строкой `@…/docs/claude-md-secrets.md` в
  `~/.claude/CLAUDE.md`. Claude Code читает файл при старте сессии, поэтому правила обновляются
  вместе с командой. Правила: всегда `run --mask`, новые значения через `ask` или `gen`,
  отправка в GitHub через `secret gh`, настройки Touch ID меняет только человек.
- В журнале запуск из Claude Code помечен `agent` (по переменной `CLAUDECODE`).

## FAQ

<details>
<summary>Почему не 1Password или Bitwarden?</summary>

Им нужен аккаунт и подписка или облако. `secret` работает на том, что уже есть в macOS, и
сделан под работу с агентом: маскировка вывода, хук, журнал с пометкой `agent`.

</details>

<details>
<summary>Как перенести секреты на другой Mac?</summary>

`secret export FILE` на старом, `./install.sh && secret init && secret restore FILE` на новом.

</details>

<details>
<summary>Почему при каждом <code>run</code> спрашивают Touch ID?</summary>

В хранилище Secure Enclave вопрос нужен после 30 минут без запросов, через 8 часов от Touch ID,
после блокировки экрана и после сна Mac. Время простоя меняет `secret touchid grace N`, ноль —
спрашивать каждый раз. `secret touchid status` показывает, сколько осталось. В файловом keychain
одно подтверждение действует 300 секунд.

</details>

<details>
<summary>Нужен ли Xcode?</summary>

Только для SecretBar. Команде и helper хранилища хватает `swiftc` из Command Line Tools
(`xcode-select --install`). Раньше было хранилище data protection keychain, ему нужен был
provisioning profile из Xcode на 7 дней. В версии 018 его заменило хранилище Secure Enclave без
срока.

</details>

<details>
<summary>Команда пишет «another program changed the key item of the store»</summary>

Запись ключа в keychain изменила другая программа, или helper собран без прежнего сертификата.
Секреты целы в файле. `secret touchid repair` после одного касания создаёт запись заново.

</details>

<details>
<summary>По Tab не дописываются имена</summary>

Один раз выполните `secret ls`: он соберёт кэш имён. Потом откройте новый терминал.

</details>

## Разработка

```sh
tests/run.sh    # 340+ проверок на временном keychain и тестовой сборке хранилища
```

Тесты создают свои keychain и удаляют их в конце. Рабочий keychain, буфер обмена и список
Keychain Access не меняются. Touch ID проверяет тестовая сборка helper (`-D SECRET_TEST`, ответ
из файла). У неё другой `cdhash`, и к настоящим записям доступа у неё нет. В рабочей сборке
этого кода нет. Хранилище Secure Enclave проверяет тестовая сборка `secret-vault-test`:
программный ключ и ключ файла в каталоге прогона, Secure Enclave и keychain она не трогает.
Заблокированный keychain
проверяется через helper без системного окна. Окна (`ask`, разблокировка) и настоящий Touch ID
проверяются руками. CI запускает те же тесты на macOS 15 и macOS 26 для каждого push и PR.

**Проверка релиза.** У каждого tarball релиза есть attestation происхождения сборки:
`gh attestation verify secret-X.Y.Z.tar.gz -R secretbar/secretbar`. Об уязвимости пишите по
[SECURITY.md](SECURITY.md).

Изменения идут через spec-kit: `specs/NNN-*/` со `spec.md`, `plan.md`, `tasks.md`. Правила —
в `.specify/memory/constitution.md`.

```
bin/secret                     команда
helper/secret-auth.swift       Touch ID и статус файлового keychain
helper/store/                  helper хранилища Secure Enclave: main.swift, build.sh (swiftc)
app/                           приложение SecretBar: SwiftUI, App Intents, проект Xcode, build.sh
hooks/claude-pretooluse.sh     хук Claude Code
completions/_secret            автодополнение zsh
docs/claude-md-secrets.md      правила для агента
tests/run.sh                   тесты
```
