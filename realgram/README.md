# RealGram

Форк [Telegram-iOS](https://github.com/TelegramMessenger/Telegram-iOS) (GPLv2) с функциями RealGram.
Функционал RealGram разработал Masezev.

Полная инструкция — в конце работы (Task 9 плана `docs/superpowers/plans/2026-12-16-realgram.md`).

## Сборка (кратко)

1. Codemagic → приложение из этого репозитория → Environment variables → группа `realgram`:
   `REALGRAM_BUNDLE_ID`, `TG_API_ID`, `TG_API_HASH` (Secure).
2. Запустить workflow `realgram-ipa` → скачать `RealGram.ipa`.
3. Подписать в esign **на тот же bundle ID**, что в `REALGRAM_BUNDLE_ID`.

Проверки скриптов (работают и на Windows в Git Bash): `bash realgram/check-fake-profiles.sh`,
`bash realgram/check-configuration.sh`.
