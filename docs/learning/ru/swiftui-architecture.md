# Архитектура SwiftUI: Clean Architecture + MVVM + Coordinator

## В одном абзаце

PoloClub делит код на три слоя:

- **Domain**: сущности, бизнес-правила и протоколы репозиториев, без фреймворков;
- **Data**: сеть, хранение, синхронизация и реализации репозиториев;
- **Presentation**: SwiftUI-вью и `@Observable`-вью-модели.

В каждом приложении есть **Coordinator**: он владеет верхнеуровневым маршрутом и создаёт все вью-модели. **`AppContainer`** — корень композиции, собирающий граф объектов один раз за запуск. Domain и Data живут в пакете `PoloKit`, а приложения содержат только Presentation и композицию.

Цели такого деления:

- тестируемые вью-модели;
- заменяемая инфраструктура (мок-сервер меняется на настоящий бэкенд сменой base URL);
- экраны, которые ничего не знают друг о друге.

## Как это используется в PoloClub

### Корень композиции

- `PoloGuard/App/AppContainer.swift:8` и `PoloMember/App/AppContainer.swift:7` собирают всё: `MockServer`, `HTTPAPIClient` + `AuthSession`, хранилища в Keychain, репозитории, `SessionFence`, `SyncEngine`, `GateDecision`.
- Каждая зависимость создаётся один раз и передаётся вниз. В коде приложений нет синглтонов.
- Контейнер держит `MockServer` сильно, потому что URL-сессии держат его слабо (`PoloMember/App/AppContainer.swift:30`).

### Coordinator = маршрут + фабрика вью-моделей

`AppCoordinator` — это `@Observable`. Он владеет `private(set) var route`:

- у охраны `.signIn | .gate(gateId:)` (`PoloGuard/App/AppCoordinator.swift:10`);
- у участника `.signIn | .consent | .home` (`PoloMember/App/AppCoordinator.swift:9`).

Он предоставляет фабрики `makeXViewModel()`. Каждая передаёт вью-модели **замыкания**, а не контейнер. Например, `PassViewModel(refresh:makeCode:wallet:onUnauthorized:)` (`PoloMember/App/AppCoordinator.swift:66`).

Сквозные события возвращаются наверх через те же замыкания:

- `onUnauthorized` → `signOut()`;
- `onSignedIn` → `didSignIn`;
- `onAccessWithdrawn` → `accessDidWithdraw`.

Корневая вью переключается по маршруту (`PoloMember/ContentView.swift:16`). `.task(id: coordinator.route)` вызывает `routeDidChange()`: у охраны это запуск и остановка цикла синхронизации (`PoloGuard/App/AppCoordinator.swift:79`), у участника — перепроверка согласия.

### MVVM на `@Observable`

- Вью-модели — `@Observable final class`, изолированные на main actor через дефолт таргета.
- Наружу отдаётся одно enum-состояние плюс несколько флагов:
  - `GateViewModel.State` = `.scanning | .verifying | .decided(GateVerdict, isLogged:) | .cannotVerify` (`PoloGuard/Presentation/Gate/GateViewModel.swift:9`);
  - `PassViewModel.Phase` = `.loading | .ready | .noActivePass | .failed` (`PoloMember/Presentation/Pass/PassViewModel.swift:12`).
- Вью держат вью-модели как `let`. Если нужны биндинги — через `@Bindable`, например `@Bindable var viewModel = viewModel` внутри `body` (`PoloMember/Presentation/Updates/UpdatesView.swift:11`).
- **Кэши вне наблюдения.** Часто меняющиеся производные значения хранятся в `@ObservationIgnored`. Поэтому ежесекундный тик `TimelineView` не переподписывает QR (`PassViewModel.swift:45`).
- **Маппинг domain → UI — в маленьком тестируемом значении.** `ScanResultContent(state)` (`PoloGuard/Presentation/Gate/ScanResultContent.swift:6`) превращает `GateVerdict` в чип статуса, заголовок и текст. Он покрыт тестами, а вью только раскладывает его.

### Use case — только когда он оркестрирует

- `GateDecision` (`Packages/PoloKit/Sources/PoloDomain/GateDecision.swift:6`) — единственный доменный use case. Он объединяет верификатор, репозиторий отзывов и журнал сканов (anti-passback).
- Всё остальное вью-модель вызывает напрямую через репозиторий (так договорились в проекте).
- `PassVerifying` — протокол в Domain (`PoloDomain/PassVerifying.swift:5`). Поэтому `GateDecision` живёт в Domain, а реализация на CryptoKit — в `PoloSecurity`. Это инверсия зависимостей.

### Навигация

- **Верхний уровень** — enum маршрута в координаторе. Для переключения auth/consent/home `NavigationStack` не используется.
- **Внутри Home** — `TabView(selection: $router.selectedTab)` (`PoloMember/Presentation/Home/MainTabView.swift:14`). У каждой вкладки свой `NavigationStack`.
- В Updates — типобезопасный путь: `NavigationStack(path: $router.updatesPath)` + `.navigationDestination(for: UUID.self)` (`UpdatesView.swift:12,26`).
- **`HomeRouter`** (`PoloMember/App/HomeRouter.swift:7`) — `@Observable`-состояние навигации. В нём:
  - выбранная вкладка;
  - путь Updates;
  - шит Privacy;
  - **отложенный диплинк**: линк, пришедший до входа, на экране согласия или при холодном старте, ждёт `homeDidAppear()` и сбрасывается `reset()` при выходе.

### Дизайн-система и Liquid Glass

- `GlassCard` использует `glassEffect(.regular, in:)` на iOS 26, а фолбэк — `.ultraThinMaterial` с тонкой обводкой (`Packages/PoloKit/Sources/PoloDesign/Components/GlassCard.swift:24`).
- Токены: `PoloColor`, `PoloSpacing`, `PoloRadius`, `PoloFont`. Компоненты: `PoloButtonStyle`, `StatusChip`, `GuestBadge`.
- Клубный tint на всё приложение: `.tint(PoloColor.primary)` (`PoloMember/PoloMemberApp.swift:20`).

### Системный UI из SwiftUI

Контроллеры UIKit и системные контроллеры обёрнуты через `UIViewControllerRepresentable` / `UIViewRepresentable` с делегатом-`Coordinator`:

- `DataScannerView`;
- `CaptureScannerView`;
- `AddToCalendarSheet`;
- `MonthCalendarView` (`UICalendarView`).

Хаптика — через `.sensoryFeedback(trigger:)` (`PoloGuard/Presentation/Gate/GateView.swift:37`).

## Решения и компромиссы

- **Зависимости вью-модели — замыкания, а не протоколы репозиториев.**
  - Каждая вью-модель объявляет ровно то, что ей нужно (`refresh`, `makeCode`, `onUnauthorized`).
  - Тесты передают лямбды, без мок-классов на каждый репозиторий.
  - Цена: список зависимостей хуже документирует сам себя, чем протокол.
- **Вью-модели создаёт координатор, а не вью.**
  - Вью остаются «глупыми», и контейнер знает только координатор.
  - Цена: у `AppCoordinator` нет юнит-тестов, потому что маршрутизация завязана на конкретный контейнер (Keychain, хранилище). Её покрывают XCUITest smoke-сценарии.
- **Один `UpdatesViewModel` на сессию**, его хранит координатор (`AppCoordinator.updatesViewModel()`, `PoloMember/App/AppCoordinator.swift:128`). Бейдж вкладки, лента и обновления по уведомлениям читают один экземпляр.
- **`DeepLink` живёт в приложении, а не в Domain**: сопоставление URL с вкладками — это навигация, а не бизнес-правило.
- **Остались на `tabItem`, а не на API `Tab` из iOS 18**: приложения поддерживают iOS 17.
- **Без `@MainActor` на вью-моделях**: его даёт дефолт таргета, явная пометка была бы шумом.

## На что наступили

- Вкладки `TabView` загружаются лениво, и бейдж Updates был пуст, пока вкладку не откроют. Исправлено вызовом `.task { await updatesViewModel.refresh() }` на `TabView` (`MainTabView.swift:30`).
- Элементы управления ворот поверх всегда тёмной камеры были нечитаемы на материале iOS 17–18. Им принудительно задана тёмная цветовая схема.
- Диалоги подтверждения привязаны к кнопке-триггеру, чтобы iOS 26 анимировал их из источника.
- `TimelineView(.periodic(by: 1))` пересчитывает `body` каждую секунду. Без кэша кода в `@ObservationIgnored` QR переподписывался и перерисовывался бы каждую секунду.

## Вопросы для интервью

1. **Зачем Coordinator поверх MVVM в SwiftUI?**
   Вью не должна знать, куда она ведёт и как собираются зависимости. Координатор централизует верхнеуровневый поток (вход → согласие → home) и создание вью-моделей. Экраны остаются переиспользуемыми, а межэкранные реакции (401 → выход) живут в одном месте.

2. **Что живёт в корне композиции и почему он один?**
   Все конкретные объекты: API-клиент, сессия, хранилища, репозитории, сервисы. Сборка один раз при запуске делает явными время жизни и общие экземпляры: одна `AuthSession`, один `SessionFence`, один `DeviceKey`. И никаких скрытых синглтонов.

3. **`@Observable` против `ObservableObject` — что меняется?**
   `@Observable` отслеживает доступ к отдельным свойствам: вью перерисовывается, только если изменилось прочитанное ею свойство. Не нужен `@Published`, объект хранится как обычный `let` или `@State`. `@ObservationIgnored` исключает кэши, `@Bindable` даёт биндинги.

4. **Когда добавлять use case, а когда вызывать репозиторий напрямую?**
   Когда есть оркестрация или бизнес-правило поверх нескольких источников. `GateDecision` объединяет верификатор, отзывы и журнал сканов и решает fail-closed. Сквозной use case — лишний файл без пользы.

5. **Как держать Domain без CryptoKit, если логика ворот живёт там?**
   Инверсия зависимостей: Domain объявляет `PassVerifying`, `PoloSecurity.PassVerifier` его реализует, а контейнер внедряет реализацию в `GateDecision`.

6. **Как моделируется состояние навигации для диплинков?**
   Как данные: `HomeRouter` с `selectedTab`, `updatesPath: [UUID]` и `pendingLink`. Линк меняет это состояние. Если Home ещё не на экране, линк ждёт. Это обычное состояние, поэтому его можно тестировать без UI.

7. **`NavigationStack(path:)` с `[UUID]` против enum `Route` — когда что?**
   Один тип назначения на стек — проще всего типизированный массив. Несколько типов — `Hashable` enum маршрутов или `NavigationPath`. Стек Updates открывает только id объявлений.
   Путь живёт в `HomeRouter.updatesPath`, поэтому диплинк просто делает `updatesPath = [id]`. Оговорка: `navigationDestination(for: UUID.self)` поймает **любой** `UUID` в этом стеке. Со вторым типом перехода пора заводить `enum UpdatesRoute: Hashable`.

8. **Как показать контроллер UIKit (VisionKit, EventKitUI) в SwiftUI?**
   Через `UIViewControllerRepresentable`:
   - `makeUIViewController` создаёт контроллер;
   - `updateUIViewController` синхронизирует состояние (старт/стоп сканирования);
   - `dismantleUIViewController` прибирает;
   - `Coordinator` выступает делегатом и пробрасывает колбэки в замыкания.

9. **Как поддержать Liquid Glass и при этом работать на iOS 17?**
   Закрыть API проверкой `if #available(iOS 26, *)` внутри `@ViewBuilder`-модификатора и дать фолбэк на материале. Никогда не поднимать минимальную версию ради визуала.

10. **Почему одно enum-состояние вместо россыпи булевых?**
    Невозможные состояния (одновременно loading и failed) становятся непредставимыми. Вью перебирает варианты исчерпывающе, а тест проверяет одно значение.

11. **Куда девать маппинг domain → UI?**
    В маленький тип-значение рядом с вью (`ScanResultContent`, `SyncBannerContent`). Его можно тестировать без рендера, а вью-модель остаётся без текстов и токенов дизайна.

12. **Как избежать дорогой работы при каждом перерендере SwiftUI?**
    Кэшировать производные результаты вне наблюдения с ключом по входам (индекс окна + credential для QR). Держать `body` лёгким. Не создавать `CIContext` и форматтеры на каждый рендер.

    Подробнее на примере QR (`PassViewModel.swift:45`, `134`). `ReadyPassView` обёрнут в `TimelineView(.periodic(by: 1))`, поэтому `body` пересчитывается каждую секунду. Без кэша каждую секунду шли бы подпись Ed25519, `CIQRCodeGenerator` и рендер нового `CGImage`. Три идеи:
    - **Ключ — все входы результата.** QR зависит от номера окна и credential, а не от секунды, поэтому за окно считаем один раз из 30. Credential в ключе обязателен: после refresh код должен смениться в том же окне (тест `"A new credential gets a new code within the same window"`). Забытый вход в ключе означает устаревший результат.
    - **`@ObservationIgnored` обязателен.** Кэш пишется во время вычисления `body`. Наблюдаемая запись сказала бы SwiftUI «перерисуй»: лишний проход, в худшем случае цикл и «Modifying state during view update».
    - **Дорогие объекты — один раз.** `QRCodeGenerator` держит `CIContext` и живёт в свойстве вью-модели.

    Ed25519 детерминирована, поэтому кэш не меняет результат, только экономит работу и держит идентичность картинки стабильной. Альтернатива — push: наблюдаемое свойство, пересчитываемое таймером на границе окна. Здесь pull, потому что время и так приходит из `TimelineView`.

13. **В чём минус вью-моделей с зависимостями-замыканиями?**
    Длинные инициализаторы и меньшая обнаруживаемость, чем у протоколов. Кроме того, в координаторе нужно правильно делать захваты `[weak self]`, чтобы не было циклов удержания между координатором и созданными им вью-моделями.

14. **Почему вью-модели получают замыкания, а не репозитории в конструктор?**
    В замыканиях нет логики, это проводка: `refresh: { try await passes.refresh() }`. Причины:
    - репозитории PoloKit — конкретные `struct`, и для подмены в тестах пришлось бы заводить протокол на каждый. Замыкание и есть готовый шов: в тесте `{ throw .offline }` или стаб на `Gate`;
    - узкий интерфейс: вью-модель видит только нужные операции и не может, например, вызвать `clear()`;
    - навигация наружу (`onUnauthorized`, `onAccepted`) без знания о координаторе;
    - склейка нескольких источников: `PrivacyViewModel` работает с consent, account и dataExport.

    Где без подмены не обойтись, остаются протоколы: `WalletService`, `CalendarService`, `readStore`.

    **Как было бы на протоколах.** Замыкания бывают двух видов, и с протоколами они расходятся:
    - **Данные** (`load`, `accept`, `refresh`): координатор ничего не делает, только пробрасывает вызов. С протоколом репозитория (`any ConsentRepository`) вью-модель зовёт его сама, а координатор лишь передаёт объект при сборке.
    - **События наружу** (`onAccepted`, `onUnauthorized`): реакцию решает координатор, это его настоящая работа. Вместо замыканий — делегат, который он реализует:

    ```swift
    @MainActor
    protocol ConsentFlowDelegate: AnyObject {
        func consentDidAccept(_ record: ConsentRecord)
        func sessionDidExpire() async
    }

    // ConsentViewModel
    weak var delegate: (any ConsentFlowDelegate)?
    // ...
    delegate?.consentDidAccept(record)

    extension AppCoordinator: ConsentFlowDelegate { ... }
    ```

    `weak` играет ту же роль, что `[weak self]` сейчас. Общий `sessionDidExpire` можно вынести в базовый протокол. Промежуточный вариант — одно замыкание с enum: `onOutput: (Output) async -> Void`, где `enum Output { case accepted(ConsentRecord), unauthorized }`.

    | | Замыкания (сейчас) | Протоколы |
    |---|---|---|
    | Данные | координатор пробрасывает каждый вызов | вью-модель зовёт репозиторий сама |
    | События | замыкания `on…` | делегат или `Output` — по-прежнему координатор |
    | Тесты | стаб-замыкание на месте | мок-класс на протокол |
    | Фабрика | 10–15 строк | 2–3 строки |

    Навигация остаётся у координатора при любом подходе. Уходит только проводка данных, из-за которой он выглядит «всемогущим». Почему не сделано: репозитории — конкретные `struct`, и перевод на протоколы — рефакторинг всех вью-моделей и их тестов без большой пользы для демо.

15. **Не слишком ли много власти у `AppCoordinator`? Что будет, когда экранов станет больше?**
    У него три роли: фабрика вью-моделей, корневой роутинг и жизненный цикл сессии (`signOut` чистит 10+ хранилищ). Для восьми экранов и 250 строк это осознанный компромисс. Сигналы, что дальше так нельзя: 11 замыканий у `PrivacyViewModel`, бизнес-логика очистки в координаторе. План роста:
    - дочерние координаторы или фабрики по флоу (`HomeCoordinator`, `PrivacyFactory`), у `AppCoordinator` остаётся корневой роутинг;
    - замыкания фичи группируются в структуру `PrivacyViewModel.Dependencies` — та же тестируемость, короткий конструктор (как dependency clients в TCA);
    - очистка сессии уходит в сервис в `AppContainer` (например, `SessionTerminator`).

16. **Зачем `.task(id: coordinator.route)` в корневой вью?**
    Чтобы реагировать на смену маршрута асинхронной работой. В PoloGuard `routeDidChange` запускает цикл `SyncEngine` на экране ворот и останавливает его на экране входа. В PoloMember он запрашивает разрешение на уведомления, перепроверяет версию согласия и говорит `HomeRouter`, что Home на экране (отложенный диплинк). Почему не `didSet`: при старте с сохранённой сессией маршрут задаётся уже в `init`, где `didSet` не срабатывает, а `.task` выполнится при первом появлении. `id:` перезапускает задачу при каждой смене и отменяет предыдущую; async-контекст даётся бесплатно.

17. **Почему `UpdatesView` держит вью-модель как `let`, а не `@State`? Зачем `@Bindable var viewModel = viewModel` в `body`?**
    `@State` значит «вью владеет состоянием». `UpdatesViewModel` общая на сессию, и её владелец — координатор: её читают бейдж вкладки (`unreadCount`), уведомления (`refresh()`) и сам экран. Остальные экраны владеют своими вью-моделями и держат их в `@State`. Из `let` с `@Observable`-типом биндинг не получить, а `.sheet(item: $viewModel.eventToAdd)` он нужен. `@Bindable` внутри `body` — документированный приём для локальных биндингов. Свойство `@Bindable var viewModel` работало бы так же, это вопрос стиля.
