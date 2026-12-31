-- Bonanza: translations. English is the source language: every key is the English text itself.
-- Load before the addon's own files. A missing text stays English.
local _, ns = ...
ns.L = setmetatable({}, { __index = function(_, key) return key end })
-- Between two parts of a line. The fonts of a Russian client show a box in place of the middle dot.
ns.SEP = GetLocale and GetLocale() == "ruRU" and " - " or " · "
