# PassKit и Apple Wallet

## В одном абзаце

Бриф просит кнопку «Add to Apple Wallet» для цифрового пропуска участника. Настоящий пропуск Wallet — это подписанный бандл `.pkpass`: JSON-описание, картинки, манифест и подпись. Для подписи нужен **сертификат Pass Type ID из платного аккаунта Apple Developer**, а его у проекта нет. Поэтому Wallet спрятан за протоколом `WalletService`. В демо работает `MockWalletService`: он делает вид, что добавление прошло, и запоминает, какие id пропусков «добавлены». Настоящий поток описан в коде.

## Как это используется в PoloClub

- **Протокол `WalletService`** (`PoloMember/App/WalletService.swift:9`): `isAvailable`, `contains(passId:)`, `add(_ pass: MemberPass) async`, `removeAll()`.
- **`MockWalletService`** (`WalletService.swift:20`):
  - `isAvailable` — настоящий `PKPassLibrary.isPassLibraryAvailable()`, поэтому кнопка скрыта там, где Wallet нет (например, на некоторых iPad);
  - `add` сохраняет id пропуска в `UserDefaults` (только id, без персональных данных);
  - `removeAll` вызывается при выходе и отзыве согласия.
- **`PassViewModel`** (`PoloMember/Presentation/Pass/PassViewModel.swift:66`):
  - `canAddToWallet` = фаза ready + Wallet доступен + ещё не добавлен;
  - `addToWallet()` защищён от двойного тапа флагом `isAddingToWallet`;
  - после добавления кнопка сменяется надписью «Added to Wallet».
- **UI**: `AddPassToWalletButton` — `UIViewRepresentable` вокруг системного `PKAddPassButton` (`PoloMember/Presentation/Pass/AddPassToWalletButton.swift:6`). Собственный SwiftUI-`AddPassToWalletButton` требует настоящих данных `PKPass` заранее, а демо не может их подписать.
- Тесты используют `FakeWalletService` (`PoloMemberTests/Mocks/FakeWalletService.swift`).

## Как это было бы в проде

Мок нужен только потому, что `.pkpass` подписывается **сертификатом Pass Type ID**, а его выдают лишь в платном Apple Developer Program. Протокол `WalletService` — шов: настоящая реализация встаёт на его место, `PassViewModel` не меняется.

### Устройство `.pkpass`

Zip-архив с расширением `.pkpass`:

```
member.pkpass
├── pass.json        ← содержимое и поведение пропуска
├── icon.png         ← обязательно (+ @2x, @3x); logo.png, strip.png … по типу
├── manifest.json    ← { "pass.json": "<SHA-1>", "icon.png": "<SHA-1>", … }
└── signature        ← PKCS #7-подпись manifest.json сертификатом Pass Type ID
```

Цепочка целостности как у нашего `PassVerifier`: манифест хеширует каждый файл, подпись покрывает манифест. Wallet проверяет подпись (сертификат Apple для этого Team ID и Pass Type ID), затем хеши. Изменился хоть один байт — пропуск не добавится.

Пример `pass.json` для клуба:

```json
{
  "formatVersion": 1,
  "passTypeIdentifier": "pass.com.antonchuiev.poloclub.member",
  "teamIdentifier": "ABCDE12345",
  "serialNumber": "<pass.id>",
  "organizationName": "Polo Club",
  "description": "Polo Club membership pass",
  "generic": {
    "primaryFields":   [{ "key": "member", "label": "MEMBER",      "value": "No. 0042" }],
    "auxiliaryFields": [{ "key": "valid",  "label": "VALID UNTIL", "value": "2027-09-30T00:00:00+02:00", "dateStyle": "PKDateStyleMedium" }]
  },
  "barcodes": [{ "format": "PKBarcodeFormatQR", "message": "PCW1.…", "messageEncoding": "iso-8859-1" }],
  "expirationDate": "2027-09-30T00:00:00+02:00",
  "locations": [{ "latitude": -26.0, "longitude": 28.0, "relevantText": "Welcome to the club" }],
  "webServiceURL": "https://api.poloclub.example/wallet",
  "authenticationToken": "<случайные ≥16 символов на пропуск>",
  "sharingProhibited": true
}
```

- **`passTypeIdentifier` + `serialNumber`** — уникальный адрес пропуска; `serialNumber` = наш `pass.id`.
- **Тип** (`generic`, `storeCard`, `eventTicket`, `boardingPass`, `coupon`) задаёт раскладку полей. Для членской карты — `generic` или `storeCard`.
- **`barcodes`** — статичная строка, Wallet не исполняет код (см. «Wallet и ротирующийся QR»).
- **`locations` / `relevantDate`** — пропуск всплывает на экране блокировки у ворот.
- **`webServiceURL` + `authenticationToken`** включают обновления по push.
- **`voided` / `expirationDate`** — Wallet показывает пропуск недействительным.
- **`sharingProhibited`** прячет только «Поделиться», от скриншота не защищает.
- Имя и другие персональные данные в пропуске — ещё одна копия PII вне приложения (и на Apple Watch). Для POPIA лучше номер участника, а не имя, либо явная строка в согласии.

### Сборка только на сервере

Приватный ключ сертификата Pass Type ID никогда не попадает в приложение: извлечённый из бинарника, он позволил бы любому выпускать «пропуска клуба». Логика та же, что с issuer key.

```
Приложение                         Сервер
  GET /passes/{id}/pkpass   ───▶   1. проверить токен, пропуск активен
                                   2. собрать pass.json (+ штрихкод PCW1)
                                   3. SHA-1 файлов → manifest.json
                                   4. подписать манифест (Pass Type ID + Apple WWDR)
  ◀── application/vnd.apple.pkpass
  PKPass(data:) → системный лист добавления
```

Подпись обычно делает готовая библиотека (например, `passkit-generator`) или `openssl smime -sign` с промежуточным сертификатом Apple WWDR.

### Обновления: веб-сервис Wallet + push

1. **Регистрация.** Wallet сам вызывает `POST {webServiceURL}/v1/devices/{deviceLibraryId}/registrations/{passTypeId}/{serial}` с `pushToken` и заголовком `Authorization: ApplePass <authenticationToken>`.
2. **Изменение** (отзыв, продление): сервер шлёт **пустой** APNs-push на `pushToken`, topic = `passTypeIdentifier`. Push только будит Wallet.
3. **Что изменилось:** `GET /v1/devices/{deviceLibraryId}/registrations/{passTypeId}?passesUpdatedSince=<tag>` → серийники + новый tag.
4. **Новая версия:** `GET /v1/passes/{passTypeId}/{serial}` → свежий подписанный `.pkpass`.
5. **Удаление пользователем:** `DELETE …/registrations/…`; ошибки Wallet приходят на `POST /v1/log`.

Отзыв: `voided: true` + push. Это best effort — телефон должен быть онлайн, Apple дросселирует частые push. Поэтому у ворот решает список отзывов охранника, а не вид пропуска в Wallet.

### Настоящий `WalletService`

```swift
@MainActor
final class PassKitWalletService: WalletService {
    private let library = PKPassLibrary()
    private let api: any APIClient
    private static let passTypeId = "pass.com.antonchuiev.poloclub.member"

    var isAvailable: Bool { PKPassLibrary.isPassLibraryAvailable() && PKAddPassesViewController.canAddPasses() }

    func contains(passId: UUID) -> Bool {
        library.pass(withPassTypeIdentifier: Self.passTypeId, serialNumber: passId.uuidString) != nil
    }

    func add(_ memberPass: MemberPass) async {
        guard let data = try? await api.send(PoloAPI.walletPass(id: memberPass.pass.id)),
              let pass = try? PKPass(data: data)
        else { return }
        if library.containsPass(pass) {
            library.replacePass(with: pass)
        } else {
            await present(PKAddPassesViewController(pass: pass))
        }
    }

    func removeAll() {
        for pass in library.passes() where pass.passTypeIdentifier == Self.passTypeId {
            library.removePass(pass)
        }
    }
}
```

- **`PKPass(data:)`** разбирает zip и проверяет подпись; битый файл падает здесь.
- **`PKAddPassesViewController`** — системный лист, пользователь всегда подтверждает сам (`addPasses` тоже спрашивает).
- **`contains`** спрашивает сам Wallet. Для этого нужен entitlement `com.apple.developer.pass-type-identifiers` с тем же Pass Type ID — без него приложение не видит свои пропуска.
- **SwiftUI-`AddPassToWalletButton`** (iOS 16+) принимает готовые `[PKPass]`: либо скачивать `.pkpass` заранее, либо оставить `PKAddPassButton` и качать по тапу.
- **Выход** удаляет пропуск с этого телефона. Правильнее ещё и сделать его `voided` на сервере: он может быть на Apple Watch, а приложение могут не открыть.
- **`.PKPassLibraryDidChange`** в `NotificationCenter` — обновить кнопку, если пропуск удалили в Wallet. Apple Watch получает пропуск сам.

### Wallet и ротирующийся QR

Наш QR безопасен, потому что каждые 30 с телефон подписывает его ключом устройства. Wallet код не исполняет, штрихкод статичен, а push-обновления best effort и дросселируются — раз в 30 с так не обновить. Варианты:

- **а) Отдельный короткоживущий токен `PCW1` (реально для MVP).** Credential, подписанный клубом, со сроком около суток, перевыпуск через веб-сервис. Охранник проверяет его офлайн так же, только без подписи устройства, и видит пометку «Wallet». Скриншот работает до конца срока — смягчают короткий срок, anti-passback и проверка личности. Телефон долго офлайн — токен истёк, участник открывает приложение с полноценным QR.
- **б) NFC-пропуск (`nfc` в `pass.json`, Value Added Services).** Скриншот бесполезен, но нужен NFC-сертификат по отдельной заявке в Apple и сертифицированные ридеры на воротах; iPhone охранника в общем случае таким ридером не станет.
- **в) Access-пропуска Wallet** (как корпоративные бейджи) — через партнёров Apple по системам доступа, не для MVP.

Формулировка для интервью: основной credential — ротирующийся QR в приложении, он работает офлайн и привязан к устройству. Wallet — удобство с более слабым короткоживущим токеном, и охрана это видит. Полная защита от скриншота в Wallet — только NFC, а это сертификат Apple и железо.

### Чек-лист для прода

1. Платный Apple Developer Program.
2. Pass Type ID и сертификат; приватный ключ на сервере (HSM / менеджер секретов).
3. Entitlement `pass-type-identifiers` в приложении.
4. Эндпоинт выдачи `.pkpass` со сборкой и подписью.
5. Веб-сервис Wallet (5 эндпоинтов) + APNs с сертификатом Pass Type ID.
6. Формат `PCW1` и его поддержка в `PassVerifier`.
7. Отзыв: `voided` + push, но решает список отзывов у ворот.
8. POPIA: в согласии сказано, что данные пропуска копируются в Wallet и на Apple Watch.

## Решения и компромиссы

- **Мок за протоколом, а не полусобранный настоящий поток.** Без сертификата настоящий `.pkpass` не создать и не добавить, а подделанные байты не пройдут проверку подписи Wallet.
- **Штрихкод Wallet был бы статическим.** Wallet не может каждые 30 с выполнять наш код подписи устройством. Для пропуска Wallet нужен другой токен, проверяемый сервером: например, короткоживущий подписанный штрихкод, обновляемый через веб-сервис, или NFC-пропуска (нужен entitlement от Apple). Основным credential остаётся ротирующийся QR в приложении. На интервью это стоит проговорить явно.
- **Никаких персональных данных в defaults.** Хранятся только id пропусков, они чистятся при выходе.

## На что наступили

- Правильная проверка доступности — `PKPassLibrary.isPassLibraryAvailable()`. На устройствах без Wallet кнопку показывать не надо.
- Состояние Wallet надо сбрасывать при выходе, иначе следующий участник на устройстве увидит «Added to Wallet».

## Вопросы для интервью

1. **Что такое файл `.pkpass`?**
   Zip-бандл:
   - `pass.json` — поля, штрихкод, стиль;
   - картинки;
   - `manifest.json` — SHA-1 хэши файлов;
   - `signature` — отсоединённая PKCS #7, подписанная сертификатом Pass Type ID плюс промежуточным WWDR от Apple.

2. **Почему приложение не может создать и подписать пропуск само?**
   Приватный ключ сертификата подписи нельзя класть в приложение, а получить сертификат можно только с платным аккаунтом. Пропуска собираются и подписываются на сервере.

3. **Как добавить пропуск из приложения?**
   `PKPass(data:)` → показать `PKAddPassesViewController(pass:)`. Либо `PKPassLibrary().addPasses(_:)` с системным подтверждением. Предварительно проверить `PKPassLibrary.isPassLibraryAvailable()` и `canAddPasses()`.

4. **Как обновляются пропуска Wallet?**
   В `pass.json` указаны `webServiceURL` и `authenticationToken`. Wallet регистрирует устройство на вашем сервере. При изменении пропуска сервер шлёт пустой APNs-пуш на топик типа пропуска, Wallet запрашивает изменённые серийники и скачивает новый пропуск.

5. **Как отозвать пропуск Wallet?**
   Обновить его через веб-сервис (пометить voided, изменить поля) и отправить пуш. Wallet также учитывает `voided` и `expirationDate`. Воротам всё равно нужен список отзывов на сервере или офлайн: пропуск на телефоне может быть устаревшим.

6. **Мог бы пропуск Wallet заменить ротирующийся QR?**
   Не в таком виде. Штрихкоды Wallet статичны между обновлениями, и скриншот работал бы, пока пропуск не обновят. Варианты: частые обновления с сервера, NFC-пропуска (entitlement от Apple) или оставить ротирующийся код в приложении как сильный credential, а Wallet использовать для удобства.

7. **Как спроектировать приложение, чтобы мок Wallet меняется на настоящий?**
   Протокол `WalletService` с операциями, которые нужны UI (доступен, содержит, добавить, удалить всё). Реализация внедряется из корня композиции, а тесты вью-модели используют фейк.

8. **Что показывать, если Wallet недоступен?**
   Скрывать кнопку: гайдлайны Apple запрещают показывать кнопку Add to Wallet, которая не может сработать. Там, где кнопка показывается, — системный `PKAddPassButton`.

9. **Какие гайдлайны Apple касаются кнопки Add to Wallet?**
   Использовать официальную кнопку (`PKAddPassButton`) или официальный арт, не перекрашивать её, а после добавления показывать «View in Wallet»/«Added» вместо кнопки.

10. **Какие персональные данные должен содержать пропуск?**
    Минимум: на лицевой стороне максимум имя и уровень членства, никаких номеров документов. Пропуск в нужный момент виден на экране блокировки.

11. **Зачем Wallet, если есть пропуск в приложении? Нормально ли иметь оба?**
    Wallet просит бриф, и он удобнее у ворот: двойное нажатие боковой кнопки, всплытие на экране блокировки по `locations`, Apple Watch без отдельного приложения, работа без входа в аккаунт. Безопасность он не добавляет, а снижает: статичный штрихкод слабее ротирующегося.

    Оба нормальны, если это **один пропуск с двумя каналами**, а не два пропуска (так делают авиакомпании и билетные платформы):

    ```
                        pass.id = 42 (один отзыв, один журнал)
                       ┌──────────────┴──────────────┐
       Приложение: PC1 (подпись клуба +      Wallet: PCW1 (подпись клуба,
       подпись телефона, 30 с)               срок ~сутки, перевыпуск push'ем)
    ```

    - **Отзыв `pass.id`** гасит оба канала.
    - **Отзыв канала:** у Wallet-токена свой `walletTokenId`, чтобы погасить копию на старом телефоне или часах, не трогая приложение.
    - **Anti-passback по `pass.id`** работает поверх обоих каналов: друг прошёл по скриншоту Wallet — участник с приложением получит `alreadyEntered`. Довод усилить правило (например, один вход в день), сейчас оно 10 минут и на одних воротах.
    - **Канал в журнале** (`channel: app | wallet`) для аудита и решения, оставлять ли Wallet.
    - **Охранник видит канал:** пометка «Wallet — более слабый пропуск» на экране ALLOW.

    Три варианта для клуба:
    1. **Wallet как «визитка»:** статус, срок, номер участника, всплытие у ворот, без штрихкода; кнопка `appLaunchURL` открывает приложение на экране Pass. Нового риска нет, но у ворот всё равно нужно приложение.
    2. **Wallet с короткоживущим PCW1** (см. «Wallet и ротирующийся QR»): часы и вход без приложения ценой скриншота, живущего до конца срока. Приемлемо, если охрана знает участников в лицо.
    3. **Wallet через NFC, приложение как запасной вариант:** удобнее и надёжнее всего, но это сертификат Apple, ридеры и интеграция — не MVP.

    Рекомендация: в MVP — вариант 1 (бриф закрыт, модель угроз не меняется). Вариант 2 — когда клуб попросит пропуск на часах, и только после канала в журнале и отзыва по токену. Гостевые пропуска в Wallet не попадают ни в каком варианте.
