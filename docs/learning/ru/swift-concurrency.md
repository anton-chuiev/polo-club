# Swift Concurrency (Swift 6)

## В одном абзаце

Языковой режим Swift 6 превращает безопасность от гонок данных в ошибки компиляции. Любое значение, пересекающее границу изоляции, должно быть `Sendable`. Любое изменяемое состояние должно принадлежать ровно одному домену изоляции: актору, main actor или значению под локом.

В PoloClub конкурентность важна в нескольких местах:

- одновременные 401 должны вызвать ровно один refresh токена;
- движок синхронизации может одновременно запустить таймер, скан и кнопка;
- выход из аккаунта может гоняться с уже летящим refresh.

Поэтому проект держится на акторах, `Sendable`-значениях, нескольких локах и детерминированных тестах гонок.

## Как это используется в PoloClub

### Настройки сборки: два разных мира

**Таргеты приложений** (в `PoloClub.xcodeproj/project.pbxproj`):

- `SWIFT_VERSION = 6.0`;
- `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`;
- `SWIFT_APPROACHABLE_CONCURRENCY = YES`.

Всё в приложении `@MainActor`, если не сказано иное. Поэтому вью-модели — это просто `@Observable final class` без явного `@MainActor` (`PoloGuard/Presentation/Gate/GateViewModel.swift:7`). Approachable concurrency включает `NonisolatedNonsendingByDefault`: `nonisolated async`-функция выполняется на акторе вызывающего, а не прыгает на глобальный executor.

**PoloKit** (`Packages/PoloKit/Package.swift`): tools 6.2, то есть режим Swift 6, но **без** изоляции по умолчанию и **без** `NonisolatedNonsendingByDefault`. Код библиотеки по умолчанию nonisolated. `nonisolated async`-метод (например, `EventRepository.refresh()`) после `await` продолжается на глобальном executor, а не на main actor. Именно это и вызвало гонку кэша при выходе (см. ниже).

Значения, которым в приложении нужно выйти из main actor, помечены явно: `nonisolated enum DeepLink` (`PoloMember/App/DeepLink.swift:5`), `private nonisolated static func persist` (`PoloMember/App/AppContainer.swift:106`).

### Акторы

| Актор | Почему актор | Где |
|---|---|---|
| `AuthSession` | Владеет токенами и единственной летящей `Task` обновления | `Packages/PoloKit/Sources/PoloData/AuthSession.swift:7` |
| `SyncEngine` | Владеет текущим прогоном, задачей цикла, счётчиком неудач и подписчиками | `Packages/PoloKit/Sources/PoloData/Sync/SyncEngine.swift:8` |
| `LocalStore` (`@ModelActor`) | Владеет `ModelContext` SwiftData, который не `Sendable` | `Packages/PoloKit/Sources/PoloData/Persistence/LocalStore.swift:7` |
| `MockServer` | Изменяемое состояние демо-бэкенда (участники, отзывы, согласия…) | `Packages/PoloKit/Sources/PoloMockServer/MockServer.swift:7` |

### Single-flight через общую `Task`

`AuthSession.accessToken(replacing:refresh:)` (`AuthSession.swift:44`) работает так:

1. Если в сессии уже не отклонённый токен, значит, его кто-то обновил, и метод возвращает новый (строка 46).
2. Иначе берётся существующая `refreshTask` или создаётся новая (строка 48). Все ожидающие делают `await` одного и того же `task.result`.
3. **Реентерабельность актора**: после `await` актор мог выполнить другие вызовы. Поэтому `generation` проверяется заново (строка 53). Если за это время прошли `end()`/`start()`, поздний результат отбрасывается.
4. Применяет результат только первый проснувшийся (`if refreshTask == task`, строка 57).

`SyncEngine.syncNow()` (`SyncEngine.swift:55`) устроен так же: пришедший во время прогона ждёт `currentRun.value`, а не запускает вторую загрузку.

### Раздача через `AsyncStream`

`SyncEngine.reports()` (`SyncEngine.swift:74`):

- каждый подписчик получает свой поток из `AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))`;
- `onTermination` удаляет подписчика, возвращаясь на актор через `Task { await self?.removeSubscriber(id) }`.

`SyncStatusViewModel.run()` итерирует поток через `for await` внутри SwiftUI `.task`. Когда вью исчезает, задача отменяется, поток завершается, и подписчик удаляется (`PoloGuard/Presentation/Gate/SyncStatus/SyncStatusViewModel.swift:38`).

### Слабый self в долгоживущем цикле

`SyncEngine.start()` (`SyncEngine.swift:90`) держит движок слабо внутри своей `Task`. Движок, брошенный без `stop()`, освобождается, и цикл заканчивается. Это покрыто тестом (`SyncEngineTests` «A started engine dropped without stop is released»).

### Локи там, где актор не подходит

- **`SessionFence`** (`Packages/PoloKit/Sources/PoloData/Persistence/SessionFence.swift:8`) — `final class: Sendable` поверх `OSAllocatedUnfairLock<Int>`.
  - «Сессия всё ещё та же?» и «запиши кэш» должны быть **одним атомарным шагом**.
  - Актор так не сможет, если запись — синхронный код в контексте вызывающего. `await` между проверкой и записью снова открыл бы гонку.
  - `save(ifStill:_:)` использует `withLockUnchecked`, потому что замыкание трогает не-`Sendable` хранилище кэша вызывающего.
- **`DeviceKey`** (`Persistence/DeviceKey.swift:12`) создаёт ключ под локом. Иначе два параллельных первых refresh создали бы два ключа, и credential, привязанный к перезаписанному, уже никогда не показался бы.
- **`MockServerRegistry`** (`PoloMockServer/MockServerRegistry.swift:9`) — словарь обработчиков под локом. Экземпляры `URLProtocol` создаёт система, поэтому нужен глобальный поиск.

### Оправданный `@unchecked Sendable`

- `MockURLProtocol` (`MockURLProtocol.swift:7`): система загрузки URL вызывает `startLoading`/`stopLoading` на одном потоке.
- `CaptureSessionController` (`PoloGuard/Presentation/Gate/Scanner/CaptureScannerView.swift:65`): `AVCaptureSession` один раз настраивается на main, потом запускается и останавливается только на приватной последовательной очереди (`startRunning()` блокирует поток).

### `MainActor.assumeIsolated`

Делегат метаданных AVFoundation — `nonisolated`, но зарегистрирован на `.main`. Поэтому он вызывает `MainActor.assumeIsolated { onScan?(payload) }` (`CaptureScannerView.swift:59`), а не создаёт `Task`: та добавила бы переход и могла бы переупорядочить сканы.

### Typed throws

Typed throws используются повсеместно: `throws(APIError)`, `throws(PassError)`, `throws(GateDecisionError)`. Благодаря этому `catch .unauthorized` исчерпывающий и дешёвый (`HTTPAPIClient.swift:23`).

## Решения и компромиссы

- **Акторы — для состояния с асинхронной работой** (`AuthSession`, `SyncEngine`, `LocalStore`). **Локи — для крошечных синхронных критических секций** (`SessionFence`, `DeviceKey`, реестр). Актор-забор вынудил бы `await` между проверкой и записью.
- **Single-flight через общую `Task`**, а не флаг плюс continuations. Все ожидающие получают один `Result`, и отмена одного ожидающего не отменяет refresh для остальных.
- **Счётчики поколений** (`AuthSession.generation`, `SessionFence`) вместо отмены. Уже пришедший ответ нельзя отменить, его можно только проигнорировать.
- **Время и sleep инжектируются.** `SyncEngine` принимает `Clock` или замыкание `sleep` плюс `now`. `GateViewModel` принимает `now` и `makeEventId`. Отсюда детерминированные тесты.
- **Пакет не включает `NonisolatedNonsendingByDefault`.** Библиотеку оставили явной. Следствие (продолжения репозиториев идут вне main) закрыто «забором», а не надеждой на наследование executor.

## На что наступили

1. **Гонка кэша при выходе.**
   - `refresh()` в PoloKit продолжается вне main actor. Поэтому `cache.save` мог выполниться *после* того, как `signOut()` на main actor очистил кэши. В Keychain оставались имя и credential предыдущего участника.
   - Отмена `.task` не помогает: ответ уже получен.
   - Исправлено через `SessionFence`: `signOut()` первым делом вызывает `endSession()` (`PoloMember/App/AppCoordinator.swift:168`).
   - Воспроизведено детерминированно: стаб удерживался на `Gate`.
2. **`UNUserNotificationCenterDelegate` с `nonisolated async`-методами падал.**
   - UIKit вызывает completion handler на том потоке, где завершился async-метод. Тап из фона падал с «Call must be made on main thread».
   - Исправлено: методы оставлены изолированными на main actor (`PoloMember/App/AppDelegate.swift:5`).
3. **Опциональное typed-throws замыкание (`Load?`) не компилируется под iOS 17**: «runtime support for typed throws function types is only available in iOS 18». Неопциональные компилируются нормально.
4. **Реентерабельность в `AuthSession`.** Без проверки поколения после `await` refresh, завершившийся после выхода, воскресил бы сессию.

## Вопросы для интервью

1. **Что меняет языковой режим Swift 6 по сравнению со Swift 5 с предупреждениями?**
   Диагностика гонок данных становится ошибками. Проверяются `Sendable`, изоляция акторов и безопасность глобальных переменных. Код не скомпилируется, пока каждое обращение через границу изоляции не доказано безопасным.

2. **Что такое реентерабельность актора и где она кусается в проекте?**
   Пока метод актора приостановлен на `await`, актор может обрабатывать другие сообщения. Значит, состояние, прочитанное до `await`, после него может устареть. `AuthSession` перепроверяет `generation` после ожидания задачи обновления, и результат применяет только первый проснувшийся.

3. **Как добиться, чтобы N одновременных 401 вызвали один refresh?**
   Хранить летящую `Task<AuthTokens, Error>` в акторе: первый создаёт её, остальные ждут ту же задачу. Плюс сравнение токенов: если в сессии уже токен новее отклонённого, вернуть его без всякого refresh.

4. **Почему `SessionFence` — лок, а не актор?**
   Проверка «та же сессия?» и запись кэша должны быть атомарны. С актором вызывающий сделал бы `await` проверки, а писал бы уже вне актора. В этот зазор может проскочить выход из аккаунта. Лок выполняет оба шага в одной критической секции.

5. **Что такое `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` и почему не в пакете?**
   Неаннотированные объявления становятся `@MainActor`. Это отличный дефолт для UI-приложений: вью-модели, координаторы и вью и так работают на main. Библиотека вроде PoloKit занимается сетью, криптографией и хранением, которые не должны быть пришиты к main, поэтому она nonisolated и явная.

6. **Что меняет `NonisolatedNonsendingByDefault`?**
   `nonisolated async`-функция выполняется на executor вызывающего, а не всегда на глобальном конкурентном. У приложений он включён через approachable concurrency, у PoloKit — нет. Отсюда и то, что `refresh()` репозитория продолжается вне main.

7. **Когда допустим `@unchecked Sendable`?**
   Когда инвариант, делающий тип безопасным, можно сформулировать, а компилятор его не видит: последовательная очередь, однопоточный системный колбэк, неизменяемость после init. Инвариант пишется комментарием рядом с конформансом, как у `MockURLProtocol` и `CaptureSessionController`.

8. **`MainActor.assumeIsolated` против `Task { @MainActor in }`?**
   `assumeIsolated` выполняется синхронно и падает, если вы на самом деле не на main. Его используют, когда API гарантирует main-очередь, как делегат AVFoundation на `.main`. `Task` добавляет асинхронный переход и может переупорядочить события.

9. **Как устроена очистка `AsyncStream` при нескольких подписчиках?**
   У каждого подписчика свой continuation в словаре актора. `onTermination` (срабатывает при отмене задачи потребителя) планирует удаление на акторе. `.bufferingNewest(1)` означает, что медленный потребитель увидит только последний отчёт.

10. **Почему цикл синхронизации захватывает `self` слабо?**
    `Task` сильно удерживает захваченное. Цикл с сильной ссылкой на движок держал бы его вечно, даже после исчезновения владельца. С `[weak self]` `await self?.syncAndPlanNext` вернёт `nil`, и цикл выйдет.

11. **Как детерминированно тестировать гонку?**
    Без sleep. Удержать замоканную зависимость на `Gate` (защёлка на continuation), выполнить конкурирующее действие (выход), открыть gate и проверить состояние. Либо проверять инвариант, верный при любом чередовании: «каждый скан загружен ровно один раз», «ровно один запрос refresh».

12. **Что дают typed throws и чего они стоят?**
    Исчерпывающий `catch` по конкретному enum ошибки без приведения типов и лучшую производительность (нет экзистенциального бокса). Цена — требование к рантайму для некоторых форм: опциональные функциональные типы с typed throws требуют iOS 18. Плюс смена типа ошибки расползается по сигнатурам.

13. **Зачем проверки поколения, если задачи отменяются?**
    Отмена кооперативная и замечается только в точках проверки. Если `URLSession` уже вернул данные, код после `await` всё равно выполнится. Проверка поколения делает поздние результаты безвредными.

14. **Что плохого в `Task.detached` как быстром способе уйти с main?**
    Теряются приоритет, task-local значения и изоляция. Обычно это маскирует проблему дизайна: работа должна быть `nonisolated` или жить на отдельном акторе. В PoloClub detached-задач нет.
