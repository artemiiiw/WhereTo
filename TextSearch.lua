-- TextSearch.lua — WhereTo v1.1.0 (Azeroth & WoW Forever GPS Navigator)
-- UTF-8 кириллица/английский: нижний регистр, ё→е, исправление раскладки и
-- смешанных опечаток, стоп-слова, стемминг падежей, алиасы/сленг, нечёткий поиск.
-- Чистый Lua 5.1 (без goto, без \z, без table.unpack / string.rep с разделителем).

local addonName, ns = ...
ns = ns or {}
local WT = _G.WhereTo or {}
_G.WhereTo = WT
WT.ns = ns

local TS = {}
WT.TextSearch = TS
ns.TextSearch = TS

local byte, char, sub, gsub, find, lower = string.byte, string.char, string.sub, string.gsub, string.find, string.lower
local tinsert, concat = table.insert, table.concat

--------------------------------------------------------------------------------
-- UTF-8 helpers
--------------------------------------------------------------------------------

--- Split a UTF-8 string into an array of characters (byte sequences).
function TS.Chars(s)
    local out = {}
    if type(s) ~= "string" then return out end
    local i, n = 1, #s
    while i <= n do
        local c = byte(s, i)
        local len = 1
        if c >= 240 then len = 4 elseif c >= 224 then len = 3 elseif c >= 192 then len = 2 end
        out[#out + 1] = sub(s, i, i + len - 1)
        i = i + len
    end
    return out
end

function TS.Len(s)
    return #TS.Chars(s)
end

local function isCyrChar(ch)
    local b1 = byte(ch, 1)
    return #ch == 2 and (b1 == 208 or b1 == 209)
end

local function isLatinChar(ch)
    if #ch ~= 1 then return false end
    local b = byte(ch)
    return (b >= 97 and b <= 122) or (b >= 65 and b <= 90)
end

TS.IsCyrChar = isCyrChar
TS.IsLatinChar = isLatinChar

--------------------------------------------------------------------------------
-- Lowercasing (Lua 5.1 string.lower only lowers ASCII)
--------------------------------------------------------------------------------

local CYR_LOWER = {}
do
    -- А..П  (\208\144..\208\159) -> а..п (\208\176..\208\191)
    for b = 144, 159 do CYR_LOWER[char(208, b)] = char(208, b + 32) end
    -- Р..Я  (\208\160..\208\175) -> р..я (\209\128..\209\143)
    for b = 160, 175 do CYR_LOWER[char(208, b)] = char(209, b - 32) end
    CYR_LOWER["\208\129"] = "\208\181" -- Ё -> е
    CYR_LOWER["\209\145"] = "\208\181" -- ё -> е
end

--- Lower-case ASCII + Russian Cyrillic, ё/Ё -> е.
function TS.Lower(s)
    if type(s) ~= "string" then return "" end
    s = lower(s)
    s = gsub(s, "[\208\209][\128-\191]", CYR_LOWER)
    return s
end

-- Loose fold for comparing (э->е, й->и, ъ->ь). Applied to both sides of every comparison.
local FOLD = {
    ["\209\141"] = "\208\181", -- э -> е
    ["\208\185"] = "\208\184", -- й -> и
    ["\209\138"] = "\209\140", -- ъ -> ь
}
function TS.Fold(s)
    if type(s) ~= "string" then return "" end
    return (gsub(s, "[\208\209][\128-\191]", FOLD))
end

--- Collapse consecutive duplicate UTF-8 characters ("оргриммар" -> "оргримар", "прибамбасск" -> "прибамбаск").
function TS.Dedup(s)
    if type(s) ~= "string" or s == "" then return "" end
    local chars = TS.Chars(s)
    if #chars <= 1 then return s end
    local out = { chars[1] }
    for i = 2, #chars do
        if chars[i] ~= chars[i - 1] then
            out[#out + 1] = chars[i]
        end
    end
    return concat(out)
end

--------------------------------------------------------------------------------
-- Keyboard layout (QWERTY -> ЙЦУКЕН) and lookalikes
--------------------------------------------------------------------------------

local LAYOUT = {
    q = "й", w = "ц", e = "у", r = "к", t = "е", y = "н", u = "г", i = "ш", o = "щ", p = "з",
    ["["] = "х", ["]"] = "ъ", a = "ф", s = "ы", d = "в", f = "а", g = "п", h = "р", j = "о",
    k = "л", l = "д", [";"] = "ж", ["'"] = "э", z = "я", x = "ч", c = "с", v = "м", b = "и",
    n = "т", m = "ь", [","] = "б", ["."] = "ю", ["`"] = "ё", ["{"] = "х", ["}"] = "ъ",
    [":"] = "ж", ["\""] = "э", ["<"] = "б", [">"] = "ю", ["~"] = "ё",
}
TS.LAYOUT = LAYOUT

-- Visual homoglyphs typed with Latin letters inside Cyrillic words.
local LOOKALIKE = {
    a = "а", c = "с", e = "е", o = "о", p = "р", x = "х", y = "у", k = "к", m = "м",
    t = "т", b = "в", h = "н",
}

--- Convert a whole string typed on the wrong (English) layout into Russian.
function TS.LayoutEnToRu(s)
    if type(s) ~= "string" then return "" end
    local out = {}
    local chars = TS.Chars(lower(s))
    for i = 1, #chars do
        local ch = chars[i]
        out[#out + 1] = LAYOUT[ch] or ch
    end
    return TS.Lower(concat(out))
end

--- Count Latin vs Cyrillic letters.
function TS.ScriptStats(s)
    local lat, cyr = 0, 0
    local chars = TS.Chars(s)
    for i = 1, #chars do
        if isLatinChar(chars[i]) then lat = lat + 1 elseif isCyrChar(chars[i]) then cyr = cyr + 1 end
    end
    return lat, cyr
end

--- Inside a word that is mostly Cyrillic, replace stray Latin letters:
--- lookalikes (a,e,o,c,p,x,...) by their Cyrillic twin, anything else by the key under it.
local function fixMixedWord(word)
    local chars = TS.Chars(word)
    local lat, cyr = 0, 0
    for i = 1, #chars do
        if isLatinChar(chars[i]) then lat = lat + 1 elseif isCyrChar(chars[i]) then cyr = cyr + 1 end
    end
    if lat == 0 or cyr == 0 then return word end
    for i = 1, #chars do
        local ch = chars[i]
        if isLatinChar(ch) then
            local l = lower(ch)
            -- At the very start of a word the user's finger was on the wrong layout
            -- (e.g. "rак" -> "как"), so prefer the key map there; inside, prefer lookalikes.
            if i == 1 then
                chars[i] = LAYOUT[l] or LOOKALIKE[l] or ch
            else
                chars[i] = LOOKALIKE[l] or LAYOUT[l] or ch
            end
        end
    end
    return concat(chars)
end
TS.FixMixedWord = fixMixedWord

--------------------------------------------------------------------------------
-- Normalization & tokens
--------------------------------------------------------------------------------

--- Lower-case, strip WoW escapes & punctuation, collapse whitespace.
--- Apostrophes are removed so "Зул'Фаррак" == "зулфаррак".
function TS.Normalize(s)
    if type(s) ~= "string" then return "" end
    s = gsub(s, "|c%x%x%x%x%x%x%x%x", "")
    s = gsub(s, "|r", "")
    s = gsub(s, "|T.-|t", "")
    s = TS.Lower(s)
    s = gsub(s, "\226\128\153", "")   -- ’
    s = gsub(s, "'", "")
    s = gsub(s, "`", "")
    s = gsub(s, "\194\160", " ")      -- NBSP (U+00A0, used throughout QuestieDB ruRU!)
    s = gsub(s, "\226\128\175", " ")  -- narrow NBSP (U+202F)
    s = gsub(s, "\194\171", " ")      -- «
    s = gsub(s, "\194\187", " ")      -- »
    s = gsub(s, "\226\128\148", " ")  -- —
    s = gsub(s, "\226\128\147", " ")  -- –
    s = gsub(s, "\226\128\156", " ")  -- “
    s = gsub(s, "\226\128\157", " ")  -- ”
    s = gsub(s, "\226\132\150", " ")  -- №
    s = gsub(s, "[%?%!%,%.%\"%:%;%(%)%[%]%{%}/\\%+%*#<>]", " ")
    s = gsub(s, "%-", " ")
    s = gsub(s, "%s+", " ")
    s = gsub(s, "^ ", "")
    s = gsub(s, " $", "")
    return s
end

--- Normalize and fix single mixed-layout typos inside words.
function TS.NormalizeFix(s)
    local n = TS.Normalize(s)
    local words = {}
    for w in string.gmatch(n, "%S+") do words[#words + 1] = fixMixedWord(w) end
    return concat(words, " ")
end

function TS.Tokens(s)
    local out = {}
    if type(s) ~= "string" then return out end
    for w in string.gmatch(s, "%S+") do out[#out + 1] = w end
    return out
end

--------------------------------------------------------------------------------
-- Stop words (conversational filler) & prepositions
--------------------------------------------------------------------------------

local STOP_LIST = {
    "как", "rак", "куда", "отсюда", "от", "до", "в", "во", "на", "к", "ко", "у", "из", "с", "со",
    "по", "за", "для", "мне", "нам", "тут", "здесь", "там", "сейчас", "быстро", "быстрее", "проще",
    "лучше", "добраться", "попасть", "пройти", "дойти", "доехать", "доплыть", "долететь", "бежать",
    "побежать", "идти", "пойти", "лететь", "плыть", "ехать", "где", "находится", "находятся",
    "искать", "найти", "взять", "сдать", "ближайшая", "ближайший", "ближайшее", "ближайшие",
    "ближайшую", "ближайшего", "ближайшей", "рядом", "коорды", "координаты", "точка", "точку",
    "маршрут", "путь", "дорога", "дорогу", "вход", "пожалуйста", "плиз", "подскажи", "скажи",
    "покажи", "дай", "этот", "эта", "это", "этого", "этой", "эту", "этом", "тот", "та", "того",
    "той", "мой", "моя", "мое", "моего", "ли", "а", "и", "же", "бы", "можно", "нужно", "надо",
    "хочу", "мне", "я", "ты", "есть", "какой", "какая", "какие", "самый", "самая", "самое",
    "отсюда", "туда", "сюда", "ко", "про", "о", "об", "ну", "вот", "блин", "где-то", "где то",
    "столица", "данж", "подземелье", "инст", "инстанс", "локация", "зона", "нпс", "моб", "босс",
    "the", "to", "of", "a", "an", "in", "at", "how", "where", "is", "get", "go", "nearest", "do", "i", "can", "find", "reach", "dungeon", "capital",
    "please", "from", "way", "route",
}
local STOP = {}
for i = 1, #STOP_LIST do STOP[STOP_LIST[i]] = true end
TS.STOP = STOP

local ORIGIN_PREP = { ["из"] = true, ["от"] = true, ["изо"] = true, ["from"] = true }
local DEST_PREP = {
    ["в"] = true, ["во"] = true, ["до"] = true, ["к"] = true, ["ко"] = true, ["на"] = true,
    ["to"] = true, ["into"] = true,
}
TS.ORIGIN_PREP, TS.DEST_PREP = ORIGIN_PREP, DEST_PREP

function TS.IsStop(w) return STOP[w] == true end

--------------------------------------------------------------------------------
-- Russian stemmer (strip inflectional suffix, keep >= 3 UTF-8 chars)
--------------------------------------------------------------------------------

local SUFFIXES = {
    "ами", "ями", "ого", "его", "ому", "ему", "ах", "ях", "ов", "ев", "ей", "ой", "ий", "ый",
    "ая", "яя", "ое", "ее", "ам", "ям", "ом", "ем", "ую", "юю", "а", "я", "у", "ю", "е", "и",
    "ы", "ь",
}
-- Precompute byte lengths, longest first (already ordered by length groups).
local SUF = {}
for i = 1, #SUFFIXES do
    local f = TS.Fold(SUFFIXES[i])
    SUF[i] = { s = f, n = #f, c = TS.Len(f) }
end

function TS.Stem(w)
    if type(w) ~= "string" then return "" end
    w = TS.Fold(w)
    local clen = TS.Len(w)
    if clen <= 3 then return w end
    for i = 1, #SUF do
        local sf = SUF[i]
        if #w > sf.n and sub(w, -sf.n) == sf.s and (clen - sf.c) >= 3 then
            return sub(w, 1, #w - sf.n)
        end
    end
    return w
end

--------------------------------------------------------------------------------
-- Levenshtein over UTF-8 characters (for typo tolerance)
--------------------------------------------------------------------------------

function TS.Distance(a, b, maxD)
    local ca, cb = TS.Chars(a), TS.Chars(b)
    local la, lb = #ca, #cb
    if maxD and math.abs(la - lb) > maxD then return maxD + 1 end
    if la == 0 then return lb end
    if lb == 0 then return la end
    local prev, cur = {}, {}
    for j = 0, lb do prev[j] = j end
    for i = 1, la do
        cur[0] = i
        local rowMin = cur[0]
        for j = 1, lb do
            local cost = (ca[i] == cb[j]) and 0 or 1
            local v = prev[j] + 1
            if cur[j - 1] + 1 < v then v = cur[j - 1] + 1 end
            if prev[j - 1] + cost < v then v = prev[j - 1] + cost end
            cur[j] = v
            if v < rowMin then rowMin = v end
        end
        if maxD and rowMin > maxD then return maxD + 1 end
        prev, cur = cur, prev
    end
    return prev[lb]
end

--------------------------------------------------------------------------------
-- Intents (service categories / quest turn-in / transport)
--------------------------------------------------------------------------------

-- Each rule: list of normalized trigger stems (prefix match on token, or exact phrase).
local INTENTS = {
    { key = "repair", words = { "починк", "почини", "ремонт", "кузнец", "бронник", "repair", "чинить", "починиться" } },
    { key = "flight", words = { "полетк", "полетн", "грифон", "ветрокрыл", "гиппогриф", "нетопыр", "укротител", "flight", "fly", "fp", "taxi", "летун", "gryphon", "wyvern" },
      phrases = { "мастер полетов", "распорядитель полетов", "мастер полета", "flight master", "flight path", "gryphon master", "wind rider master", "hippogryph master", "bat handler" } },
    { key = "inn", words = { "таверн", "трактир", "трактирщик", "innkeeper", "inn", "камень возвращения" },
      phrases = { "камень возвращения", "привязать камень", "hearthstone" } },
    { key = "bank", words = { "банк", "банкир", "хранилищ", "bank" } },
    { key = "auction", words = { "аукцион", "ах", "ah", "auction" } },
    { key = "stable", words = { "конюшн", "стойл", "stable" }, phrases = { "смотритель стойл", "stable master" } },
    { key = "mailbox", words = { "почта", "почты", "почту", "почтов", "ящик", "mail", "mailbox" } },
    { key = "battlemaster", words = { "военачальн", "battlemaster", "battlemasters", "бг", "bg", "pvp", "пвп" },
      phrases = { "поле боя", "поля боя", "полей боя", "на бг", "battleground", "battlegrounds", "war room" } },
    { key = "weapon_trainer", words = { "оружейник", "оружи", "огнестрел", "ружье", "ружья", "луки", "мечи", "кинжал", "топор", "дробящ", "weapon", "weapons", "weaponsmith" },
      phrases = { "мастер оружия", "weapon master", "weapon trainer" } },
    { key = "prof_trainer", words = { "професси", "кузнечн", "кожевнич", "горное", "горному", "горного", "шахтер", "травнич",
        "алхими", "врачеван", "кулинар", "повар", "снятие шкур", "свежеван", "наложени", "зачаровани", "энчант", "инженер", "портняж",
        "портн", "рыбн", "рыбалк", "рыболов", "яды", "ядов", "blacksmith", "leatherwork", "mining", "herbalism", "alchemy", "cooking", "skinning", "enchanting", "engineering", "tailoring", "fishing", "poisons", "profession" },
      phrases = { "первая помощь", "первой помощи", "снятие шкур", "наложение чар", "рыбная ловля", "first aid", "profession trainer" } },
    { key = "class_trainer", words = { "тренер", "наставник", "наставниц", "учител", "trainer" } },
    { key = "transport", words = { "транспорт", "корабл", "причал", "дирижабл", "цеппелин", "портал", "паром", "лодк", "пристан", "zeppelin", "boat", "ship" } },
}
TS.INTENTS = INTENTS

local CLASS_WORDS = {
    ROGUE = { "разбойн", "рога", "роги", "rogue" },
    WARRIOR = { "воин", "вар", "warrior" },
    MAGE = { "маг", "магов", "mage" },
    PRIEST = { "жрец", "жриц", "прист", "priest" },
    HUNTER = { "охотн", "хант", "hunter" },
    DRUID = { "друид", "druid" },
    PALADIN = { "паладин", "пал", "paladin" },
    SHAMAN = { "шаман", "shaman" },
    WARLOCK = { "чернокниж", "варлок", "лок", "warlock" },
}
TS.CLASS_WORDS = CLASS_WORDS

-- Profession keyword -> list of subName stems to match (ru + en).
local PROF_WORDS = {
    { k = { "кузнечн", "кузнец", "blacksmith" }, sub = { "кузнеч", "кузнец", "бронник", "blacksmith" } },
    { k = { "кожевнич", "кожевник", "leatherwork" }, sub = { "кожевн", "leatherwork" } },
    { k = { "горное", "горному", "горного", "шахтер", "горняк", "mining", "miner" }, sub = { "горн", "шахтер", "miner", "mining" } },
    { k = { "травнич", "травник", "herbalism", "herb" }, sub = { "травни", "herbalis" } },
    { k = { "алхими", "alchem" }, sub = { "алхими", "alchem" } },
    { k = { "первая помощь", "первой помощи", "врачеван", "бинты", "врач", "first aid", "bandage" }, sub = { "первой помощ", "врачеван", "врач", "травматолог", "medic", "first aid" } },
    { k = { "кулинар", "повар", "cook" }, sub = { "кулинар", "повар", "мясник", "cook" } },
    { k = { "снятие шкур", "свежеван", "шкур", "skinn" }, sub = { "снятия шкур", "шкур", "свежеван", "skinn" } },
    { k = { "наложени", "зачаровани", "энчант", "наложение чар", "enchant" }, sub = { "наложени", "зачаров", "enchant" } },
    { k = { "инженер", "engineer" }, sub = { "инженер", "engineer" } },
    { k = { "портняж", "портн", "tailor" }, sub = { "портн", "шить", "tailor" } },
    { k = { "рыбн", "рыбалк", "рыболов", "рыбная ловля", "fish" }, sub = { "рыб", "fish" } },
    { k = { "яды", "ядов", "poison" }, sub = { "яд", "poison" } },
}
TS.PROF_WORDS = PROF_WORDS

local function tokenHasPrefix(tok, prefix)
    return tok == prefix or (#tok > #prefix and sub(tok, 1, #prefix) == prefix)
end

--- Does token `tok` (or phrase `text`) trigger the word rule `w`?
local function wordHits(tok, w)
    if find(w, " ", 1, true) then return false end
    local fw = TS.Fold(w)
    local ft = TS.Fold(tok)
    if TS.Len(fw) <= 2 then return ft == fw end
    return tokenHasPrefix(ft, fw)
end

--- Detect service intent. Returns key, set of token indexes consumed, extra (class / prof).
function TS.DetectIntent(tokens, text)
    local consumed = {}
    local found
    local ftext = " " .. TS.Fold(text or concat(tokens, " ")) .. " "
    for r = 1, #INTENTS do
        local rule = INTENTS[r]
        local hit = false
        if rule.phrases then
            for p = 1, #rule.phrases do
                local ph = TS.Fold(rule.phrases[p])
                if find(ftext, " " .. ph, 1, true) then
                    hit = true
                    for w in string.gmatch(ph, "%S+") do
                        for i = 1, #tokens do
                            if tokenHasPrefix(TS.Fold(tokens[i]), sub(w, 1, math.min(#w, 8))) then consumed[i] = true end
                        end
                    end
                end
            end
        end
        for i = 1, #tokens do
            for w = 1, #rule.words do
                if wordHits(tokens[i], rule.words[w]) then
                    hit = true
                    consumed[i] = true
                end
            end
        end
        if hit and not found then found = rule.key end
        if hit and found ~= rule.key then
            -- More specific trainer kinds win over generic "тренер"
            if found == "class_trainer" and (rule.key == "weapon_trainer" or rule.key == "prof_trainer") then found = rule.key end
        end
    end
    -- "тренер кузнечного дела" -> prof_trainer even though "тренер" was found first
    if found == "class_trainer" or found == "repair" then
        for i = 1, #tokens do
            for p = 1, #PROF_WORDS do
                local pr = PROF_WORDS[p]
                for k = 1, #pr.k do
                    if not find(pr.k[k], " ", 1, true) and tokenHasPrefix(TS.Fold(tokens[i]), TS.Fold(pr.k[k])) then
                        -- "кузнец" alone means repair; only with "тренер" it is a profession trainer
                        if found == "class_trainer" then found = "prof_trainer" end
                    end
                end
            end
        end
    end
    local extra = {}
    if found == "class_trainer" or found == "prof_trainer" or found == "weapon_trainer" then
        for i = 1, #tokens do
            for cls, words in pairs(CLASS_WORDS) do
                for w = 1, #words do
                    local cw = TS.Fold(words[w])
                    local t = TS.Fold(tokens[i])
                    local ok
                    if TS.Len(cw) <= 3 then ok = (t == cw or t == cw .. "а" or t == cw .. "ов" or t == cw .. "у" or t == cw .. "и")
                    else ok = tokenHasPrefix(t, cw) end
                    if ok then extra.class = cls; consumed[i] = true end
                end
            end
        end
        if extra.class and found == "prof_trainer" then found = "class_trainer" end
        if found == "prof_trainer" then
            for p = 1, #PROF_WORDS do
                local pr = PROF_WORDS[p]
                for k = 1, #pr.k do
                    local kw = TS.Fold(pr.k[k])
                    local hit = false
                    if find(kw, " ", 1, true) then
                        hit = find(ftext, " " .. kw, 1, true) ~= nil
                    else
                        for i = 1, #tokens do
                            if tokenHasPrefix(TS.Fold(tokens[i]), kw) then hit = true; consumed[i] = true end
                        end
                    end
                    if hit and not extra.prof then extra.prof = pr.sub end
                end
            end
        end
    end
    -- consume helper words around trainers
    if found then
        for i = 1, #tokens do
            local t = tokens[i]
            if t == "дела" or t == "дело" or t == "класса" or t == "класс" or t == "мастер" or t == "мастера" then consumed[i] = true end
        end
    end
    return found, consumed, extra
end

--------------------------------------------------------------------------------
-- Query parsing: origin / destination / intent / turn-in
--------------------------------------------------------------------------------

--- Parse a normalized query string into parts.
---@return table { tokens, destTokens, originTokens, intent, intentExtra, turnIn, text }
function TS.Parse(normText)
    local tokens = TS.Tokens(normText)
    local intent, consumed, extra = TS.DetectIntent(tokens, normText)
    local turnIn = false
    for i = 1, #tokens do
        local t = tokens[i]
        if t == "сдать" or t == "сдавать" or t == "сдача" or t == "сдачи" or t == "сдам" or t == "turnin" or (t == "turn" and tokens[i + 1] == "in") then turnIn = true end
    end
    local dest, origin = {}, {}
    local mode = "dest"
    for i = 1, #tokens do
        local t = tokens[i]
        if ORIGIN_PREP[t] then
            mode = "origin"
        elseif DEST_PREP[t] then
            mode = "dest"
        elseif not consumed[i] and not STOP[t] then
            if mode == "origin" then origin[#origin + 1] = t else dest[#dest + 1] = t end
        end
    end
    return {
        text = normText,
        tokens = tokens,
        destTokens = dest,
        originTokens = origin,
        intent = intent,
        intentExtra = extra,
        turnIn = turnIn,
    }
end

--------------------------------------------------------------------------------
-- Name matching & scoring
--------------------------------------------------------------------------------

--- Prepare a candidate name for repeated matching.
function TS.PrepareName(name)
    local n = TS.Fold(TS.Normalize(name))
    local toks = TS.Tokens(n)
    local stems, dedupToks, dedupStems = {}, {}, {}
    for i = 1, #toks do
        stems[i] = TS.Stem(toks[i])
        dedupToks[i] = TS.Dedup(toks[i])
        dedupStems[i] = TS.Dedup(stems[i])
    end
    return { norm = n, dedupNorm = TS.Dedup(n), tokens = toks, stems = stems, dedupTokens = dedupToks, dedupStems = dedupStems }
end

local GENERIC_GEO = {
    ["лес"] = true, ["леса"] = true, ["горы"] = true, ["гора"] = true, ["земли"] = true,
    ["долина"] = true, ["остров"] = true, ["берега"] = true, ["берег"] = true, ["край"] = true,
    ["бор"] = true, ["холм"] = true, ["бухта"] = true, ["гавань"] = true, ["пик"] = true,
    ["лагерь"] = true, ["деревня"] = true, ["застава"] = true, ["крепость"] = true, ["квартал"] = true,
    ["аллея"] = true, ["храм"] = true, ["руины"] = true, ["пещеры"] = true, ["предгорья"] = true,
    ["нагорье"] = true, ["перевал"] = true, ["болото"] = true, ["кратер"] = true, ["поляна"] = true,
    ["топи"] = true, ["ключи"] = true, ["ущелье"] = true, ["город"] = true, ["палаты"] = true,
    ["терраса"] = true, ["площадь"] = true, ["зал"] = true, ["башня"] = true, ["шахта"] = true,
}

-- Score one query token against one name token. 0 = no match.
local function tokenScore(q, qStem, qDedup, qDedupStem, nt, ntStem, ntDedup, ntDedupStem)
    if q == nt then return 4 end
    local ql, nl = TS.Len(q), TS.Len(nt)
    if ql <= 2 or nl <= 2 then return 0 end
    if qDedup == ntDedup and TS.Len(qDedup) >= 3 then return 3.7 end
    if ql >= 3 and tokenHasPrefix(nt, q) then return 3 end
    if qStem == ntStem and TS.Len(qStem) >= 3 then return 2.7 end
    if qDedupStem == ntDedupStem and TS.Len(qDedupStem) >= 3 then return 2.6 end
    if TS.Len(qStem) >= 3 and (tokenHasPrefix(nt, qStem) or tokenHasPrefix(q, ntStem)) and TS.Len(ntStem) >= 3 then return 2.3 end
    if TS.Len(qDedupStem) >= 4 and (tokenHasPrefix(ntDedup, qDedupStem) or tokenHasPrefix(qDedup, ntDedupStem)) and TS.Len(ntDedupStem) >= 4 then return 2.2 end
    local qdl, ndl = TS.Len(qDedupStem), TS.Len(ntDedupStem)
    if qdl >= 5 and ndl >= 5 then
        local d1 = TS.Distance(qDedupStem, ntDedupStem, 2)
        if d1 <= 1 then return 2.1 end
        if d1 == 2 and qdl >= 6 and ndl >= 6 then
            local qc, nc = TS.Chars(qDedupStem), TS.Chars(ntDedupStem)
            if qc[1] == nc[1] then return 1.85 end
        end
    end
    if ql >= 5 and nl >= 5 then
        local maxD = (ql >= 7) and 2 or 1
        local d = TS.Distance(qStem, ntStem, maxD)
        if d <= 1 then return 1.9 end
        if d == 2 and TS.Chars(qStem)[1] == TS.Chars(ntStem)[1] then return 1.7 end
    end
    if ql >= 4 and find(nt, q, 1, true) then return 1 end
    return 0
end

--- Score a list of query tokens against a prepared name.
--- Returns a score in [0..5]; boosts distinctive single-word matches on multi-word place names.
function TS.ScoreTokens(qTokens, prepared)
    if #qTokens == 0 or #prepared.tokens == 0 then return 0 end
    local fq, qs, fd, fds = {}, {}, {}, {}
    for i = 1, #qTokens do
        fq[i] = TS.Fold(qTokens[i])
        qs[i] = TS.Stem(fq[i])
        fd[i] = TS.Dedup(fq[i])
        fds[i] = TS.Dedup(qs[i])
    end
    -- Exact whole phrase (or exact after double-letter dedup)
    local joined = concat(fq, " ")
    if joined == prepared.norm then return 5 end
    if concat(fd, " ") == (prepared.dedupNorm or TS.Dedup(prepared.norm)) and TS.Len(joined) >= 4 then return 4.7 end
    local total, matchedName, distinctiveHits = 0, 0, 0
    local usedQ = {}
    local pDedup = prepared.dedupTokens or {}
    local pDedupStems = prepared.dedupStems or {}
    for j = 1, #prepared.tokens do
        local best, bestI = 0, nil
        local nt = prepared.tokens[j]
        local nts = prepared.stems[j]
        local ntd = pDedup[j] or TS.Dedup(nt)
        local ntds = pDedupStems[j] or TS.Dedup(nts)
        for i = 1, #fq do
            if not usedQ[i] then
                local s = tokenScore(fq[i], qs[i], fd[i], fds[i], nt, nts, ntd, ntds)
                if s > best then best, bestI = s, i end
            end
        end
        if bestI then
            usedQ[bestI] = true
            matchedName = matchedName + 1
            total = total + best
            if not GENERIC_GEO[nt] and TS.Len(nt) >= 4 and best >= 2.1 then
                distinctiveHits = distinctiveHits + 1
            end
        end
    end
    if matchedName == 0 then return 0 end
    local unmatchedQ = 0
    for i = 1, #fq do if not usedQ[i] then unmatchedQ = unmatchedQ + 1 end end
    local coverage = matchedName / #prepared.tokens
    if distinctiveHits == matchedName and unmatchedQ == 0 and #prepared.tokens <= 3 and coverage < 0.85 then
        coverage = 0.75 + 0.25 * coverage
    end
    local avg = total / matchedName
    local score = avg * coverage
    -- Penalise extra unexplained query words lightly
    score = score - 0.25 * unmatchedQ
    return score
end

--------------------------------------------------------------------------------
-- Alias dictionary (slang / transliteration) -> canonical place key
--------------------------------------------------------------------------------

TS.ALIASES = {
    auberdine = { "абердин", "аубердин", "auberdine", "оберндин", "аубердина" },
    ironforge = { "айронфордж", "иф", "ironforge", "стальгорн", "if", "стальгорна", "айрон" },
    stormwind = { "шторм", "шг", "штормград", "stormwind", "sw", "штормвинд", "штормграда" },
    darnassus = { "дарнас", "darnassus", "дарнасс", "дарнаса" },
    teldrassil = { "тельдрассил", "тельдрасил", "телдрасил", "teldrassil" },
    undercity = { "андерсити", "подгород", "uc", "undercity", "андер", "подгорода" },
    orgrimmar = { "оргри", "оргриммар", "огримар", "оргримар", "огриммар", "orgri", "orgrimmar", "орг", "огри", "огримара", "оргриммара" },
    thunderbluff = { "тб", "громовой утес", "громовой", "тандер блафф", "thunder bluff", "tb" },
    bootybay = { "пиратка", "бб", "бути бей", "booty bay", "пиратская бухта" },
    ratchet = { "кабестан", "ратчет", "ratchet" },
    southshore = { "южнобережье", "саутшор", "southshore" },
    menethil = { "менетил", "гавань менетилов", "menethil", "менетилов" },
    gadgetzan = { "прибамбасск", "прибамбаск", "гаджетзан", "gadgetzan" },
    hallofthanes = { "чт", "чертоги танов", "таны", "hall of thanes", "halls of thanes", "чертоги", "танов" },
    ruinslordaeron = { "рл", "руины лордаэрона", "лордаэрон", "ruins of lordaeron", "лордаерон", "руины лордаерона" },
    deadmines = { "мк", "дедмайнс", "мертвые копи", "копи", "deadmines", "vc", "дм копи" },
    stockade = { "тюрьма", "стоккады", "stockade", "stockades", "тюрьма штормграда" },
    wailingcaverns = { "пс", "пещеры стенаний", "wc", "wailing caverns" },
    ragefire = { "оп", "огненная пропасть", "rfc", "ragefire" },
    shadowfang = { "ктк", "крепость темного клыка", "sfk", "shadowfang", "темного клыка" },
    blackfathom = { "нп", "непроглядная пучина", "bfd", "blackfathom", "пучина" },
    gnomeregan = { "гномреган", "гномереган", "gnomeregan", "гномер" },
    scarlet = { "алый", "монастырь", "см", "монастырь алого ордена", "sm", "scarlet monastery", "алого", "scarlet" },
    rfk = { "ли", "лабиринт иглошкурых", "лабиринты иглошкурых", "rfk", "razorfen kraul" },
    rfd = { "ки", "курганы иглошкурых", "rfd", "razorfen downs" },
    zulfarrak = { "зф", "зулфаррак", "зулфарак", "zf", "zul farrak", "zulfarrak" },
    uldaman = { "ульдаман", "uldaman", "ульда" },
    maraudon = { "марадон", "мародон", "мара", "maraudon" },
    sunkentemple = { "затонувший храм", "храм аталхаккара", "аталхакар", "st", "sunken temple", "аталхаккар" },
    brd = { "гчг", "глубины черной горы", "brd", "blackrock depths" },
    brs = { "пчг", "пик черной горы", "lbrs", "ubrs", "blackrock spire" },
    diremaul = { "забытый город", "дм", "dire maul", "dm" },
    scholomance = { "некроситет", "шоломанс", "scholomance", "шоло", "scholo" },
    stratholme = { "стратхольм", "страт", "stratholme", "strat" },
    naxxramas = { "накс", "наксрамас", "naxx", "naxxramas" },
    aq = { "анкираж", "ак20", "ак40", "aq", "aq20", "aq40", "ahnqiraj" },
    zulgurub = { "зг", "зулгуруб", "zg", "zulgurub" },
    moltencore = { "он", "огненные недра", "mc", "molten core" },
    bwl = { "лкт", "логово крыла тьмы", "bwl", "blackwing lair" },
    onyxia = { "оня", "логово ониксии", "ониксия", "onyxia" },
    tram = { "поезд", "подземный поезд", "метро", "tram", "deeprun tram", "трамвай" },
    excavation = { "раскопки", "раскопки в болотине", "excavation site", "excavation" },
    zone_1424 = { "хилсбрад", "хб", "hillsbrad" },
    zone_1434 = { "ств", "тд", "stv", "тернистая" },
    zone_1436 = { "зк", "вестфолл", "westfall" },
    zone_1417 = { "арати", "arathi" },
    zone_1416 = { "альтерак", "alterac" },
    zone_1420 = { "тирисфаль", "tirisfal" },
    zone_1429 = { "элвинн", "элвин", "elwynn" },
    zone_1422 = { "зчз", "wpl" },
    zone_1423 = { "вчз", "epl" },
    zone_1448 = { "фельвуд", "оскверненный лес", "felwood" },
    zone_1449 = { "унгоро", "ungoro" },
    zone_1452 = { "винтерспринг", "зимние ключи", "winterspring" },
    zone_1413 = { "барренс", "степи", "barrens" },
    zone_2482 = { "хиджал", "hyjal" },
    zone_2521 = { "зефрас", "zephras" },
    -- v1.1.3: flight-point outposts
    talrendis = { "талрендис", "застава талрендис", "talrendis", "talrendis point" },
    valormok = { "валормок", "valormok" },
    talonbranch = { "поляна когтистых ветвей", "когтистых ветвей", "когтистые ветви", "talonbranch", "talonbranch glade" },
    bloodvenom = { "застава отравленной крови", "отравленной крови", "отравленная кровь", "bloodvenom", "bloodvenom post" },
    stonetalonpeak = { "пик каменного когтя", "пик когтя", "stonetalon peak" },
    thalanaar = { "таланаар", "таланар", "thalanaar" },
    zoramgar = { "зорамгар", "зорам гар", "форт зорамгар", "zoramgar", "zoram gar", "zoramgar outpost" },
    morgansvigil = { "дозор моргана", "моргана", "morgans vigil", "morgan vigil" },
    flamecrest = { "пламенеющий стяг", "пламенеющего стяга", "flame crest", "flamecrest" },
    revantusk = { "деревня сломанного клыка", "сломанного клыка", "сломанный клык", "revantusk", "revantusk village" },
}

local aliasIndex   -- normFolded alias -> key
local aliasStemList -- { {key=, stems={...}, n=} } rebuilt lazily
local function buildAliasIndex()
    aliasIndex = {}
    aliasStemList = nil
    for key, list in pairs(TS.ALIASES) do
        for i = 1, #list do
            aliasIndex[TS.Fold(TS.Normalize(list[i]))] = key
        end
    end
end

local function buildStemList()
    aliasStemList = {}
    for alias, key in pairs(aliasIndex) do
        local at = TS.Tokens(alias)
        local stems, ok = {}, true
        for k = 1, #at do
            stems[k] = TS.Stem(at[k])
            if TS.Len(stems[k]) < 3 then ok = false end
        end
        if ok and #at > 0 then
            aliasStemList[#aliasStemList + 1] = { key = key, stems = stems, n = #at }
        end
    end
    -- deterministic order (pairs order differs between runs): longer aliases first, then by key
    table.sort(aliasStemList, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        local ja, jb = concat(a.stems, " "), concat(b.stems, " ")
        if ja ~= jb then return ja < jb end
        return a.key < b.key
    end)
end

--- Register additional aliases at runtime (used by TravelGraph for all place names).
function TS.AddAlias(key, alias)
    if not aliasIndex then buildAliasIndex() end
    local n = TS.Fold(TS.Normalize(alias))
    if n ~= "" and not aliasIndex[n] then
        aliasIndex[n] = key
        aliasStemList = nil
    end
end

--- Exact alias lookup of a whole normalized phrase.
function TS.AliasExact(phrase)
    if not aliasIndex then buildAliasIndex() end
    return aliasIndex[TS.Fold(phrase or "")]
end

--- Look for an alias in tokens: the longest contiguous exact sub-phrase first,
--- then a stemmed / typo-tolerant phrase. Returns key, matchedTokenCount, exactness(0..1).
function TS.FindAlias(tokens)
    if not aliasIndex then buildAliasIndex() end
    local n = #tokens
    if n == 0 then return nil end
    local f, s = {}, {}
    for i = 1, n do f[i] = TS.Fold(tokens[i]); s[i] = TS.Stem(f[i]) end
    for len = math.min(n, 5), 1, -1 do
        for i = 1, n - len + 1 do
            local parts = {}
            for k = i, i + len - 1 do parts[#parts + 1] = f[k] end
            local key = aliasIndex[concat(parts, " ")]
            if key then return key, len, 1 end
        end
    end
    if not aliasStemList then buildStemList() end
    for len = math.min(n, 5), 1, -1 do
        for i = 1, n - len + 1 do
            local okLen = true
            for k = i, i + len - 1 do
                if TS.Len(s[k]) < 3 then okLen = false end
            end
            if okLen then
                for a = 1, #aliasStemList do
                    local al = aliasStemList[a]
                    if al.n == len then
                        local match = true
                        for k = 1, len do
                            local qk, as = s[i + k - 1], al.stems[k]
                            if qk ~= as then
                                local qd, ad = TS.Dedup(qk), TS.Dedup(as)
                                if qd ~= ad then
                                    local ql, alen = TS.Len(qd), TS.Len(ad)
                                    local maxD = (ql >= 6 and alen >= 6) and 2 or 1
                                    local dist = (ql >= 5 and alen >= 5) and TS.Distance(qd, ad, maxD) or 99
                                    if dist > maxD or (dist == 2 and TS.Chars(qd)[1] ~= TS.Chars(ad)[1]) then
                                        match = false
                                        break
                                    end
                                end
                            end
                        end
                        if match then return al.key, len, 0.8 end
                    end
                end
            end
        end
    end
    return nil
end

return TS
