local colors = require("colors")
local settings = require("settings")
local app_icons = require("helpers.app_icons")
local app_icons_local = require("helpers.app_icons_local")

local WORKSPACE_COUNT = 8
-- Workspaces above this live on a second display (workspace_rules in
-- rift/config.toml). With a single display they share the bar with 1-6, so
-- their pills only show while they hold windows or focus, e.g. right after the
-- monitor was unplugged.
local BUILTIN_WORKSPACES = 6

-- The app whose unread badge is mirrored into the bar. The Dock is the source:
-- it is the only place the count is exposed to other processes.
local BADGE_APP = "Slack"
local BADGE_POLL_SECONDS = 7

local workspaces = {}
local badges = {}
local holes = {}

-- Which workspace currently holds BADGE_APP, and what kind of badge it has. The
-- two are found by separate queries, so keep both and re-render on either.
local badge_workspace = nil
local badge_state = "none" -- "none" | "channel" | "direct"

-- The hole punched into the badge is filled with the colour of the pill behind
-- it, so it has to know which pill is focused. update() is the only writer and
-- it runs on every focus change, so this cannot lag behind what is on screen.
local focused_workspace = nil

-- Each pill is drawn only on the bar of the display its workspace lives on.
-- Rift names displays by UUID, sketchybar by arrangement-id; this maps one to
-- the other and is reloaded whenever a UUID turns up that it doesn't know.
local arrangement_ids = {}

-- Fired by the run_on_start subscriptions in rift/config.toml.
sbar.add("event", "rift_workspace_change")

local function icon_for(app)
  return app_icons_local[app] or app_icons[app] or app_icons["Default"]
end

-- Both states are the same red dot at the same size. What separates them is the
-- hole: a message aimed at you fills the dot solid, activity in a channel you
-- merely sit in punches the pill's colour out of the middle. Fill is the only
-- variable, which is the same outline-means-less language the pills themselves
-- use for an empty workspace.
local function render_badges()
  for i = 1, WORKSPACE_COUNT do
    local key = tostring(i)
    local on = badge_state ~= "none" and badge_workspace == key
    badges[i]:set({ drawing = on })
    holes[i]:set({
      drawing = on and badge_state == "channel",
      icon = {
        color = focused_workspace == key and colors.accent or colors.minor,
      },
    })
  end
end

-- One round trip for the whole bar: every workspace with its focus state and
-- its windows. sbar.exec parses the JSON into a Lua table.
local QUERY = "rift-cli query workspaces"

-- lsappinfo reports the Dock badge as a plain string and costs no measurable
-- time, where the equivalent osascript against the accessibility API took
-- 0.12s per call and needed an Accessibility grant. Output looks like
--   "StatusLabel"={ "label"="3" }
-- and the label is empty when there is nothing unread.
--
-- Everyone polls for this: the Dock does not support AXValueChanged, so there
-- is no notification to subscribe to. Measured on this machine, the poll does
-- not move the bar's CPU use off 0.1%.
local BADGE_QUERY = "lsappinfo info -only StatusLabel '" .. BADGE_APP .. "' "
  .. "2>/dev/null | sed -n 's/.*\"label\"=\"\\([^\"]*\\)\".*/\\1/p'"

local update

local function load_arrangement_ids()
  sbar.exec("sketchybar --query displays", function(output)
    if type(output) ~= "table" then return end
    arrangement_ids = {}
    for _, display in ipairs(output) do
      arrangement_ids[display.UUID] = display["arrangement-id"]
    end
    update(true)
  end)
end

-- reloaded is set when called right after load_arrangement_ids, so a UUID
-- sketchybar doesn't list yet can't trigger an endless reload loop.
update = function(reloaded)
  sbar.exec(QUERY, function(output)
    -- A string here means rift-cli printed an error instead of JSON, e.g.
    -- while Rift is still starting.
    if type(output) ~= "table" then return end

    if reloaded ~= true then
      for _, ws in ipairs(output) do
        if ws.display_uuid and not arrangement_ids[ws.display_uuid] then
          load_arrangement_ids()
          return
        end
      end
    end

    local focused = nil
    local icons_by_workspace = {}
    -- The badge app's glyph is held back and appended last, so the dot that
    -- overlaps it always lands on the right one. Rift lists windows in layout
    -- order, which would otherwise put Slack anywhere in the row.
    local badge_glyph = {}
    local seen_apps = {}
    badge_workspace = nil
    focused_workspace = nil

    -- Counted from the same answer rather than a second query, so it can't lag
    -- behind Rift after a hot-plug. A mirrored monitor counts as one display.
    local displays, display_count = {}, 0
    local display_of = {}
    for _, ws in ipairs(output) do
      if ws.display_uuid and not displays[ws.display_uuid] then
        displays[ws.display_uuid] = true
        display_count = display_count + 1
      end
      -- Falls back to the first display rather than nil: a nil would leave the
      -- pill on whatever display it had, which may just have been unplugged.
      display_of[ws.name] = arrangement_ids[ws.display_uuid] or 1
    end

    -- Workspace names are "1".."8" (workspace_names in rift/config.toml), so
    -- they double as the keys the items below use.
    for _, ws in ipairs(output) do
      local workspace = ws.name
      if ws.is_focused then focused = workspace end
      for _, window in ipairs(ws.windows or {}) do
        local app = window.app_name
        if app and app ~= "" then
          -- hideDuplicateAppsInSpaces = true in .simplebarrc
          local key = workspace .. "|" .. app
          if not seen_apps[key] then
            seen_apps[key] = true
            if app == BADGE_APP then
              badge_workspace = workspace
              badge_glyph[workspace] = icon_for(app)
            else
              icons_by_workspace[workspace] =
                (icons_by_workspace[workspace] or "") .. icon_for(app)
            end
          end
        end
      end
    end

    focused_workspace = focused

    local shown = {}
    for i = 1, WORKSPACE_COUNT do
      local key = tostring(i)
      local icons = icons_by_workspace[key]
      if badge_glyph[key] then icons = (icons or "") .. badge_glyph[key] end
      local is_focused = focused == key

      shown[i] = i <= BUILTIN_WORKSPACES or display_count > 1
        or icons ~= nil or is_focused
      local display = display_of[key]
      workspaces[i]:set({ drawing = shown[i], display = display })
      badges[i]:set({ display = display })
      holes[i]:set({ display = display })
      sbar.set("workspace." .. i .. ".bracket",
        { drawing = shown[i], display = display })

      -- One flat pill per workspace, the same one the data widgets wear. An
      -- empty workspace drops the fill and shows an outline instead, so a
      -- glance separates "something runs here" from "nothing does" before you
      -- read a single digit. A focused workspace stays filled even when empty,
      -- since focus is the one thing an outline would hide.
      --
      -- border_width is set in every branch on purpose: sketchybar keeps
      -- whatever it was last given, so omitting it would carry the outline over
      -- to a workspace that had just gained a window.
      local background, foreground, border
      if is_focused then
        background, foreground, border = colors.accent, colors.black, 0
      elseif icons then
        background, foreground, border = colors.minor, colors.dim, 0
      else
        background, foreground = colors.transparent, colors.empty_digit
        border = settings.empty_border_width
      end

      sbar.set("workspace." .. i .. ".bracket", {
        background = {
          color = background,
          border_width = border,
          border_color = colors.outline,
        },
      })

      workspaces[i]:set({
        icon = { color = foreground },
        label = {
          string = icons or "",
          color = foreground,
          -- An empty label still contributes its padding, which would leave the
          -- digit of an empty workspace off-centre in its outline.
          drawing = icons ~= nil,
        },
      })
    end

    -- A gap separates a pill from the next visible one on the same bar; at the
    -- end of a display's group it would leave a stray space.
    for i = 1, WORKSPACE_COUNT - 1 do
      local key = tostring(i)
      local next_shown = nil
      for j = i + 1, WORKSPACE_COUNT do
        if shown[j] then next_shown = j break end
      end
      sbar.set("workspace." .. i .. ".gap", {
        drawing = shown[i] and next_shown ~= nil
          and display_of[key] == display_of[tostring(next_shown)],
        display = display_of[key],
      })
    end

    render_badges()
  end)
end

for i = 1, WORKSPACE_COUNT do
  -- Digit and app icons in one item: the pill is flat, so there is nothing to
  -- separate them into.
  workspaces[i] = sbar.add("item", "workspace." .. i, {
    position = "left",
    -- The bracket below draws the pill.
    background = { drawing = false },
    icon = {
      string = tostring(i),
      -- Unfocused is the right initial state: update() corrects it right away.
      color = colors.dim,
      -- Equal on both sides so an empty workspace centres its digit inside its
      -- outline. The gap to the app icons is added on the label instead,
      -- because this padding applies whether or not any icons follow.
      padding_left = 9,
      padding_right = 9,
      font = {
        family = settings.font.text,
        style = settings.font.style_map["Semibold"],
        size = 13.0,
      },
    },
    label = {
      string = "",
      color = colors.dim,
      padding_left = 3,
      padding_right = 9,
      -- The style must be spelled out. sketchybar-app-font ships Regular only,
      -- and inheriting the Semibold from default.lua asks for a face that does
      -- not exist, which drops the label to a fallback font that renders the
      -- ligature as the literal text ":gear:".
      font = {
        family = settings.app_icon_font,
        style = "Regular",
        size = settings.app_icon_size,
      },
      y_offset = settings.app_icon_y_offset,
    },
    -- No padding on any bracket member: it sits inside the bracket and would
    -- show as a sliver of pill beside the content. The gap item below is what
    -- separates one pill from the next.
    padding_left = 0,
    padding_right = 0,
    click_script = settings.close_popups .. "; rift-cli execute workspace switch " .. (i - 1),
  })

  badges[i] = sbar.add("item", "workspace." .. i .. ".badge", {
    position = "left",
    drawing = false,
    background = { drawing = false },
    icon = {
      string = "􀀁",
      color = colors.red,
      -- 8pt rather than the 6pt this started at. The hole has to survive inside
      -- the dot, and at 6pt the remaining rim was thinner than a pixel. Bold
      -- because SF Symbols take their weight from the font style.
      font = {
        family = settings.font.text,
        style = settings.font.style_map["Bold"],
        size = 8.0,
      },
      padding_left = 0,
      -- Pushes the dot left, off the pill's edge and onto the icon's corner.
      -- Grows in step with padding_left below so the badge stays free of charge.
      padding_right = 5,
    },
    label = { drawing = false },
    -- Overlaps the app icon before it instead of sitting beside it, and costs no
    -- width doing so: the negative padding cancels the glyph plus its right
    -- padding exactly. update() appends the badge app's glyph last, so the icon
    -- being overlapped is always the right one.
    -- -14 cancels the 7pt glyph plus its 7pt right padding exactly, so the
    -- badge contributes no width. All three of size, padding_right and this
    -- have to move together, or it starts costing pill again.
    padding_left = -14,
    padding_right = 0,
    y_offset = 6,
    click_script = settings.close_popups .. "; rift-cli execute workspace switch " .. (i - 1),
  })

  -- The hole. A second item because one item cannot stack two glyphs: its icon
  -- and label sit side by side, never on top of one another. Added straight
  -- after the badge so it draws over it -- sketchybar paints in item order.
  --
  -- The four numbers below centre it inside the dot and cost no width doing so.
  -- They are tuned against the badge's own size and padding, so changing either
  -- glyph's size means re-centring this one by eye.
  holes[i] = sbar.add("item", "workspace." .. i .. ".hole", {
    position = "left",
    drawing = false,
    background = { drawing = false },
    icon = {
      string = "􀀁",
      -- Corrected by render_badges before it is ever drawn; a focused pill needs
      -- accent here instead, or the hole reads as a dark dot rather than a hole.
      color = colors.minor,
      -- circle.fill draws a circle exactly as wide as its font size, so this is
      -- the hole's diameter in points: 3pt punched out of the 8pt dot, leaving a
      -- 2.5pt rim.
      font = {
        family = settings.font.text,
        style = settings.font.style_map["Bold"],
        size = 3.0,
      },
      padding_left = 0,
      padding_right = 0,
    },
    label = { drawing = false },
    -- Centred by measurement rather than by eye, against a screenshot of the
    -- rendered bar: the rim comes out 5 retina pixels on all four sides.
    --
    -- padding_left sets where the hole sits, padding_right only pays for its
    -- width -- so re-centre with the former and restore width neutrality with
    -- the latter, in that order. At pr=8 the hole cost the pill 1pt; 7 is the
    -- value at which drawing it moves nothing to its right.
    --
    -- Half a pixel is the floor on how well this can centre: sketchybar
    -- truncates padding and y_offset to integers, so a 0.25pt correction is not
    -- expressible. Do not chase it.
    padding_left = -11,
    padding_right = 7,
    y_offset = 7,
    click_script = settings.close_popups .. "; rift-cli execute workspace switch " .. (i - 1),
  })

  -- One pill per workspace, drawn by the bracket rather than by either member,
  -- so the badge sits inside it. Padding on a bracket does not space it from
  -- its neighbours the way it does on an item, so the gaps stay on the members:
  -- both carry padding_right, and whichever is the last visible one supplies it.
  -- A bracket spans its members including their padding, and neither padding
  -- nor background.padding on the bracket separates it from the next one --
  -- both are accepted by --query but never drawn. An empty item between the
  -- brackets is what actually produces the gap.
  if i < WORKSPACE_COUNT then
    sbar.add("item", "workspace." .. i .. ".gap", {
      position = "left",
      width = settings.paddings * 2,
      background = { drawing = false },
      icon = { drawing = false },
      label = { drawing = false },
    })
  end

  sbar.add("bracket", "workspace." .. i .. ".bracket",
    { "workspace." .. i, "workspace." .. i .. ".badge",
      "workspace." .. i .. ".hole" }, {
      background = {
        color = colors.minor,
        corner_radius = settings.item_radius,
        height = settings.workspace_height,
      },
    })
end

-- Everything that changes the icons pushes an update: Rift fires
-- rift_workspace_change on workspace switch, on focus change, and whenever a
-- workspace's windows change (open, close, move to another workspace).
--
-- The routine below is a pure backstop for whatever those miss. It is
-- deliberately slow; the icons should already be right by the time it runs.
workspaces[1]:subscribe(
  { "rift_workspace_change", "front_app_switched", "system_woke",
    "forced", "routine" },
  update)
workspaces[1]:set({ update_freq = 30 })

-- Arrangement-ids can shift when displays come and go, not only appear.
workspaces[1]:subscribe("display_change", load_arrangement_ids)

-- Dock badges emit no event, so this is the one thing in the bar that polls.
-- It is kept off the workspace update on purpose: that one runs on every focus
-- change, and an osascript round trip there would make switching feel sluggish.
--
-- updates = true matters, because the item is never drawn and the config
-- default of "when_shown" would stop it from ever running.
local badge_poll = sbar.add("item", "workspace.badge_poll", {
  position = "left",
  drawing = false,
  updates = true,
  update_freq = BADGE_POLL_SECONDS,
})

badge_poll:subscribe({ "routine", "forced", "system_woke" }, function()
  sbar.exec(BADGE_QUERY, function(output)
    local value = (output or ""):match("^%s*(.-)%s*$")
    -- Slack writes a bare "•" when the only unread traffic is in channels you
    -- sit in, and the count itself once something is addressed to you. Anything
    -- else non-empty is treated as addressed to you on purpose: if Slack ever
    -- changes or localises that marker, the failure is a solid dot you did not
    -- need rather than silence on a message you did.
    if value == "" then
      badge_state = "none"
    elseif value == "•" then
      badge_state = "channel"
    else
      badge_state = "direct"
    end
    render_badges()
  end)
end)

update()
