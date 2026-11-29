# Design

## Context

Mason уже обновляет реестр и устанавливает отсутствующие пакеты из списка в `lua/settings/mason.lua`. Нативные LSP-конфигурации хранятся в `lsp/` и активируются из `lua/lsp.lua`. Команда `AtlzFormat` и существующая клавиша форматирования вызывают Conform. См. [предложение](proposal.md).

## Goals / Non-Goals

- Переиспользовать один бинарник SuperHTML для LSP и форматтера.
- Ограничить обе интеграции типом `html`. Настройка шаблонных языков и отдельных механизмов дополнения вне объёма изменения.

## Decisions

- **Установка.** Добавить `superhtml` в существующий список пакетов. Локальный кэш реестра содержит версию `v0.7.1` с бинарником `superhtml`. Mason добавляет свой каталог бинарников в начало `PATH`, доступного LSP и Conform. Отдельному установщику и собственному пути до бинарника здесь нет задачи. [Реестр Mason](https://mason-registry.dev/registry/list?search=javascript+category%3Alsp) · [Выпуск SuperHTML v0.7.1](https://github.com/kristoff-it/superhtml/releases/tag/v0.7.1).
- **Запуск LSP.** В `lsp/superhtml.lua` задать команду `{ "superhtml", "lsp" }` и тип файлов `{ "html" }`. Подкоманда использует stdin/stdout без флага `--stdio`. Активировать её вызовом `vim.lsp.enable("superhtml")` в `lua/lsp.lua`. Использовать `.git` как маркер корня, с нативным режимом отдельного файла при отсутствии рабочего пространства. Пример upstream использует `nvim-lspconfig`, но для такого объявления достаточно API Neovim. [Документация SuperHTML](https://github.com/kristoff-it/superhtml#neovim) · [Запуск по stdin/stdout](https://github.com/kristoff-it/superhtml/blob/v0.7.1/src/cli/lsp.zig) · [Конфигурация Neovim](https://github.com/neovim/nvim-lspconfig/blob/master/lsp/superhtml.lua).
- **Дополнение.** Использовать нативный `omnifunc` (`Ctrl-X Ctrl-O` в режиме вставки). SuperHTML объявляет LSP-возможность дополнения, а Neovim предоставляет стандартный способ её вызвать, поэтому регистрация отдельного обработчика не нужна. [Релизы SuperHTML](https://github.com/kristoff-it/superhtml/releases) · [Документация Neovim](https://neovim.io/doc/user/lsp.html#lsp-defaults).
- **Форматирование.** Добавить только `html = { "superhtml" }` в `formatters_by_ft`. Закреплённая версия Conform уже содержит адаптер `superhtml fmt --stdin`. Существующие вызовы Conform используют CLI с обычными настройками. LSP-форматирование также доступно у самого сервера, но для штатной команды достаточно одного маршрута через Conform. [Адаптер Conform](https://github.com/stevearc/conform.nvim/blob/3543d000dafbc41cc7761d860cfdb24e82154f75/lua/conform/formatters/superhtml.lua).

## Risks / Trade-offs

- Mason устанавливает пакет асинхронно. При первой установке проверять подключение после появления бинарника. HTML-буфер, открытый раньше, может потребоваться открыть заново. В плане используется существующий цикл установки и открытия файла.
- SuperHTML ориентирован на HTML5 и требует явного закрытия некоторых тегов, для которых стандарт допускает опущенный закрывающий тег. Шаблонный HTML может давать ошибки при полной валидации. Сохранить штатный режим проверки и использовать обычный HTML5 с явно закрытыми тегами для приёмки. [Ограничения SuperHTML](https://github.com/kristoff-it/superhtml#superhtml-cli-tool) · [Пояснение об опущенных закрывающих тегах](https://github.com/kristoff-it/superhtml#why-does-superhtml-consider-unclosed-li-elements-an-error).

## Migration Plan

При первом запуске обновлённой конфигурации Mason установит пакет, если он доступен для платформы. Для отката убрать добавленный пакет из списка, привязку форматтера и активацию с конфигурацией LSP.
