-- My BiS tab (REQ-UI-02).
local _, ns = ...
local Theme, W, Env, Store, Q, L, UI = ns.Theme, ns.W, ns.Env, ns.View, ns.Query, ns.L, ns.UI -- Store: the view (REQ-UI-31)

-- The id of the player's pending removal request for the item, or nil.
local function pendingFor(S, player, item)
    for _, r in ipairs(Q.PendingRequests(S)) do
        if r.player == player and r.item == item then return r.id end
    end
    return nil
end

local function tryAdd(f)
    local id = Env.ParseItem(f.edit:GetText())
    if not id then
        Env.Print(L.BAD_ITEM)
        return
    end
    Env.WithItem(id, function(_, link)
        local text = L.CONFIRM_ADD:format(link or ("item " .. id))
        if Q.Dropped(Store.State(), id) then text = text .. "\n" .. Theme.Color("warn", L.CONFIRM_ADD_DROPPED) end -- REQ-BIS-17
        UI.Confirm(text, function()
            Store.Author("BIS_ADD", { item = id })
            f.edit:SetText("")
        end)
    end)
end

-- REQ-RAID-17: a member signs onto the running raid's bench, or leaves it. Also /tbd bench.
function UI.ToggleBench()
    local Store = ns.Store -- the own guild's raid, whatever the window shows
    local S, me = Store.State(), Env.Me()
    local raid = S.activeRaid and S.raids[S.activeRaid]
    if not raid then Env.Print(L.BENCH_NO_RAID) return end
    if not me or not Q.IsMember(S, me) then Env.Print(L.NOT_MEMBER_BIS) return end
    local on = raid.bench[me] == true
    if Store.Author(on and "UNBENCH" or "BENCH", { raid = raid.id, player = me }) then
        Env.Print(on and L.BENCH_LEFT or L.BENCH_JOINED)
    end
end

local function build(f)
    f.title = UI.Heading(f, "")
    f.title:SetPoint("TOPLEFT", 0, 0)
    f.bench = W.Button(f, L.BENCH_JOIN, 150, function() UI.ToggleBench() end)
    f.bench:SetPoint("TOPRIGHT", 0, 2)
    f.bench.tooltip = L.BENCH_TIP

    f.edit = W.Edit(f, 330, L.ADD_ITEM_HINT)
    f.edit:SetPoint("TOPLEFT", 0, -34)
    f.edit.onEnter = function() tryAdd(f) end
    f.add = W.Button(f, L.ADD_ITEM, 110, function() tryAdd(f) end, "primary")
    f.add:SetPoint("LEFT", f.edit, "RIGHT", 8, 0)
    f.notice = W.Text(f, 12, "warn")
    f.notice:SetPoint("LEFT", f.add, "RIGHT", 12, 0)

    f.list = W.List(f, 44, function(row)
        row.icon = W.ItemIconButton(row, 32)
        row.icon:SetPoint("LEFT", 6, 0)
        row.name = W.Text(row, 13, "text")
        row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -2)
        row.state = W.Text(row, 11, "dim")
        row.state:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 10, 2)
        row.remove = W.Button(row, L.REQUEST_REMOVAL, 150, function(self)
            if self.req then
                Store.Author("BIS_REMOVE_CANCEL", { req = self.req }) -- REQ-BIS-13
            else
                local item = self.item
                UI.Confirm(L.CONFIRM_REMOVAL:format(W.ItemLink(item)), function(why)
                    Store.Author("BIS_REMOVE_REQ", { item = item, why = why })
                end, true, nil, true) -- REQ-BIS-16
            end
        end)
        row.remove:SetPoint("RIGHT", -8, 0)
        W.ItemHover(row) -- the item name shows its tooltip too (REQ-UI-20)
    end, function(row, item)
        local S = Store.State()
        local me = Store.Me()
        row.icon:SetItem(item.id, item.received)
        row.name:SetText(W.ItemLink(item.id))
        local state = item.received and Theme.Color("good", L.RECEIVED) or Theme.Color("dim", L.NOT_RECEIVED)
        if item.pending then
            state = state .. "  ·  " .. Theme.Color("warn", L.REMOVAL_PENDING)
        elseif item.declinedBy then
            state = state .. "  ·  " .. Theme.Color("bad", L.REMOVAL_DECLINED:format(UI.Name(item.declinedBy)))
        end
        if item.dropped then state = state .. "  ·  " .. Theme.Color("dim", L.DROPPED_NO_REMOVAL) end -- REQ-BIS-17
        row.state:SetText(state)
        row.remove.item = item.id
        row.remove.req = item.pending
        row.remove.text:SetText(item.pending and L.CANCEL_REQUEST or L.REQUEST_REMOVAL)
        -- a pending request can always be cancelled; a new one needs membership and an item that hasn't dropped
        row.remove:SetEnabled(Store.ready and S.roster ~= nil and me ~= nil
            and (item.pending ~= nil or (Q.IsMember(S, me) and not item.dropped)))
    end)
    f.list:SetPoint("TOPLEFT", 0, -72)
    f.list:SetPoint("BOTTOMRIGHT", 0, 0)
end

local function refresh(f)
    if UI.NoRoster(f) then return end
    local S = Store.State()
    local me = Store.Me()
    local viewing = Store.Viewing() -- REQ-UI-31: the other character's list, nothing to click
    local list = Q.List(S, me)
    local size = Q.Setting(S, "bisSize")
    f.title:SetText(viewing and L.VIEW_LIST:format(viewing, #list, size) or L.MY_LIST:format(#list, size))
    local locked = S.activeRaid ~= nil
    local full = #list >= size
    local member = Q.IsMember(S, me) -- REQ-UI-14, REQ-BIS-15
    f.add:SetEnabled(Store.ready and member and not locked and not full)
    if f.edit.SetEnabled then f.edit:SetEnabled(not viewing and member and not locked and not full) end
    f.notice:SetText(viewing and L.VIEW_ONLY or not member and L.NOT_MEMBER_BIS or (locked and L.LIST_LOCKED or (full and L.LIST_FULL or "")))
    local raid = locked and S.raids[S.activeRaid]
    f.bench:SetShown(raid and member and not viewing and true or false) -- REQ-RAID-17
    if raid then
        local on = raid.bench[me] == true
        f.bench:SetLabel(on and L.BENCH_LEAVE or L.BENCH_JOIN)
        f.bench:SetStyle(on and "button" or "primary")
        f.bench:SetEnabled(Store.ready)
    end
    local data = {}
    for _, id in ipairs(list) do
        local last = Q.LastRequest(S, me, id)
        data[#data + 1] = {
            id = id, received = Q.Received(S, me, id), pending = pendingFor(S, me, id),
            dropped = Q.Dropped(S, id),
            declinedBy = last and last.status == "declined" and last.by or nil,
        }
    end
    f.list:SetData(data)
end

UI.Register("bis", L.TAB_BIS, build, refresh)
