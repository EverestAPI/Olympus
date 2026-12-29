local log = require("logger")("main")

local debugging
local debuggingSharp
local lldb
local profile

local uiu
local utils
local threader
local native
local scener
local blurrer
local alert
local notify
local config
local themer
local sharp
local fs

local logChannel
local logFile

local ui
local uie
local megacanvas

local debugLabel
local debugDetailed = false
local logWindow
local logList

local overlay

local focusStatus = 0
local canvasWidth = 0
local canvasHeight = 0
local canvas

local uiScale = 1
local vw = 0
local vh = 0
local getWidthOrig
local getHeightOrig
local getMousePosOrig

local lang = require("lang")

local drawstats = {}

local function logDump()
    local contentWritten = false
    while true do
        local logLine = logChannel:pop()
        if not logLine then
            break
        end
        if logFile then
            logFile:write(logLine, "\n")
            contentWritten = true
        end
        if logList and not lldb then
            if logList.children[100] then
                table.remove(logList.children, 1)
            end
            logList:addChild(uie.label(logLine))
        end
    end
    if contentWritten then
        logFile:flush()
    end
end

local function askExit()
    alert({
        body = lang.get("do_you_want_to_close_olympus"),
        buttons = {
            {
                lang.get("yes"),
                function()
                    love.event.quit()
                end,
            },
            { lang.get("no") },
        },
    })
end

local function back()
    if #alert.root.children > 0 then
        alert.root.children[#alert.root.children]:close(false)
    elseif not scener.locked then
        if #scener.stack > 0 then
            scener.pop()
        else
            askExit()
            -- love.event.quit()
        end
    end
end

-- Needed to avoid running the same frame twice on resize
-- and to avoid Löve2D's default sleep throttle.
local _love_timer = love.timer
local _love_graphics = love.graphics
local _love_run = love.run
local _love_runStep
function love.run()
    local orig = _love_run()

    local function step()
        love.timer = _love_timer
        love.graphics = _love_graphics
        local rv = orig()
        love.timer = _love_timer
        love.graphics = _love_graphics
        return rv
    end

    _love_runStep = step
    return step
end

local _love_errhand = love.errhand
function love.errhand(...)
    _love_runStep = nil
    logList = nil
    log.error("FATAL ERROR", ...)
    logDump()

    if logFile then
        logFile:close()
        logFile = nil
    end

    if sharp then
        sharp.stop()
    end

    if fs then
        pcall(function()
            local fromdir = fs.getStorageDir()
            local todir = fs.joinpath(fromdir, "error " .. os.date("%Y-%m-%d %H-%M-%S"))

            local function copy(name)
                local from = fs.joinpath(fromdir, name)
                local to = fs.joinpath(todir, name)
                fs.mkdir(fs.dirname(to))

                from = io.open(from, "rb")
                local data = from:read("*a")
                from:close()

                to = io.open(to, "wb")
                to:write(data)
                to:close()
            end

            copy("log.txt")
            copy("log-sharp.txt")
        end)
    end

    return _love_errhand(...)
end

function makeFontWithFallbacks(withRenogare, size)
    local fonts
    -- you don't just "ship a font that has Chinese, Japanese and Korean (CJK) characters in it",
    -- because as it turns out, some characters have the same code point but are different.
    -- Unicode heck yeah!
    local fonts = lang.getCJKFontPriority()

    table.insert(fonts, 1, "data/fonts/Poppins-Regular.ttf")
    table.insert(fonts, 2, "data/fonts/NotoSans-Regular.ttf")

    if withRenogare then
        local renogareFont = config and config.language == "ko" and "data/fonts/Renogare_KR.ttf"
            or "data/fonts/Renogare-Regular.otf"
        table.insert(fonts, 1, renogareFont)
    end

    log.debug("Making font with size", size, "and fallback order", utils.toJSON(fonts, { indent = false }))

    for i = #fonts, 1, -1 do
        if love.filesystem.getInfo(fonts[i], "file") then
            fonts[i] = love.graphics.newFont(fonts[i], size)
        else
            table.remove(fonts, i)
        end
    end
    local font = fonts[1]
    font:setFallbacks(table.unpack(fonts, 2))
    return font
end

function love.load(args)
    utils = require("utils")
    log.debug("This is Olympus.Lua version", utils.trim(utils.load("version.txt") or "?"))

    love.window.setDisplaySleepEnabled(true)

    local userOS = love.system.getOS()

    local protocolArg

    for i = 1, #args do
        local arg = args[i]

        if arg == "--debug" then
            debugging = true
            if os.getenv("LOCAL_LUA_DEBUGGER_VSCODE") == "1" and not lldb then
                lldb = require("lldebugger")
                if os.getenv("OLYMPUS_DEBUG") ~= "1" then
                    lldb.start()
                    local ffi = require("ffix")
                end
            end
        elseif arg == "--debug-sharp" then
            debuggingSharp = true
        elseif arg == "--profile" then
            profile = profile or require("profile")
        elseif arg == "--repl" then
            debug.debug()
            love.event.quit()
        else
            arg = arg:match("^[Ee]verest:(.*)")
            if arg then
                -- love.window.showMessageBox("Olympus Debug", "huh, neat.\n" .. require("fs").getcwd() .. "\n" .. protocol)
                protocolArg = arg
            end
        end
    end

    threader = require("threader")

    fs = require("fs")

    sharp = require("sharp")
    local sharpStatus, sharpError = pcall(sharp.init, debugging or debuggingSharp, debuggingSharp)
    if not sharpStatus then
        love.window.showMessageBox(
            lang.get("olympus_sharp_startup_error"),
            lang.get("failed_loading_olympus_sharp") .. tostring(sharpError),
            "error"
        )
    else
        threader.routine(function()
            sharp.getModIdToNameMap(fs.joinpath(fs.getStorageDir(), "cached-mod-ids-to-names.json"), config.apiMirror)
        end)
        threader.routine(function()
            sharp.getModIdToCategoryMap(
                fs.joinpath(fs.getStorageDir(), "cached-mod-ids-to-categories.json"),
                config.apiMirror
            )
        end)
        threader.routine(function()
            sharp.getModIdToDescriptionMap(
                fs.joinpath(fs.getStorageDir(), "cached-mod-ids-to-descriptions.json"),
                config.apiMirror
            )
        end)
    end

    log.info("Connection with Olympus.Sharp is " .. sharp.echo("OK!"):result())

    config = require("config")
    config.load()

    lang.updateSharp()

    logChannel = love.thread.getChannel("olympusLog")
    logFile = io.open(fs.joinpath(fs.getStorageDir(false), "log.txt"), "w+")

    love.version = { love.getVersion() }
    love.versionStr = table.concat(love.version, ".")
    log.debug("love2d version", love.versionStr)

    require("spiker")(os.getenv("OLYMPUS_SPIKER") == "1")

    native = require("native")

    if native then
        love.versionSDL = native.getSDLVersion()
        love.versionSDLStr = table.concat(love.versionSDL, ".")
        log.debug("SDL2 version", love.versionSDLStr)
    end

    ui = require("ui")
    uie = require("ui.elements")
    uiu = require("ui.utils")
    megacanvas = require("ui.megacanvas")
    require("elements")

    love.graphics.setFont(makeFontWithFallbacks(false, 14))
    ui.fontDebug = love.graphics.newFont("data/fonts/Perfect DOS VGA 437.ttf", 8)
    ui.fontMono = love.graphics.newFont("data/fonts/Perfect DOS VGA 437.ttf", 16)
    ui.fontBig = makeFontWithFallbacks(true, 28)
    ui.fontMedium = makeFontWithFallbacks(true, 21)

    overlay = uiu.image("overlay")

    scener = require("scener")
    blurrer = require("blurrer")
    alert = require("alert")
    notify = require("notify")
    themer = require("themer")

    themer.apply(
        (config.theme == "default" or not config.theme) and themer.default
            or utils.loadJSON("data/themes/" .. config.theme .. ".json")
    )

    local root = uie.column({
        require("background")(),

        config.csd and uie.titlebar(uie.image("titlebar"), true)
            :with({
                style = {
                    focusedBG = { 0.4, 0.4, 0.4, 0.05 },
                    unfocusedBG = { 0.2, 0.2, 0.2, 0.1 },
                },
                onDrag = uiu.nop,
                root = true,
            })
            :with(function(bar)
                bar._close:with({
                    cb = love.event.quit,
                    height = 7,
                })
            end)
            :as("titlebar"),

        uie.group({
            uie.label(utils.load("version.txt") or "?")
                :with({
                    style = {
                        color = { 1, 1, 1, 0.2 },
                    },
                    y = -24,
                })
                :with(uiu.rightbound(4)),

            uie.group({

                -- Filled dynamically.
            })
                :with(uiu.fill)
                :with(blurrer(function()
                    return alert.count > 0
                end))
                :as("wrapper"),

            uie.group({})
                :with({
                    clip = false,
                    cacheable = false,
                })
                :with(uiu.fill)
                :as("alertroot"),

            uie.group({})
                :with({
                    clip = false,
                    cacheable = false,
                })
                :with(uiu.fill)
                :as("notifyroot"),

            uie.window(
                "debug",
                uie.label("", ui.fontMono)
                    :with({
                        style = {
                            color = { 0.9, 0.9, 0.9, 1 },
                        },

                        interactive = 1,
                        cacheable = false,

                        onPress = function(self, ...)
                            self.parent.titlebar:onPress(...)
                        end,

                        onRelease = function(self, ...)
                            self.parent.titlebar:onRelease(...)
                        end,

                        onDrag = function(self, ...)
                            self.parent.titlebar:onDrag(...)
                        end,
                    })
                    :as("debug")
            )
                :with({
                    style = {
                        bg = { 0.02, 0.02, 0.02, 0.96 },
                        padding = 8,
                    },
                    visible = profile ~= nil,
                    interactive = profile ~= nil and 1 or -1,
                    cacheable = false,
                    clip = false,
                })
                :with(function(el)
                    table.remove(el.children, 1).parent = el
                end),

            uie.window(
                "log",
                uie.column({

                    uie.scrollbox(uie.column({})
                        :with({
                            clip = false,
                            cacheable = false,

                            locked = true,

                            interactive = 2,

                            onPress = function(self, ...)
                                logWindow.titlebar:onPress(...)
                            end,

                            onRelease = function(self, ...)
                                logWindow.titlebar:onRelease(...)
                            end,

                            onDrag = function(self, ...)
                                logWindow.titlebar:onDrag(...)
                            end,
                        })
                        :hook({
                            layoutLateLazy = function(orig, self)
                                self:layoutLate()
                            end,

                            layoutLate = function(orig, self)
                                orig(self)
                                if self.locked then
                                    self.y = self.parent.height - self.height
                                end
                            end,
                        })
                        :as("log"))
                        :with(uiu.fillWidth)
                        :with(uiu.fillHeight(true)),

                    uie.row({
                        uie.button("Unlock scroll", function(self)
                            logList.locked = not logList.locked
                            self.label.text = logList.locked and "Unlock scroll" or "Lock scroll"
                            self.parent:reflowDown()
                        end),

                        uie.button("Open folder", function()
                            utils.openFile(fs.getStorageDir())
                        end),

                        uie.button("Clear", function()
                            logList.children = {}
                            logList:reflow()
                        end):with(uiu.fillWidth(true)),
                    })
                        :with({
                            clip = false,
                        })
                        :with(uiu.fillWidth)
                        :with(uiu.bottombound),
                }):with(uiu.fill)
            )
                :with({
                    style = {
                        bg = { 0.02, 0.02, 0.02, 0.96 },
                        padding = 8,
                    },
                    width = 800,
                    height = 500,
                    visible = false,
                    interactive = -1,
                })
                :with(function(el)
                    table.remove(el.children, 1).parent = el
                end)
                :as("logWindow"),

            require("tooltip").getTooltipWindow(),
        })
            :with({
                style = {
                    spacing = 0,
                },
                clip = false,
                cacheable = false,
            })
            :with(uiu.fillWidth)
            :with(uiu.fillHeight(true))
            :with(uiu.at(0, 29))
            :as("main"),

        uie.topbar({}):as("pathbar"),
    }):with({
        style = {
            spacing = 0,
        },
        clip = false,
        cacheable = false,
    })

    debugLabel = root:findChild("debug")
    logWindow = root:findChild("logWindow")
    logList = logWindow:findChild("log")

    ui.init(root, false)

    -- UI Scale: scale the whole UI within a fixed-size window via virtual-resolution rendering.
    do
        uiScale = tonumber(config.uiScale) or 1
        if uiScale <= 0 then
            uiScale = 1
        end

        getWidthOrig = love.graphics.getWidth
        getHeightOrig = love.graphics.getHeight
        getMousePosOrig = love.mouse.getPosition

        local function applyVirtual()
            if vw <= 0 or vh <= 0 then
                vw = math.max(1, math.floor(getWidthOrig() / uiScale))
                vh = math.max(1, math.floor(getHeightOrig() / uiScale))
            end
            ui._realWidth = getWidthOrig()
            ui._realHeight = getHeightOrig()
            love.graphics.getWidth = function()
                return vw
            end
            love.graphics.getHeight = function()
                return vh
            end
            love.mouse.getPosition = function()
                local x, y = getMousePosOrig()
                return x / uiScale, y / uiScale
            end
        end

        local function restoreReal()
            love.graphics.getWidth = getWidthOrig
            love.graphics.getHeight = getHeightOrig
            love.mouse.getPosition = getMousePosOrig
        end

        -- Input hooks pass raw window coords to the toolkit; translate to virtual space.
        local mousepressedOrig = ui.mousepressed
        ui.mousepressed = function(x, y, ...)
            return mousepressedOrig(x / uiScale, y / uiScale, ...)
        end
        local mousereleasedOrig = ui.mousereleased
        ui.mousereleased = function(x, y, ...)
            return mousereleasedOrig(x / uiScale, y / uiScale, ...)
        end

        ui._applyVirtual = applyVirtual
        ui._restoreReal = restoreReal
        ui._uiScale = uiScale
        ui._realWidth = getWidthOrig()
        ui._realHeight = getHeightOrig()
    end

    ui.hookLove(false, true)

    if native then
        native.setEventFilter(function(userdata, event)
            -- print(string.format("sdl event 0x%x", event[0].type))

            --[==[
            local caller = debug.getinfo(2, "Sn")
            local co = coroutine.running()
            if co ~= nil or caller.source ~= "=[C]" or caller.name ~= "pump" then
                print("SDL_EventFilter ran outside of event pump!")
                print("userdata:", tostring(userdata))
                print("event:", tostring(event))
                print("coroutine:", co)
                print(debug.traceback())
                return 1
            end
            ]==]

            -- Shamelessly based off of how FNA force-repaints the window on resize.
            if
                userOS == "Windows"
                and threader.unsafe == 0
                and _love_runStep
                and event[0].type == 0x200
                and event[0].window.event == 3
            then -- SDL_WINDOWEVENT and SDL_WINDOWEVENT_EXPOSED
                pcall(_love_runStep)
                love.graphics = nil -- Don't redraw, we've already redrawn.
                return 0
            end

            return 1
        end)

        local titlebar = root:findChild("titlebar")
        if titlebar then
            local close = root:findChild("close")
            native.setWindowHitTest(function(win, area)
                local border = 8
                local corner = 12

                local x = area.x
                local y = area.y

                if close:contains(x, y) then
                    return 0
                end

                local w, h, flags = love.window.getMode()

                if flags.resizable then
                    if y < border then
                        if x < border then
                            return 2
                        end
                        if w - corner <= x then
                            return 4
                        end
                        return 3
                    end

                    if h - border <= y then
                        if x < border then
                            return 8
                        end
                        if w - corner < x then
                            return 6
                        end
                        return 7
                    end

                    if x < border then
                        return 9
                    end

                    if w - border <= x then
                        return 5
                    end
                end

                if y < titlebar.height then
                    return 1
                end

                return 0
            end)

            native.prepareWindow()
        end
    end

    local pathbar = root:findChild("pathbar")
    local wrapper = root:findChild("wrapper")

    function scener.onChangeLock(locked)
        pathbar:reflow()
        for i = 1, #pathbar.children do
            pathbar.children[i].enabled = not locked
        end
        love.window.setDisplaySleepEnabled(not locked)
    end

    function scener.onChange(prev, next)
        wrapper.children = {
            next.root
                :with({
                    style = {
                        bg = {},
                        padding = next.root._fullroot and 0 or 16,
                    },

                    cacheable = false,
                    clip = false,
                })
                :with(uiu.fill),
        }

        wrapper:reflow()

        local items = {

            {
                uie.icon("back"):with({ scale = 21 / 256 }),
                function()
                    if #scener.stack > 0 then
                        scener.pop()
                    else
                        askExit()
                    end
                end,
            },
        }

        for i = 1, #scener.stack do
            items[i + 1] = {
                scener.stack[i].name,
                function()
                    scener.pop(#scener.stack - i + 1)
                end,
            }
        end

        items[#scener.stack + 2] = { next.name }

        pathbar.children = uiu.map(items, uie.menuItem.map)

        -- The download queue indicator only joins the top bar while there is
        -- something to download or to look at.
        local indicator = require("downloadqueueui").makeIndicator(pathbar)
        if indicator then
            pathbar.children[#pathbar.children + 1] = indicator
        end

        for i = 1, #pathbar.children do
            pathbar.children[i].enabled = not scener.locked
        end

        pathbar:reflow()

        ui.root:recollect()
    end

    alert.init(root:findChild("alertroot"))
    notify.init(root:findChild("notifyroot"))
    require("downloadqueueui").init(root:findChild("main"))

    scener.set("mainmenu")
    require("modinstaller").register()

    require("dragndrop")

    if protocolArg then
        require("updater").check(not require("protocol")(protocolArg, config.closeAfterOneClickInstall == "enabled"))
    else
        require("updater").check(true)
    end

    if
        userOS == "OS X"
        and love.versionSDL
        and love.versionSDL.major == 2
        and love.versionSDL.minor == 0
        and love.versionSDL.patch < 12
    then
        alert({
            body = lang.get("the_olympus_app_is_out_of_date_sometimes"),
            buttons = {
                {
                    lang.get("open_everest_website"),
                    function(container)
                        container:close(lang.get("ok"))
                        scener.set("installer")
                        utils.openURL("https://everestapi.github.io/"):calls(function()
                            threader.routine(function()
                                threader.sleep(1)
                                love.event.quit()
                            end)
                        end)
                    end,
                },
            },
        })
    end

    local suppressOutputPath = fs.joinpath(fs.getcwd(), "suppress-output")
    if userOS ~= "Windows" and not fs.isFile(suppressOutputPath) then
        log.warning("Output suppresser file missing!", suppressOutputPath)
        alert({
            body = lang.get("olympus_is_not_completely_up_to_date_you"),
            buttons = {
                {
                    lang.get("open_everest_website"),
                    function(container)
                        container:close(lang.get("ok"))
                        utils.openURL("https://everestapi.github.io/#olympus")
                    end,
                },
                { lang.get("close") },
            },
        })
    end

    config.save()
end

love.frame = 0
love.time = 0
function love.update(dt)
    if not love.graphics then
        return
    end

    logDump()

    love.frame = love.frame + 1
    love.time = love.time + dt

    if love.frame > 1 then
        if profile then
            profile.frame = (profile.frame or 0) + 1
            if profile.frame % 500 == 0 then
                debugLabel.text = "FPS: " .. love.timer.getFPS() .. profile.report(20)
                profile.reset()
            end

            profile.start()
        elseif debugLabel.parent.visible then
            if debugDetailed then
                local text1 = "FPS: "
                    .. love.timer.getFPS()
                    .. (canvas and " throttled" or "")
                    .. "\n"
                    .. "hovering: "
                    .. tostring(ui.hovering)
                    .. "\n"
                    .. "dragging: "
                    .. tostring(ui.dragging)
                    .. "\n"
                    .. "focusing: "
                    .. tostring(ui.focusing)
                    .. "\n"
                    .. "debug: "
                    .. tostring(lldb ~= nil)
                    .. "\n"
                    .. "debugDraw: "
                    .. tostring(ui.debug.draw)
                    .. "\n"
                    -- "mouseing: " .. mouseX .. ", " .. mouseY .. ": " .. tostring(mouseState) ..
                    .. "cachecanvases: "
                    .. tostring(ui.stats.canvases)
                    .. "\n"
                    .. "draws: "
                    .. tostring(ui.stats.draws)
                    .. "\n"
                    .. "layouts: "
                    .. tostring(ui.stats.layouts)
                    .. "\n"
                    .. "\n"
                    .. "layersMax: "
                    .. tostring(megacanvas.layersMax)
                    .. "\n"
                    .. "atlases: "
                    .. table.concat(
                        uiu.map(megacanvas.atlases, function(a)
                            return a.layersAllocated
                        end),
                        ", "
                    )
                    .. "\n"
                    .. "quads: "
                    .. tostring(megacanvas.quadsAlive)
                    .. " / "
                    .. tostring(#megacanvas.quads)
                    .. "\n"
                    .. "pooled: "
                    .. tostring(megacanvas.poolAlive)
                    .. " / "
                    .. tostring(#megacanvas.pool)
                    .. " + "
                    .. tostring(megacanvas.poolNew)
                    .. " / "
                    .. tostring(megacanvas.poolUsed)
                    .. "\n"
                    .. "marked: "
                    .. tostring(#megacanvas.marked)
                    .. "\n"
                    .. "\n"
                debugLabel.text = text1
                    .. "texturememory: "
                    .. string.format("%.2f", (drawstats.texturememory or 0) / 1024 / 1024)
                    .. " MB\n"
                    .. "drawcalls: "
                    .. tostring(drawstats.drawcalls)
                    .. "\n"
                    .. "drawcallsbatched: "
                    .. tostring(drawstats.drawcallsbatched)
                    .. "\n"
                    .. "canvases: "
                    .. tostring(drawstats.canvases)
                    .. "\n"
                    .. "canvasswitches: "
                    .. tostring(drawstats.canvasswitches)
                    .. "\n"
                    .. "shaderswitches: "
                    .. tostring(drawstats.shaderswitches)
                    .. "\n"
                    .. "\n"
                    -- "storageDir: " .. fs.getStorageDir() .. "\n" .. -- Can contain invalid UTF-8!
                    .. "threader: "
                    .. tostring(threader.unsafe)
                    .. "\n"
                    .. "sharp: "
                    .. sharp.getStatus()
                    .. "\n"
                    .. "sharpTx: "
                    .. sharp.getStatusTx()
                    .. "\n"
                    .. "sharpRx: "
                    .. sharp.getStatusRx()
                    .. "\n"
                    .. "sharpWaiting: "
                    .. "\n  "
                    .. table.concat(sharp.getStatusWaiting(), "\n  ")
                    .. "\n"
                    .. "\n"
                    .. ""
            else
                debugLabel.text = "FPS: " .. love.timer.getFPS() .. (canvas and " throttled" or "")
            end
        end
    end

    threader.update()

    ui._applyVirtual()
    ui.update()
    ui._restoreReal()

    if profile then
        profile.stop()
    end

    local bg = uie.panel.__default.style.bg
    love.graphics.setBackgroundColor(bg[1] * 0.5, bg[2] * 0.5, bg[3] * 0.5, 1)

    if not love.window.isVisible() then
        love.timer.sleep(1 / 10)
        if focusStatus ~= 2 then
            focusStatus = 2
            sharp.setSleep(0.3, 0.5)
        end
    elseif not love.window.hasFocus() and not love.window.hasMouseFocus() then
        love.timer.sleep(1 / 30)
        if focusStatus ~= 1 then
            focusStatus = 1
            sharp.setSleep(0.2, 0.4)
        end
    else
        if focusStatus ~= 0 then
            focusStatus = 0
            sharp.setSleep(0.07, 0.07)
        end
    end
end

function love.draw()
    if love.frame == 0 then
        return
    end

    local width = love.graphics.getWidth()
    local height = love.graphics.getHeight()

    if uiScale <= 0 then
        uiScale = 1
    end
    vw = math.max(1, math.floor(width / uiScale))
    vh = math.max(1, math.floor(height / uiScale))

    local redraw = focusStatus == 0 or (love.frame % 3) == 0

    if not canvas or vw > canvasWidth or vh > canvasHeight or focusStatus == 0 then
        redraw = true

        if canvas then
            canvas:release()
            canvas = nil
        end

        if focusStatus == 0 then
            canvasWidth = 0
            canvasHeight = 0
        else
            canvasWidth = vw
            canvasHeight = vh

            if vw < 4096 and vh < 4096 then
                canvas = love.graphics.newCanvas(vw, vh)
            end
        end
    end

    if redraw then
        local canvasPrev = love.graphics.getCanvas()
        if canvas then
            love.graphics.setCanvas(canvas)
        else
            love.graphics.push()
            if uiScale ~= 1 then
                love.graphics.scale(uiScale, uiScale)
            end
        end

        if profile then
            profile.start()
        end

        ui._applyVirtual()

        -- love.graphics.setScissor(0, 0, love.graphics.getWidth(), love.graphics.getHeight())

        if lldb or profile then
            pcall(ui.draw)
        else
            ui.draw()
        end

        if config.overlay >= 0.01 then
            love.graphics.setBlendMode("add", "premultiplied")
            local a = config.overlay * 0.1
            local rgb = a * 0.5
            uiu.setColor(rgb, rgb, rgb, a)
            local t = (love.time / 24) % 1
            love.graphics.draw(
                overlay,
                (t - 1) * vw,
                (t - 1) * vh,
                0,
                vw / overlay:getWidth(),
                vh / overlay:getHeight()
            )
            love.graphics.draw(overlay, t * vw, (t - 1) * vh, 0, vw / overlay:getWidth(), vh / overlay:getHeight())
            love.graphics.draw(overlay, (t - 1) * vw, t * vh, 0, vw / overlay:getWidth(), vh / overlay:getHeight())
            love.graphics.draw(overlay, t * vw, t * vh, 0, vw / overlay:getWidth(), vh / overlay:getHeight())
            love.graphics.setBlendMode("alpha", "alphamultiply")
            uiu.setColor(1, 1, 1, 1)
        end

        -- love.graphics.setScissor()

        ui._restoreReal()

        if profile then
            profile.stop()
        end

        if canvas then
            love.graphics.setCanvas(canvasPrev)
        else
            love.graphics.pop()
        end
    end

    if canvas then
        love.graphics.draw(canvas, 0, 0, 0, uiScale, uiScale)
    end

    if debugDetailed then
        love.graphics.getStats(drawstats)
    end

    if love.version[1] ~= 0 then
        love.timer = nil
    end
end

function love.keypressed(key, scancode, isrepeat)
    if key == "escape" then
        back()
    end

    if key == "f11" then
        if love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift") then
            debug.debug()
        elseif os.getenv("LOCAL_LUA_DEBUGGER_VSCODE") == "1" then
            if not lldb then
                lldb = require("lldebugger")
                lldb.start()
            else
                lldb.stop()
                lldb = nil
            end
        end
    end

    if key == "f1" then
        if love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift") then
            debugDetailed = true
            debugLabel.parent.visible = true
            debugLabel.parent.interactive = 1
        else
            debugLabel.parent.visible = not debugLabel.parent.visible or debugDetailed
            debugLabel.parent.interactive = debugLabel.parent.visible and 1 or -1
            debugDetailed = false
        end
        ui.root:recollect(false, true)
    end

    if key == "f2" then
        logWindow.visible = not logWindow.visible
        logWindow.interactive = logWindow.visible and 1 or -1
        ui.root:recollect(false, true)
    end

    if key == "f3" then
        debugDetailed = false
        if not profile then
            debugLabel.parent.visible = true
            debugLabel.parent.interactive = 1
            ui.root:recollect(false, true)
            debugLabel.text = "Profiling..."
            debugLabel.parent:reflow()
            profile = require("profile")
            profile.reset()
            profile.frame = 0
        else
            profile = nil
        end
    end

    if key == "f5" then
        if love.keyboard.isDown("lctrl") then
            sharp.restart(love.filesystem.getSource()):result()
            love.event.quit()
        else
            themer.apply(
                (config.theme == "default" or not config.theme) and themer.default
                    or utils.loadJSON("data/themes/" .. config.theme .. ".json")
            )
        end
    end

    if key == "f6" then
        scener.push("scenelist")
    end

    if key == "f7" then
        local dir = fs.joinpath(fs.getStorageDir(), "megacanvasdump")
        fs.mkdir(dir)
        megacanvas.dump(dir .. fs.dirSeparator)
    end

    if key == "f9" then
        if love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift") then
            error("SHIFT + F9")
        elseif love.keyboard.isDown("lctrl") or love.keyboard.isDown("rctrl") then
            sharp.crash()
        elseif love.keyboard.isDown("lalt") or love.keyboard.isDown("ralt") then
            threader.routine(function()
                error("You successfully killed the threader, good job!")
            end)
        else
            collectgarbage("collect")
            collectgarbage("collect")
        end
    end

    if key == "f10" then
        if love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift") then
            ui.globalReflowID = ui.globalReflowID + 1
        else
            ui.root:recollect()
        end
    end
end

function love.mousepressed(x, y, button, istouch, presses)
    if button == 4 then
        back()
    end
end
