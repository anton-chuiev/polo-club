# Путь одного пропуска: от подписи до ALLOW (построчный разбор)

[English version](../en/pass-qr-walkthrough.md)

Этот файл дополняет темы [Токены пропусков на CryptoKit](cryptokit-pass-tokens.md) и [Генерация и сканирование QR](qr-scanning.md). Там объясняется, *почему* устроено именно так. Здесь — *что именно* происходит, строка за строкой: от первого запроса пропуска до записи скана в журнал охранника.

Ссылки `path:line` — снимок `main` на 2026-10-06.

## Коротко

Никакие ключи или хеши не должны «совпадать». QR валиден, потому что на нём стоят **две цифровые подписи Ed25519**, и охранник проверяет их математически, без сети:

1. **Подпись клуба** над credential (id пропуска, даты, публичный ключ телефона). Ставится один раз на сервере.
2. **Подпись телефона** над `credential + номер 30-секундного окна`. Ставится заново каждые 30 секунд.

Хеш внутри Ed25519 есть (SHA-512), но он скрыт в алгоритме. Эталонных хешей мы не храним и ни с чем их не сравниваем. Вопрос всегда один: «Подписал ли эти байты владелец такого-то публичного ключа?»

## Подпись за одну минуту

У каждой стороны есть пара ключей: **приватный** (секрет, им подписывают) и **публичный** (можно раздавать, им проверяют).

```
signature = sign(privateKey, message)             // подписать байты
isValid   = verify(publicKey, message, signature) // true / false
```

- Без приватного ключа подходящую подпись подделать нельзя.
- Если в `message` изменить хоть один байт, `verify` вернёт `false`.
- Публичный ключ не помогает подделке, поэтому его не страшно держать у охранника.

## Участники и их ключи

| Кто | Что хранит | Зачем |
|---|---|---|
| Сервер клуба | приватный ключ клуба (issuer) | выдаёт пропуска |
| Телефон участника | свой приватный **device key** (Keychain, `ThisDeviceOnly`) + credential от сервера | каждые 30 с подписывает QR |
| Телефон охранника | **публичный** ключ клуба (`ClubKeys.swift:8`) + кэш списка отзывов | проверяет пропуск офлайн |

---

## Этап 0. Сервер выдаёт пропуск, привязанный к телефону

Один раз, онлайн: при первом открытии вкладки Pass или pull-to-refresh. Без этого этапа QR нечем подписывать.

### 0.1. Телефон создаёт свой ключ

`Packages/PoloKit/Sources/PoloData/Persistence/DeviceKey.swift`

```swift
21  func loadOrCreate() -> Curve25519.Signing.PrivateKey? {
22      creation.withLockUnchecked {
23          if let key = existing() { return key }
24          let key = Curve25519.Signing.PrivateKey()
25          do {
26              try store.save(key.rawRepresentation)
27              return key
```

- **22**: блокировка. Вкладки Pass и Guests могут попросить ключ одновременно. Без лока создались бы два ключа, и один credential оказался бы привязан к уже перезаписанному.
- **23**: ключ уже есть в Keychain, возвращаем его.
- **24**: новый приватный ключ Ed25519 — 32 случайных байта. Публичный ключ выводится из них математически.
- **26**: сохраняем в Keychain как `ThisDeviceOnly`. Ключ не попадает ни в бэкап, ни в iCloud, ни на другой телефон. На этом держится защита от копирования.

### 0.2. Запрос credential

`Packages/PoloKit/Sources/PoloData/Repositories/PassRepository.swift`

```swift
64  public func refresh() async throws(PassError) -> MemberPass? {
65      let generation = fence.current()
66      guard let key = deviceKey.loadOrCreate() else { throw .deviceKeyUnavailable }
...
70          credential = try await api.send(PoloAPI.credential(devicePublicKey: key.publicKey))
```

- **65**: запоминаем поколение сессии. Если пользователь выйдет, пока запрос в полёте, ответ не попадёт в кэш (см. фикс sign-out race).
- **66**: ключ из шага 0.1.
- **70**: `POST /passes/credential` с **публичным** ключом в теле. Приватный ключ телефон не покидает никогда.

### 0.3. Сервер находит пропуск

`Packages/PoloKit/Sources/PoloMockServer/MockServer+Routes.swift`

```swift
125 private func credential(_ request: MockRequest, memberId: UUID) -> MockResponse {
126     guard let body = decode(CredentialRequestDTO.self, from: request),
127           let deviceKey = try? Curve25519.Signing.PublicKey(rawRepresentation: body.devicePublicKey)
128     else { return .badRequest }
129     let revoked = Set(revocations.map(\.passId))
130     guard let pass = passes.first(where: { $0.memberId == memberId && $0.kind == .member && !revoked.contains($0.id) }) else {
131         return .error(status: 404, code: "pass_not_found", message: "This member has no active pass.")
132     }
133     guard let credential = try? issuer.issue(pass: pass, devicePublicKey: deviceKey) else { return .issueFailed }
134     return .encoding(CredentialDTO(credential))
```

- **125**: `memberId` берётся из access-токена (`withMember`), а не из тела запроса. Чужой пропуск так не запросить.
- **127**: проверяем, что прислали корректные 32 байта публичного ключа.
- **129–131**: ищем активный неотозванный пропуск участника. Если его нет, 404, и приложение покажет «нет активного пропуска».
- **133**: подписываем (шаг 0.4).

### 0.4. Подпись клуба

`Packages/PoloKit/Sources/PoloSecurity/PassIssuer.swift`

```swift
13  public func issue(pass: Pass, devicePublicKey: Curve25519.Signing.PublicKey) throws -> SignedCredential {
14      let payload = try CredentialClaims(pass: pass, devicePublicKey: devicePublicKey.rawRepresentation).encoded()
15      let signature = try signingKey.signature(for: payload)
16      return SignedCredential(payload: payload, signature: signature)
```

- **14**: утверждения кодируются в JSON-байты (`SignedCredential.swift:76`): ключи отсортированы, даты в секундах Unix. Получается примерно так:
  ```json
  {"dk":"<32 байта ключа телефона>","k":"member","mid":"…","pid":"…","v":1,"vf":1790000000,"vu":1821536000}
  ```
  Главное поле — `dk`: клуб вписывает в пропуск, **какому телефону** он выдан.
- **15**: `signingKey` — приватный ключ клуба. Он есть только на сервере (в демо это фикстура `DemoIssuerKey`). Результат — 64 байта подписи над **ровно этими байтами**.
- **16**: пара `{payload, signature}` — это и есть credential.

### 0.5. Телефон проверяет и кэширует

`PassRepository.swift`

```swift
83      let memberPass = try memberPass(credential: credential, member: member)
86      fence.save(ifStill: generation) { try? cache.save(CacheEntry(credential: credential, member: member)) }
...
103     guard let pass = try? credential.pass(verifiedWith: issuerPublicKey) else { throw .invalidCredential }
```

- **103**: телефон сам проверяет подпись клуба (`CredentialReader.swift:18`). Подменённый кэш в Keychain не покажет на карточке выдуманные даты.
- **86**: credential уходит в Keychain. Дальше сеть для QR не нужна.

---

## Этап 1. Генерация QR у участника (каждые 30 с, офлайн)

### 1.1. Экран тикает раз в секунду

`PoloMember/Presentation/Pass/ReadyPassView.swift`

```swift
12  TimelineView(.periodic(from: .now, by: 1)) { context in
13      let status = viewModel.status(at: context.date) ?? .expired
...
18          image: viewModel.qrImage(at: context.date),
19          secondsRemaining: viewModel.secondsRemaining(at: context.date),
```

- **12**: `TimelineView` перерисовывает содержимое каждую секунду и передаёт время в `context.date`. Своих таймеров и `Task.sleep` нет.
- **13**: если пропуск ещё не начал действовать или истёк, QR не показывается.
- **18**: картинка QR для этого момента.
- **19**: секунды до смены кода — для кольца обратного отсчёта.

### 1.2. Один код на окно

`PoloMember/Presentation/Pass/PassViewModel.swift`

```swift
134 private func code(at date: Date) -> (payload: String?, image: CGImage?)? {
135     guard case .ready(let memberPass) = phase, status(at: date) == .active else { return nil }
136     let index = window.index(at: date)
137     if let currentCode, currentCode.window == index, currentCode.credential == memberPass.credential {
138         return (currentCode.payload, currentCode.image)
139     }
140     let payload = makeCode(memberPass.credential, date)
141     let image = payload.flatMap { qrGenerator.cgImage(for: $0) }
142     currentCode = (index, memberPass.credential, payload, image)
```

- **135**: код строится только для активного пропуска.
- **136**: номер текущего окна (шаг 1.3).
- **137–138**: экран обновляется каждую секунду, но подписывать и рисовать QR 30 раз за окно незачем. Пока окно и credential прежние, отдаём готовую картинку. Новая подпись появляется ровно раз в 30 с.
- **140**: `makeCode` — замыкание из `PoloMember/App/AppCoordinator.swift:72`:
  ```swift
  makeCode: { credential, date in try? passes.presenter().qrPayload(for: credential, at: date) }
  ```
  `passes.presenter()` → `DeviceKey.presenter()` (`DeviceKey.swift:35`) достаёт приватный ключ из Keychain. Новый ключ здесь **не создаётся**: он не совпал бы с `dk` в credential.
- **141**: строка превращается в картинку (шаг 1.7).
- **142**: запоминаем результат для этого окна.

### 1.3. Номер окна

`Packages/PoloKit/Sources/PoloSecurity/RotationWindow.swift`

```swift
13  public func index(at date: Date) -> UInt64 {
14      UInt64(max(0, date.timeIntervalSince1970) / length)
```

- Секунды с 1970 года делим на 30 и отбрасываем дробь: `1 791 000 015 / 30 → 59 700 000`. Через 30 секунд будет `59 700 001`.
- Телефон участника и телефон охранника считают это число **каждый по своим часам**, ничем не обмениваясь. Отсюда синхронная ротация без сервера.

### 1.4. Подпись телефона

`Packages/PoloKit/Sources/PoloSecurity/PassPresenter.swift`

```swift
15  public func qrPayload(for credential: SignedCredential, at date: Date) throws -> String {
16      let index = window.index(at: date)
17      let message = PresentationToken.deviceMessage(credentialPayload: credential.payload, window: index)
18      let signature = try deviceKey.signature(for: message)
19      return PresentationToken(credential: credential, window: index, deviceSignature: signature).encoded
```

- **16**: номер окна, например `59 700 000`.
- **17**: собираем подписываемое сообщение (шаг 1.5).
- **18**: подписываем **приватным ключом телефона** — 64 байта. Именно эта часть меняется каждые 30 секунд.
- **19**: упаковываем всё в строку (шаг 1.6).

### 1.5. Что именно подписывает телефон

`Packages/PoloKit/Sources/PoloSecurity/PresentationToken.swift`

```swift
18  static func deviceMessage(credentialPayload: Data, window: UInt64) -> Data {
19      var message = credentialPayload
20      withUnsafeBytes(of: window.bigEndian) { message.append(contentsOf: $0) }
21      return message
```

- **19**: сначала байты credential — JSON от клуба.
- **20**: в конец — номер окна, 8 байт big-endian: `59 700 000` → `00 00 00 00 03 8E F3 20`. Порядок байт задан явно, чтобы охранник гарантированно собрал те же байты.
- Подпись означает «я, владелец ключа `dk`, предъявляю **этот** пропуск в **этом** окне». Перенести её на другой пропуск или в другое окно нельзя.

### 1.6. Строка для QR

`PresentationToken.swift`

```swift
28  var encoded: String {
29      [
30          Self.versionPrefix,                                   // "PC1"
31          credential.payload.base64URLEncodedString(),          // JSON пропуска
32          credential.signature.base64URLEncodedString(),        // подпись клуба
33          String(window),                                       // "59700000"
34          deviceSignature.base64URLEncodedString(),             // подпись телефона
35      ].joined(separator: ".")
```

- **30**: версия формата. Появится `PC2` — старый охранник ответит честным `unsupportedVersion`, а не «мусор».
- **31, 32, 34**: бинарные данные в base64url (без `+ / =`) — безопасно и в QR, и в URL.
- **33**: номер окна открытым текстом. Он нужен охраннику, чтобы собрать то же сообщение. Подделать его нельзя: он входит в подпись телефона.
- Итог: `PC1.eyJkayI6….Xk3f….59700000.Qm9p…`, около 450 символов.

### 1.7. Картинка

`Packages/PoloKit/Sources/PoloSecurity/QRCodeGenerator.swift`

```swift
14  let filter = CIFilter.qrCodeGenerator()
15  filter.message = Data(string.utf8)
17  filter.correctionLevel = "M"
18  guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else {
21  return context.createCGImage(output, from: output.extent)
```

- **14–15**: встроенный фильтр CoreImage, на вход — байты строки.
- **17**: коррекция «M»: код читается, даже если ~15% закрыто бликом или царапиной.
- **18**: фильтр выдаёт картинку «1 модуль = 1 пиксель», увеличиваем в 10 раз.
- **21**: рендер в `CGImage`. В `PassCodeView.swift:15` стоит `.interpolation(.none)`, чтобы края модулей не размылись. Белая подложка (`PassCodeView.swift:29`) нужна, потому что сканеру нужна светлая «тихая зона» и в тёмной теме.

---

## Этап 2. Считывание у охранника

### 2.1. Выбор сканера

`PoloGuard/Presentation/Gate/Scanner/QRScannerView.swift`

```swift
28  if AVCaptureDevice.default(for: .video) == nil {
...
31      switch access {
32      case .authorized:
33          if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
34              DataScannerView(isActive: isActive, onScan: onScan)
35          } else {
36              CaptureScannerView(isActive: isActive, onScan: onScan)
```

- **28**: камеры нет (симулятор) — работает DEBUG-кнопка «Simulate scan».
- **31–32**: доступ к камере выдан.
- **33–34**: VisionKit, если устройство его поддерживает.
- **35–36**: иначе фолбэк на AVFoundation (`CaptureScannerView.swift`).

### 2.2. VisionKit отдаёт строку

`PoloGuard/Presentation/Gate/Scanner/DataScannerView.swift`

```swift
11  let scanner = DataScannerViewController(
12      recognizedDataTypes: [.barcode(symbologies: [.qr])],
...
14      recognizesMultipleItems: false,
...
24  if isActive, !scanner.isScanning {
26      try? scanner.startScanning()
27  } else if !isActive, scanner.isScanning {
28      scanner.stopScanning()
...
52  for item in addedItems {
53      if case .barcode(let barcode) = item, let payload = barcode.payloadStringValue {
54          onScan(payload)
```

- **12**: распознаём только QR.
- **14**: один код за раз.
- **24–28**: пока на экране результат ALLOW/DENY (`isActive == false`), камера стоит. Тот же QR повторно не прочитается.
- **52–54**: VisionKit сам находит QR в кадре и декодирует его. Нам приходит **уже строка** `PC1.…`. Криптографии на этом шаге нет.

### 2.3. Передача во ViewModel

`PoloGuard/Presentation/Gate/GateView.swift:57`

```swift
QRScannerView(isActive: viewModel.isScanning && !isShowingScanLog) { payload in
    Task { await viewModel.handleScan(payload) }
}
```

---

## Этап 3. Проверка и запись

### 3.1. Конвейер ворот

`PoloGuard/Presentation/Gate/GateViewModel.swift`

```swift
51  func handleScan(_ payload: String) async {
52      guard state == .scanning else { return }
53      state = .verifying
55      let scannedAt = now()
...
58          verdict = try await gate.decide(payload: payload, at: scannedAt)
59      } catch {
60          state = .cannotVerify
61          return
```

- **52**: сканер может выдать код дважды подряд — второй вызов отбрасывается.
- **53**: показываем «Checking pass…».
- **55**: момент скана фиксируется один раз и идёт и в проверку, и в журнал.
- **58**: решение только из локальных данных (шаг 3.2).
- **59–61**: не прочитался список отзывов или журнал — ворота **закрыты** (fail closed): не можем проверить, значит не пускаем.

### 3.2. Правила ворот

`Packages/PoloKit/Sources/PoloDomain/GateDecision.swift`

```swift
25  public func decide(payload: String, at date: Date) async throws(GateDecisionError) -> GateVerdict {
26      let revokedPassIds = try await loadRevokedPassIds()
27      return try await applyAntiPassback(to: verifier.verify(payload, at: date, revokedPassIds: revokedPassIds), at: date)
```

- **26**: отозванные пропуска из SwiftData, подтянутые при последней синхронизации.
- **27**: сначала криптопроверка (3.3), потом anti-passback (3.4). `verifier` — `PassVerifier` с публичным ключом клуба (`PoloGuard/App/AppContainer.swift:51`).

### 3.3. Криптопроверка

`Packages/PoloKit/Sources/PoloSecurity/PassVerifier.swift:26`. Проверки идут по порядку, первая неудача — DENY.

**А. Разбор строки** (`PresentationToken.swift:44`)

```swift
45  let parts = string.split(separator: ".", omittingEmptySubsequences: false)
46  guard let prefix = parts.first, prefix.hasPrefix("PC") else { throw .malformed }
47  guard prefix == Self.versionPrefix else { throw .unsupportedVersion }
48  guard parts.count == 5,
```

- **45**: режем по точкам — зеркало шага 1.6.
- **46**: вообще не наш QR → `malformed`.
- **47**: наш, но более новой версии → `unsupportedVersion`.
- **48**: ровно 5 частей, base64 декодируется, окно — число.

**Б. Подпись клуба**

```swift
34  guard issuerPublicKey.isValidSignature(token.credential.signature, for: token.credential.payload) else {
35      return .deny(.invalidIssuerSignature, pass: nil)
```

- Вопрос: «Эти байты payload подписаны приватным ключом клуба?» QR нарисовал не клуб или изменён хоть один байт (дата, id, `dk`) → DENY.
- Проверяются **те самые байты из QR**, без повторного кодирования JSON, поэтому порядок ключей или формат чисел не ломают подпись.
- `pass: nil` — пропуску верить нельзя, в журнал скан попадёт без id.

**В. Чтение содержимого**

```swift
38  guard let claims = try? CredentialClaims.decode(token.credential.payload) else {
41  guard claims.version == CredentialClaims.currentVersion else {
44  guard let pass = claims.pass,
45        let deviceKey = try? Curve25519.Signing.PublicKey(rawRepresentation: claims.devicePublicKey)
```

- **38**: JSON разбираем только теперь. Верить содержимому можно лишь после проверки подписи.
- **44**: пропуск: id, участник, даты.
- **45**: `dk` — публичный ключ телефона — берётся **из payload, подписанного клубом**. Охранник этого телефона никогда не видел, но клуб за ключ поручился.

**Г. Подпись телефона**

```swift
49  guard deviceKey.isValidSignature(token.deviceSignature, for: token.deviceMessage) else {
50      return .deny(.invalidDeviceSignature, pass: pass)
```

- `token.deviceMessage` охранник собирает **заново** той же функцией, что в шаге 1.5: `payload + window (8 байт)`.
- Вопрос: «Эти байты подписал тот телефон, которому клуб выдал пропуск?» Credential, скопированный на другой телефон, тут отсеивается: там нет приватного ключа к `dk`.
- Поменяли номер окна в строке — сообщение другое, подпись не сходится.
- Уже `pass: pass`: сам пропуск настоящий, неверно только предъявление. В журнале будет видно, чей пропуск.

**Д. Свежесть**

```swift
53  let current = window.index(at: date)
54  let drift = current > token.window ? current - token.window : token.window - current
55  guard drift <= skewTolerance else { return .deny(.staleCode, pass: pass) }
```

- **53**: текущее окно по **часам охранника**.
- **54**: разница по модулю. Вычитание через сравнение, потому что `UInt64` не уходит в минус — был бы краш.
- **55**: допуск ±1 окно на расхождение часов и момент смены кода. Скриншот живёт примерно 30–60 секунд.

**Е. Срок и отзыв**

```swift
57  guard date >= pass.validFrom else { return .deny(.notYetValid, pass: pass) }
58  guard date < pass.validUntil else { return .deny(.expired, pass: pass) }
59  guard revokedPassIds.contains(pass.id) == false else { return .deny(.revoked, pass: pass) }
61  return .allow(pass)
```

- **57–58**: даты из подписанного клубом payload — им можно доверять.
- **59**: отзыв — единственное, что нельзя зашить в QR заранее. Поэтому охранник держит локальную копию списка.
- **61**: все проверки пройдены.

### 3.4. Anti-passback

`GateDecision.swift`

```swift
39  guard case .allow(let pass) = decision else { return GateVerdict(decision: decision) }
...
42      earlierEntry = try await scanLog.lastAllowedScan(passId: pass.id, after: date.addingTimeInterval(-reentryWindow))
...
46  guard let earlierEntry else { return GateVerdict(decision: decision) }
47  return GateVerdict(decision: .deny(.alreadyEntered, pass: pass), earlierEntry: earlierEntry)
```

- **39**: проверяем только тех, кому уже ALLOW.
- **42**: был ли этот пропуск пропущен за последние 10 минут? Ловим «прошёл и передал телефон другу за забором».
- **47**: DENY с временем прошлого входа, охранник его увидит.

### 3.5. Журнал и синхронизация

`GateViewModel.swift`

```swift
64  let event = ScanEvent(
65      id: makeEventId(),
66      passId: verdict.decision.pass?.id,
67      gateId: gateId,
68      scannedAt: scannedAt,
69      decision: ScanDecision(verdict.decision)
70  )
71  let isLogged = (try? await scanLog.record(event)) != nil
72  state = .decided(verdict, isLogged: isLogged)
...
74  guard isLogged else { return }
75  await sync()
```

- **65**: новый UUID — он же ключ идемпотентности. Повторная отправка не задвоит скан на сервере.
- **66**: id пропуска или `nil`, если подпись клуба не сошлась.
- **71**: запись в SwiftData **до** любой сети.
- **72**: полноэкранный ALLOW/DENY с вибрацией, сразу, без ожидания сети.
- **75**: пробуем выгрузить outbox. Нет сети — скан останется pending до следующего прогона `SyncEngine`.

---

## Итог одной схемой

```
УЧАСТНИК                                    ОХРАННИК
credential = {payload, sig_клуба}           публичный ключ клуба (вшит)
приватный ключ телефона                     список отзывов (кэш)

window = floor(now / 30)                    разбор PC1.*.*.*.*
msg = payload + window                      ✓ sig_клуба над payload       ← ключ клуба
sig_тел = sign(ключ_тел, msg)               dk = payload.dk
QR = PC1.payload.sig_клуба.window.sig_тел   ✓ sig_тел над payload+window  ← dk
          ──── камера ────▶                 ✓ |window − now/30| ≤ 1
                                            ✓ vf ≤ now < vu
                                            ✓ pid ∉ отзывы
                                            ✓ не входил 10 мин
                                            → ALLOW → журнал → sync
```

## Почему подделать не получится

| Атака | Что останавливает |
|---|---|
| Нарисовать QR с выдуманным пропуском | нет приватного ключа клуба — шаг Б |
| Взять настоящий credential и поменять даты | подпись клуба не сходится — шаг Б |
| Подставить в payload свой `dk` | payload изменился — шаг Б |
| Скопировать credential на другой телефон | нет приватного device key — шаг Г |
| Поменять номер окна в строке | подпись телефона не сходится — шаг Г |
| Переслать скриншот QR | через 30–60 с окно устарело — шаг Д |
| Пропуск отозван | список отзывов — шаг Е |
| Пройти и передать телефон | anti-passback — шаг 3.4 |

Цепочка доверия:

```
публичный ключ клуба (вшит у охранника)
   └─ проверяет подпись клуба над payload
        └─ в payload лежит dk (публичный ключ телефона)
             └─ dk проверяет подпись телефона над payload + window
```

Охранник доверяет только ключу клуба. Ключу телефона он доверяет потому, что за него поручился клуб. Номер окна внутри подписи делает QR одноразовым по времени.

## Вопросы и ограничения

### Зачем приложению участника публичный ключ клуба (шаг 0.5)?

Шаг 0.5 выполняется в **PoloMember**. Ключ передаётся параметром по умолчанию: `issuerPublicKey = ClubKeys.demoIssuerPublicKey` (`PassRepository.swift:47`). Так же устроен гостевой пропуск: `SponsorshipRepository.swift:155`. `ClubKeys` живёт в общем модуле PoloSecurity, поэтому ключ вшит в оба приложения.

Карточка показывает данные **из самого credential**: даты, тип, дату визита гостя. Перед показом подпись клуба проверяется, и это даёт:

- **Защиту от порчи кэша**: подменённый или испорченный Keychain не покажет выдуманные даты.
- **Честный UI**: credential с неверной подписью охранник всё равно отклонит, и лучше узнать это на телефоне, чем у ворот.
- **Проверку гостевого пропуска**: подпись клуба плюс `kind == .guest`. Дата визита есть только внутри подписанного credential.

Это **не граница безопасности**: пропатченное приложение участника ничего не выиграет, у ворот охранник проверит всё сам. Ключ публичный, подделать им ничего нельзя.

### Как задаётся и обновляется `versionPrefix` (шаг 3.3 А)?

Это константа `static let versionPrefix = "PC1"` (`PresentationToken.swift:6`). Сервер её не присылает, меняется она только релизом приложений. Версий две:

| Что | Где | Что версионирует |
|---|---|---|
| `PC1` | `PresentationToken.swift:6` | формат строки QR и того, что подписывает телефон |
| `"v": 1` | `CredentialClaims.currentVersion`, `SignedCredential.swift:20` | поля JSON в credential от сервера |

Сейчас принимается ровно одна версия. Порядок выката новой версии:

1. Обновить **приложения охраны**, чтобы они принимали `PC1` и `PC2`.
2. Переключить **приложения участников** на `PC2`.
3. Убрать `PC1`, когда старые клиенты вымрут.

Обратный порядок сломает вход: старый охранник ответит `unsupportedVersion`.

Префикс не входит ни в одну подпись. Пока версия одна, подмена даёт только нераспознаваемую строку, то есть DENY. С появлением второй версии это открывает **downgrade-атаку**: проверку по правилам более слабого формата. Поэтому в `PC2` версию стоит включить в сообщение, которое подписывает телефон.

### Безопасно ли сверять окно по часам охранника (шаг 3.3 Д)?

Офлайн другого источника времени нет, так же работают TOTP-коды. Границы такие.

**Часы охранника.** Телефон клуба, время синхронизирует iOS.

- Часы уплыли больше чем на 30–60 с — честные коды получают `staleCode`. Это fail closed: неудобно, но безопасно.
- Часы перевели **назад** — проходят старые скриншоты (и `validFrom`/`validUntil` считаются по тому же времени). Нужен физический доступ к телефону охраны.
- Защиты от этого в коде **нет**. Дешёвое улучшение: запоминать время сервера при последней успешной синхронизации и считать время ворот подозрительным, если оно меньше этой отметки.

**Часы участника.** Телефон подписывает **любое** окно. Владелец может перевести часы вперёд, сгенерировать QR на «завтра 10:00» и отдать скриншот другу. Друг подойдёт в эту минуту и получит ALLOW.

- Это может сделать только **законный владелец** с его device key. Украсть и переиспользовать чужой код по-прежнему нельзя.
- Anti-passback не пустит второй вход по этому пропуску 10 минут, но только на этих воротах: журнал у каждых ворот свой.
- По сути это то же, что отдать другу свой телефон.

Закрывается это вне MVP:

- **фото участника** на экране охранника (сбор фото убран из MVP);
- **challenge от ворот**: телефон подписывает одноразовое число, которое показал охранник. Нужен двусторонний обмен (NFC/BLE или второй QR).

**Итог:** свежесть по часам охранника защищает от **кражи и пересылки** кода посторонним, но не от **сговора владельца**. Для MVP это осознанный компромисс.
