-- Bonanza: translations. English is the source language: every key is the English text itself.
-- Load before the addon's own files. A missing text stays English.
local _, ns = ...
ns.L = setmetatable({}, { __index = function(_, key) return key end })
