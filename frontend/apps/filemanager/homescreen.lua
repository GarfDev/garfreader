local BD = require("ui/bidi")
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local DocSettings = require("docsettings")
local DocumentRegistry = require("document/documentregistry")
local Event = require("ui/event")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconButton = require("ui/widget/iconbutton")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local ProgressWidget = require("ui/widget/progresswidget")
local ReadHistory = require("readhistory")
local RightContainer = require("ui/widget/container/rightcontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local _ = require("gettext")
local T = require("ffi/util").template

local Screen = Device.screen

local PARCHMENT_BG = Blitbuffer.ColorRGB32(250, 246, 235, 255)
local CARD_BG = Blitbuffer.ColorRGB32(255, 253, 247, 255)
local COVER_FALLBACK_BG = Blitbuffer.ColorRGB32(236, 230, 212, 255)
local TAUPE_BORDER = Blitbuffer.ColorRGB32(178, 171, 155, 255)
local OLIVE_ACCENT = Blitbuffer.ColorRGB32(91, 103, 57, 255)
local MUTED_TEXT = Blitbuffer.ColorRGB32(110, 104, 92, 255)
local CREAM_INK = Blitbuffer.ColorRGB32(250, 246, 235, 255)
local CREAM_MUTED = Blitbuffer.ColorRGB32(226, 220, 205, 255)

local BOOK_PALETTES = {
    { bg = Blitbuffer.ColorRGB32(91, 103, 57, 255),  spine = Blitbuffer.ColorRGB32(67, 77, 41, 255) },  -- Deep Olive
    { bg = Blitbuffer.ColorRGB32(156, 82, 59, 255),  spine = Blitbuffer.ColorRGB32(119, 59, 40, 255) }, -- Terracotta
    { bg = Blitbuffer.ColorRGB32(59, 77, 97, 255),   spine = Blitbuffer.ColorRGB32(42, 56, 71, 255) },  -- Slate Navy
    { bg = Blitbuffer.ColorRGB32(58, 99, 92, 255),   spine = Blitbuffer.ColorRGB32(41, 72, 66, 255) },  -- Forest Teal
    { bg = Blitbuffer.ColorRGB32(107, 69, 89, 255),  spine = Blitbuffer.ColorRGB32(78, 48, 64, 255) },  -- Plum
    { bg = Blitbuffer.ColorRGB32(140, 107, 50, 255), spine = Blitbuffer.ColorRGB32(104, 78, 34, 255) }, -- Warm Ochre
}

local function paletteForTitle(title)
    local sum = 0
    for i = 1, #(title or "") do
        sum = (sum * 31 + title:byte(i)) % 997
    end
    return BOOK_PALETTES[(sum % #BOOK_PALETTES) + 1]
end

local function buildEditorialCover(book, w, h, title_font_size)
    local pal = paletteForTitle(book.title)
    local spine_w = Screen:scaleBySize(7)
    local groove_w = Screen:scaleBySize(1)
    local body_w = w - spine_w - groove_w - 2 * Size.border.thin
    local pad = Screen:scaleBySize(8)
    local text_w = body_w - 2 * pad

    local spine = LineWidget:new{
        background = pal.spine,
        dimen = Geom:new{ w = spine_w, h = h - 2 * Size.border.thin },
    }
    local groove = LineWidget:new{
        background = CREAM_MUTED,
        dimen = Geom:new{ w = groove_w, h = h - 2 * Size.border.thin },
    }
    local cover_body = FrameContainer:new{
        width = body_w,
        height = h - 2 * Size.border.thin,
        background = pal.bg,
        bordersize = 0,
        padding = pad,
        margin = 0,
        VerticalGroup:new{
            align = "center",
            TextWidget:new{
                text = book.ext or "BOOK",
                face = Font:getFace("xx_smallinfofont", 10),
                fgcolor = CREAM_MUTED,
            },
            VerticalSpan:new{ width = Screen:scaleBySize(4) },
            LineWidget:new{
                background = CREAM_MUTED,
                dimen = Geom:new{ w = math.floor(text_w * 0.45), h = Size.line.thin },
            },
            VerticalSpan:new{ width = Screen:scaleBySize(8) },
            CenterContainer:new{
                dimen = Geom:new{ w = text_w, h = math.max(Screen:scaleBySize(36), h - Screen:scaleBySize(56)) },
                TextBoxWidget:new{
                    text = book.title,
                    face = Font:getFace("smallinfofontbold", title_font_size or 13),
                    width = text_w,
                    alignment = "center",
                    max_lines = 4,
                    fgcolor = CREAM_INK,
                    bgcolor = pal.bg,
                },
            },
        },
    }

    return FrameContainer:new{
        width = w,
        height = h,
        bordersize = Size.border.thin,
        color = pal.spine,
        background = pal.bg,
        radius = Screen:scaleBySize(6),
        padding = 0,
        margin = 0,
        HorizontalGroup:new{
            align = "top",
            spine,
            groove,
            cover_body,
        },
    }
end

local function cleanFilenameTitle(filepath)
    local _, filename = util.splitFilePathName(filepath)
    local name = filename:gsub("%.[^%.]+$", "")
    return name:gsub("[_%.]+", " ")
end

local function getFileExt(filepath)
    local ext = util.getFileNameSuffix(filepath)
    return ext and ext:upper() or "BOOK"
end

local BookCard = InputContainer:extend{
    width = 200,
    height = 220,
    book = nil,
    ui = nil,
    on_tap = nil,
    on_hold = nil,
}

function BookCard:init()
    self.dimen = Geom:new{ w = self.width, h = self.height }
    self.ges_events = {
        Tap = {
            GestureRange:new{ ges = "tap", range = self.dimen },
        },
        Hold = {
            GestureRange:new{ ges = "hold", range = self.dimen },
        },
    }

    local pad = Screen:scaleBySize(8)
    local inner_w = self.width - 2 * pad - 2 * Size.border.thin
    local cover_h = math.floor(self.height * 0.58)

    local cover_widget
    if self.book.cover_bb then
        local scale_factor = math.min(inner_w / self.book.cover_w, cover_h / self.book.cover_h)
        local img = ImageWidget:new{
            image = self.book.cover_bb,
            image_disposable = true,
            scale_factor = scale_factor,
        }
        cover_widget = CenterContainer:new{
            dimen = Geom:new{ w = inner_w, h = cover_h },
            FrameContainer:new{
                bordersize = Size.border.thin,
                color = TAUPE_BORDER,
                padding = 0,
                margin = 0,
                img,
            },
        }
    else
        local book_w = math.min(inner_w, math.floor(cover_h * 0.74))
        cover_widget = CenterContainer:new{
            dimen = Geom:new{ w = inner_w, h = cover_h },
            buildEditorialCover(self.book, book_w, cover_h, 12),
        }
    end

    local title_w = TextBoxWidget:new{
        text = self.book.title,
        face = Font:getFace("smallinfofontbold", 13),
        width = inner_w,
        max_lines = 2,
        fgcolor = Blitbuffer.COLOR_BLACK,
        bgcolor = CARD_BG,
    }

    local sub_text = ""
    if self.book.authors and self.book.authors ~= "" then
        sub_text = self.book.authors
    elseif self.book.percent and self.book.percent > 0 then
        sub_text = string.format("%d%%", math.floor(self.book.percent * 100 + 0.5))
    else
        sub_text = self.book.ext or ""
    end

    local sub_w = TextBoxWidget:new{
        text = sub_text,
        face = Font:getFace("xx_smallinfofont", 11),
        width = inner_w,
        max_lines = 1,
        fgcolor = MUTED_TEXT,
        bgcolor = CARD_BG,
    }

    local card_content = VerticalGroup:new{
        align = "left",
        cover_widget,
        VerticalSpan:new{ width = Screen:scaleBySize(6) },
        title_w,
        VerticalSpan:new{ width = Screen:scaleBySize(2) },
        sub_w,
    }
    if self.book.percent and self.book.percent > 0 then
        table.insert(card_content, VerticalSpan:new{ width = Screen:scaleBySize(4) })
        table.insert(card_content, ProgressWidget:new{
            width = inner_w,
            height = Screen:scaleBySize(4),
            percentage = self.book.percent,
            bgcolor = COVER_FALLBACK_BG,
            fillcolor = OLIVE_ACCENT,
            bordercolor = TAUPE_BORDER,
            bordersize = 0,
            radius = Screen:scaleBySize(2),
        })
    end

    self[1] = FrameContainer:new{
        width = self.width,
        height = self.height,
        background = CARD_BG,
        color = TAUPE_BORDER,
        bordersize = Size.border.thin,
        radius = Screen:scaleBySize(10),
        padding = pad,
        margin = 0,
        card_content,
    }
end

function BookCard:onTap()
    if self.on_tap then
        self.on_tap(self.book)
    end
    return true
end

function BookCard:onHold()
    if self.on_hold then
        self.on_hold(self.book)
    end
    return true
end

local HomeScreen = InputContainer:extend{
    name = "homescreen",
    ui = nil,
    root_path = nil,
    page = 1,
    per_page = 4,
    books = nil,
}

function HomeScreen:init()
    self.dimen = Screen:getSize()
    self.ges_events = {
        Swipe = {
            GestureRange:new{ ges = "swipe", range = self.dimen },
        },
    }
    self:refresh()
end

function HomeScreen:_resolveBookMeta(filepath)
    local title = cleanFilenameTitle(filepath)
    local authors = ""
    local cover_bb, cover_w, cover_h
    local percent

    if self.ui and self.ui.coverbrowser then
        local ok, info = pcall(function()
            local BookInfoManager = require("bookinfomanager")
            return BookInfoManager:getBookInfo(filepath, true)
        end)
        if ok and info then
            if info.title and info.title ~= "" then
                title = info.title
            end
            if info.authors and info.authors ~= "" then
                authors = info.authors
            end
            if info.has_cover and not info.ignore_cover and info.cover_bb then
                cover_bb = info.cover_bb
                cover_w = info.cover_w
                cover_h = info.cover_h
            end
        end
    end

    if DocSettings:hasSidecarFile(filepath) then
        local ds = DocSettings:open(filepath)
        if ds then
            percent = ds:readSetting("percent_finished")
            local props = ds:readSetting("doc_props")
            if props then
                if (not title or title == cleanFilenameTitle(filepath)) and props.title and props.title ~= "" then
                    title = props.title
                end
                if authors == "" and props.authors and props.authors ~= "" then
                    authors = props.authors
                end
            end
        end
    end

    return {
        file = filepath,
        title = title,
        authors = authors,
        cover_bb = cover_bb,
        cover_w = cover_w,
        cover_h = cover_h,
        percent = percent,
        ext = getFileExt(filepath),
    }
end

function HomeScreen:_scanBooks()
    local books = {}
    local seen = {}

    local function addBook(filepath)
        if not filepath or seen[filepath] then return end
        if lfs.attributes(filepath, "mode") ~= "file" then return end
        if not DocumentRegistry:hasProvider(filepath) then return end
        seen[filepath] = true
        table.insert(books, self:_resolveBookMeta(filepath))
    end

    -- Recent books first
    for _, item in ipairs(ReadHistory.hist or {}) do
        addBook(item.file)
    end

    -- Scan root_path recursively (up to depth 4, max 120 books)
    local function scanDir(dir, depth)
        if not dir or depth > 4 or #books >= 120 then return end
        local ok, iter, dir_obj = pcall(lfs.dir, dir)
        if not ok then return end
        local subdirs = {}
        local files = {}
        for entry in iter, dir_obj do
            if entry:sub(1, 1) ~= "." then
                local full = dir .. "/" .. entry
                local mode = lfs.attributes(full, "mode")
                if mode == "file" then
                    table.insert(files, full)
                elseif mode == "directory" then
                    table.insert(subdirs, full)
                end
            end
        end
        table.sort(files)
        for _, f in ipairs(files) do
            if #books >= 120 then break end
            addBook(f)
        end
        table.sort(subdirs)
        for _, d in ipairs(subdirs) do
            if #books >= 120 then break end
            scanDir(d, depth + 1)
        end
    end

    scanDir(self.root_path, 0)
    self.books = books
end

function HomeScreen:_buildHeader(w, h)
    local pad_h = Screen:scaleBySize(14)
    local icon_size = Screen:scaleBySize(28)
    local icon_pad = Screen:scaleBySize(6)

    local count = self.books and #self.books or 0
    local subtitle_text = count == 1 and _("1 book") or T(_("%1 books"), count)

    local title_group = VerticalGroup:new{
        align = "left",
        TextWidget:new{
            text = "GarfReader",
            face = Font:getFace("tfont", 22),
            fgcolor = Blitbuffer.COLOR_BLACK,
        },
        TextWidget:new{
            text = subtitle_text,
            face = Font:getFace("xx_smallinfofont", 13),
            fgcolor = OLIVE_ACCENT,
        },
    }

    local actions = HorizontalGroup:new{
        align = "center",
        IconButton:new{
            icon = "appbar.filebrowser",
            width = icon_size,
            height = icon_size,
            padding = icon_pad,
            callback = function()
                if self.ui and self.ui.showFolderBrowser then
                    self.ui:showFolderBrowser()
                end
            end,
        },
        HorizontalSpan:new{ width = Screen:scaleBySize(4) },
        IconButton:new{
            icon = "wifi",
            width = icon_size,
            height = icon_size,
            padding = icon_pad,
            callback = function()
                UIManager:broadcastEvent(Event:new("DiscoverCalibre"))
            end,
        },
        HorizontalSpan:new{ width = Screen:scaleBySize(4) },
        IconButton:new{
            icon = "appbar.chess",
            width = icon_size,
            height = icon_size,
            padding = icon_pad,
            callback = function()
                if self.ui and self.ui.ink_knight and self.ui.menu and self.ui.menu.menu_items and self.ui.menu.menu_items.ink_knight then
                    self.ui.menu.menu_items.ink_knight.callback()
                elseif self.ui and self.ui.menu then
                    self.ui.menu:onShowMenu()
                end
            end,
        },
        HorizontalSpan:new{ width = Screen:scaleBySize(4) },
        IconButton:new{
            icon = "appbar.menu",
            width = icon_size,
            height = icon_size,
            padding = icon_pad,
            callback = function()
                if self.ui and self.ui.menu then
                    self.ui.menu:onShowMenu()
                end
            end,
        },
    }

    local row_w = w - 2 * pad_h
    local actions_w = actions:getSize().w
    local left_w = row_w - actions_w

    return FrameContainer:new{
        width = w,
        height = h,
        padding_left = pad_h,
        padding_right = pad_h,
        padding_top = Screen:scaleBySize(8),
        padding_bottom = Screen:scaleBySize(6),
        bordersize = 0,
        background = PARCHMENT_BG,
        VerticalGroup:new{
            HorizontalGroup:new{
                align = "center",
                LeftContainer:new{
                    dimen = Geom:new{ w = left_w, h = h - Screen:scaleBySize(18) },
                    title_group,
                },
                RightContainer:new{
                    dimen = Geom:new{ w = actions_w, h = h - Screen:scaleBySize(18) },
                    actions,
                },
            },
            VerticalSpan:new{ width = Screen:scaleBySize(6) },
            LineWidget:new{
                background = TAUPE_BORDER,
                dimen = Geom:new{ w = row_w, h = Size.line.thin },
            },
        },
    }
end

function HomeScreen:_buildHeroBanner(w, h)
    local pad_h = Screen:scaleBySize(14)
    local card_w = w - 2 * pad_h
    local hero = self.books and self.books[1]

    if not hero then
        return CenterContainer:new{
            dimen = Geom:new{ w = w, h = h },
            FrameContainer:new{
                width = card_w,
                height = h - Screen:scaleBySize(12),
                background = CARD_BG,
                color = TAUPE_BORDER,
                bordersize = Size.border.thin,
                radius = Screen:scaleBySize(12),
                padding = Screen:scaleBySize(16),
                CenterContainer:new{
                    dimen = Geom:new{ w = card_w - Screen:scaleBySize(32), h = h - Screen:scaleBySize(44) },
                    VerticalGroup:new{
                        align = "center",
                        TextWidget:new{
                            text = _("Your library is empty"),
                            face = Font:getFace("tfont", 18),
                            fgcolor = Blitbuffer.COLOR_BLACK,
                        },
                        VerticalSpan:new{ width = Screen:scaleBySize(8) },
                        TextBoxWidget:new{
                            text = _("Find and download ebooks from a Calibre server on your Wi-Fi network."),
                            face = Font:getFace("smallinfofont", 14),
                            width = card_w - Screen:scaleBySize(48),
                            alignment = "center",
                            fgcolor = MUTED_TEXT,
                        },
                        VerticalSpan:new{ width = Screen:scaleBySize(14) },
                        Button:new{
                            text = _("Find calibre on this network"),
                            background = OLIVE_ACCENT,
                            fgcolor = Blitbuffer.COLOR_WHITE,
                            radius = Screen:scaleBySize(18),
                            padding_h = Screen:scaleBySize(18),
                            padding_v = Screen:scaleBySize(10),
                            callback = function()
                                UIManager:broadcastEvent(Event:new("DiscoverCalibre"))
                            end,
                        },
                    },
                },
            },
        }
    end

    local card_pad = Screen:scaleBySize(12)
    local cover_w = Screen:scaleBySize(92)
    local cover_h = h - Screen:scaleBySize(36)
    local cover_widget

    if hero.cover_bb then
        local scale_factor = math.min(cover_w / hero.cover_w, cover_h / hero.cover_h)
        local img = ImageWidget:new{
            image = hero.cover_bb,
            image_disposable = true,
            scale_factor = scale_factor,
        }
        cover_widget = CenterContainer:new{
            dimen = Geom:new{ w = cover_w, h = cover_h },
            FrameContainer:new{
                bordersize = Size.border.thin,
                color = TAUPE_BORDER,
                padding = 0,
                margin = 0,
                img,
            },
        }
    else
        cover_widget = buildEditorialCover(hero, cover_w, cover_h, 12)
    end

    local info_w = card_w - 2 * card_pad - cover_w - Screen:scaleBySize(14)
    local pct = hero.percent and math.floor(hero.percent * 100 + 0.5) or 0

    local progress_row = HorizontalGroup:new{
        align = "center",
        ProgressWidget:new{
            width = math.max(Screen:scaleBySize(80), info_w - Screen:scaleBySize(48)),
            height = Screen:scaleBySize(7),
            percentage = hero.percent or 0,
            bgcolor = COVER_FALLBACK_BG,
            fillcolor = OLIVE_ACCENT,
            bordercolor = TAUPE_BORDER,
            bordersize = Size.border.thin,
            radius = Screen:scaleBySize(3),
        },
        HorizontalSpan:new{ width = Screen:scaleBySize(8) },
        TextWidget:new{
            text = string.format("%d%%", pct),
            face = Font:getFace("xx_smallinfofont", 12),
            fgcolor = MUTED_TEXT,
        },
    }

    local read_btn = FrameContainer:new{
        background = OLIVE_ACCENT,
        bordersize = 0,
        radius = Screen:scaleBySize(16),
        padding_left = Screen:scaleBySize(16),
        padding_right = Screen:scaleBySize(16),
        padding_top = Screen:scaleBySize(7),
        padding_bottom = Screen:scaleBySize(7),
        TextWidget:new{
            text = pct > 0 and _("Continue reading") or _("Read now"),
            face = Font:getFace("smallinfofontbold", 14),
            fgcolor = CREAM_INK,
        },
    }

    local info_group = VerticalGroup:new{
        align = "left",
        TextWidget:new{
            text = _("CONTINUE READING"),
            face = Font:getFace("xx_smallinfofont", 11),
            fgcolor = OLIVE_ACCENT,
        },
        VerticalSpan:new{ width = Screen:scaleBySize(4) },
        TextBoxWidget:new{
            text = hero.title,
            face = Font:getFace("tfont", 17),
            width = info_w,
            max_lines = 2,
            fgcolor = Blitbuffer.COLOR_BLACK,
            bgcolor = CARD_BG,
        },
        VerticalSpan:new{ width = Screen:scaleBySize(3) },
        TextBoxWidget:new{
            text = (hero.authors and hero.authors ~= "") and hero.authors or (hero.ext or ""),
            face = Font:getFace("xx_smallinfofont", 12),
            width = info_w,
            max_lines = 1,
            fgcolor = MUTED_TEXT,
            bgcolor = CARD_BG,
        },
        VerticalSpan:new{ width = Screen:scaleBySize(8) },
        progress_row,
        VerticalSpan:new{ width = Screen:scaleBySize(10) },
        read_btn,
    }

    local hero_card = InputContainer:new{
        dimen = Geom:new{ w = card_w, h = h - Screen:scaleBySize(10) },
        FrameContainer:new{
            width = card_w,
            height = h - Screen:scaleBySize(10),
            background = CARD_BG,
            color = TAUPE_BORDER,
            bordersize = Size.border.thin,
            radius = Screen:scaleBySize(12),
            padding = card_pad,
            HorizontalGroup:new{
                align = "center",
                cover_widget,
                HorizontalSpan:new{ width = Screen:scaleBySize(12) },
                info_group,
            },
        },
    }
    hero_card.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = hero_card.dimen } },
    }
    hero_card.onTap = function()
        filemanagerutil.openFile(self.ui, hero.file)
        return true
    end

    return CenterContainer:new{
        dimen = Geom:new{ w = w, h = h },
        hero_card,
    }
end

function HomeScreen:refresh()
    self:_scanBooks()
    self:buildUI()
end

function HomeScreen:buildUI()
    local w, h = self.dimen.w, self.dimen.h
    local header_h = Screen:scaleBySize(64)
    local hero_h = Screen:scaleBySize(184)
    local footer_h = Screen:scaleBySize(44)
    local section_label_h = Screen:scaleBySize(28)
    local grid_h = math.max(Screen:scaleBySize(180), h - header_h - hero_h - footer_h - section_label_h)

    local shelf_books = {}
    for i = 2, #(self.books or {}) do
        table.insert(shelf_books, self.books[i])
    end
    -- If only 1 book exists, also show it or leave shelf clean
    local total_pages = math.max(1, math.ceil(#shelf_books / self.per_page))
    if self.page > total_pages then self.page = total_pages end
    if self.page < 1 then self.page = 1 end

    local pad_h = Screen:scaleBySize(14)
    local gap = Screen:scaleBySize(10)
    local card_w = math.floor((w - 2 * pad_h - gap) / 2)
    local card_h = math.floor((grid_h - gap) / 2)

    local rows = VerticalGroup:new{ align = "center" }
    local start_idx = (self.page - 1) * self.per_page + 1

    for r = 0, 1 do
        local row_group = HorizontalGroup:new{ align = "top" }
        for c = 0, 1 do
            local idx = start_idx + r * 2 + c
            local book = shelf_books[idx]
            if book then
                local card = BookCard:new{
                    width = card_w,
                    height = card_h,
                    book = book,
                    ui = self.ui,
                    on_tap = function(b)
                        filemanagerutil.openFile(self.ui, b.file)
                    end,
                    on_hold = function(b)
                        if self.ui and self.ui.file_chooser and self.ui.file_chooser.showFileDialog then
                            self.ui.file_chooser:showFileDialog({
                                path = b.file,
                                is_file = true,
                            })
                        end
                    end,
                }
                table.insert(row_group, card)
            else
                table.insert(row_group, HorizontalSpan:new{ width = card_w })
            end
            if c == 0 then
                table.insert(row_group, HorizontalSpan:new{ width = gap })
            end
        end
        table.insert(rows, row_group)
        if r == 0 then
            table.insert(rows, VerticalSpan:new{ width = gap })
        end
    end

    local section_header = FrameContainer:new{
        width = w,
        height = section_label_h,
        padding_left = pad_h,
        padding_right = pad_h,
        padding_top = Screen:scaleBySize(4),
        padding_bottom = 0,
        bordersize = 0,
        background = PARCHMENT_BG,
        LeftContainer:new{
            dimen = Geom:new{ w = w - 2 * pad_h, h = section_label_h - Screen:scaleBySize(4) },
            TextWidget:new{
                text = _("LIBRARY"),
                face = Font:getFace("xx_smallinfofont", 11),
                fgcolor = OLIVE_ACCENT,
            },
        },
    }

    local footer = CenterContainer:new{
        dimen = Geom:new{ w = w, h = footer_h },
        HorizontalGroup:new{
            align = "center",
            Button:new{
                text = "<",
                enabled = self.page > 1,
                bordersize = 0,
                default_background = PARCHMENT_BG,
                callback = function()
                    if self.page > 1 then
                        self.page = self.page - 1
                        self:buildUI()
                        UIManager:setDirty(self, "ui")
                    end
                end,
            },
            HorizontalSpan:new{ width = Screen:scaleBySize(16) },
            TextWidget:new{
                text = T(_("Page %1 of %2"), self.page, total_pages),
                face = Font:getFace("xx_smallinfofont", 13),
                fgcolor = MUTED_TEXT,
            },
            HorizontalSpan:new{ width = Screen:scaleBySize(16) },
            Button:new{
                text = ">",
                enabled = self.page < total_pages,
                bordersize = 0,
                default_background = PARCHMENT_BG,
                callback = function()
                    if self.page < total_pages then
                        self.page = self.page + 1
                        self:buildUI()
                        UIManager:setDirty(self, "ui")
                    end
                end,
            },
        },
    }

    self[1] = FrameContainer:new{
        width = w,
        height = h,
        padding = 0,
        margin = 0,
        bordersize = 0,
        background = PARCHMENT_BG,
        VerticalGroup:new{
            align = "center",
            self:_buildHeader(w, header_h),
            self:_buildHeroBanner(w, hero_h),
            section_header,
            CenterContainer:new{
                dimen = Geom:new{ w = w, h = grid_h },
                rows,
            },
            footer,
        },
    }
end

function HomeScreen:onSwipe(arg, ges)
    local direction = BD.flipDirectionIfMirroredUILayout(ges.direction)
    local shelf_count = math.max(0, #(self.books or {}) - 1)
    local total_pages = math.max(1, math.ceil(shelf_count / self.per_page))
    if direction == "west" and self.page < total_pages then
        self.page = self.page + 1
        self:buildUI()
        UIManager:setDirty(self, "ui")
        return true
    elseif direction == "east" and self.page > 1 then
        self.page = self.page - 1
        self:buildUI()
        UIManager:setDirty(self, "ui")
        return true
    end
    return false
end

return HomeScreen
