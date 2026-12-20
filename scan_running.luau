-- Читаем MatchController.sim напрямую через gc-ссылку, которую дал gc-scan (id таблицы)
-- Проще: найти таблицу MatchController в памяти через gc-скан, потом взять её .sim
-- Здесь: получаем список всех таблиц-симуляций и печатаем сжатую сводку
local out = {}
local r = 0
-- ищем в getgenv() или используем debug.getregistry? Нет, попробуем через обход всех апвалью
local sim
local ok, res = pcall(function()
  return gcscan
end)
return "skip"
