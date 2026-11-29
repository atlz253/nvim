# Proposal

## Why

В текущей конфигурации Neovim для HTML нет языкового сервера и форматтера Conform. SuperHTML добавит диагностику HTML5, LSP-дополнение и форматирование через уже используемые инструменты.

## What Changes

- Добавить `superhtml` в декларативный список пакетов Mason. Пакет доступен в реестре.
- Автоматически подключать SuperHTML через нативный LSP Neovim только к буферам с типом `html`. Для дополнения использовать стандартный механизм Neovim.
- Привязать встроенный форматтер SuperHTML в Conform к типу `html`. Существующие команды форматирования будут работать и для HTML.
- Исключить из объёма изменений новые плагины, Emmet, `vscode-html-language-server`, поддержку JSX и TSX через SuperHTML и изменения других языковых серверов.

## Capabilities

### New Capabilities

- `html-language-support` — автоматическое подключение языкового сервера, диагностика, дополнение и форматирование HTML.

### Modified Capabilities

## Impact

Затронуты список пакетов в `lua/settings/mason.lua`, активация LSP в `lua/lsp.lua`, новая конфигурация `lsp/superhtml.lua` и список форматтеров в `lua/settings/conform.lua`. SuperHTML будет одной общей зависимостью для сервера и форматтера.
