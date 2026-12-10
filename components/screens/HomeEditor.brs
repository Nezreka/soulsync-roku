' HomeEditor — see HomeEditor.xml for the contract and the
' focus model. TRANSLATION of HomeEditorSheet.kt (Android main
' dece11d, 0.8.4), with HomeLibraries.kt for the row moves and
' visibility rules. Draft state is local to the editor until
' Save: nothing reaches the Home screen, let alone the
' server, while the user is still arranging rows.
' DIVERGENCE: presentation only — Android's sheet is a
' right-anchored dialog panel; this is a full overlay (see
' HomeEditor.xml). Controls, order, copy and draft semantics
' are the sheet's, unadapted.

sub init()
    m.resetBtn = m.top.findNode("resetBtn")
    m.saveBtn = m.top.findNode("saveBtn")
    m.sharedSwitchNode = m.top.findNode("sharedSwitch")
    m.billboardSwitchNode = m.top.findNode("billboardSwitch")
    m.genreLabel = m.top.findNode("genreLabel")
    m.chipsGroup = m.top.findNode("chipsGroup")
    m.libLabel = m.top.findNode("libLabel")
    m.libChipsGroup = m.top.findNode("libChipsGroup")
    m.rowsViewport = m.top.findNode("rowsViewport")
    m.rowsGroup = m.top.findNode("rowsGroup")
    m.rowsViewport.clippingRect = [0, 0, 1620, 528]

    m.draft = hmDefaultLayout()
    m.sharedFlag = true
    m.movieGenres = []
    m.showGenres = []
    m.defs = {}
    m.libraries = []
    m.shownIndices = []
    m.stops = []
    m.focusIdx = -1
    m.sharedSwitch = invalid
    m.billboardSwitch = invalid

    buildHeaderButtons()
end sub

' ------------------------------------------------------------ public

function openEditor(args as object) as boolean
    ' args = {layout, sharedFlag, movieGenres, showGenres,
    ' catalog, libraries} — the draft starts as a COPY:
    ' dismissing discards it untouched.
    m.draft = hmCopyLayout(args.layout)
    m.sharedFlag = args.sharedFlag
    m.movieGenres = args.movieGenres
    m.showGenres = args.showGenres
    m.defs = hmDefsById(args.catalog)
    m.libraries = args.libraries
    buildAll()
    ' Initial focus: the shared-layout switch, the first content
    ' control under the header.
    focusFirstOfGroup(1)
    return true
end function

' ------------------------------------------------------------ build

sub buildAll()
    buildSwitches()
    buildAddChips()
    buildRows()
    buildStops()
    refreshAllStops()
    ensureRowVisible()
end sub

sub buildHeaderButtons()
    m.resetBtnVisual = makeButton(m.resetBtn, 150, 64, "Reset", false)
    m.saveBtnVisual = makeButton(m.saveBtn, 170, 64, "Save", true)
end sub

sub buildSwitches()
    if m.sharedSwitch = invalid
        m.sharedSwitch = makeSwitch(m.sharedSwitchNode)
    end if
    if m.billboardSwitch = invalid
        m.billboardSwitch = makeSwitch(m.billboardSwitchNode)
    end if
    refreshSwitch(m.sharedSwitch, m.sharedFlag)
    refreshSwitch(m.billboardSwitch, m.draft.billboard)
end sub

sub buildAddChips()
    while m.chipsGroup.getChildCount() > 0
        m.chipsGroup.removeChildIndex(0)
    end while
    while m.libChipsGroup.getChildCount() > 0
        m.libChipsGroup.removeChildIndex(0)
    end while
    m.genreChips = []
    addable = hmAddableGenreRows(m.movieGenres, m.showGenres, m.draft.rows)
    m.genreLabel.visible = addable.Count() > 0
    x = 0
    for each item in addable
        label = "+ " + item.label
        w = 44 + len(label) * 12
        chipGroup = CreateObject("roSGNode", "Group")
        chipGroup.translation = [x, 0]
        visual = makeChip(chipGroup, w, 52, label, false)
        m.chipsGroup.appendChild(chipGroup)
        m.genreChips.Push({ rowId: item.id, node: chipGroup, ring: visual.ring, x: x, w: w })
        x = x + w + 12
    end for
    m.libChips = []
    libAddable = hmAddableLibraryRows(m.defs, m.libraries, m.draft.rows)
    m.libLabel.visible = libAddable.Count() > 0
    x = 0
    for each item in libAddable
        label = "+ " + item.label
        w = 44 + len(label) * 12
        chipGroup = CreateObject("roSGNode", "Group")
        chipGroup.translation = [x, 0]
        visual = makeChip(chipGroup, w, 52, label, false)
        m.libChipsGroup.appendChild(chipGroup)
        m.libChips.Push({ rowId: item.id, style: item.style, node: chipGroup, ring: visual.ring, x: x, w: w })
        x = x + w + 12
    end for
end sub

sub buildRows()
    while m.rowsGroup.getChildCount() > 0
        m.rowsGroup.removeChildIndex(0)
    end while
    m.shownIndices = hmEditorShownIndices(m.draft.rows, m.libraries)
    m.rowVisuals = {}
    for shownPos = 0 to m.shownIndices.Count() - 1
        i = m.shownIndices[shownPos]
        row = m.draft.rows[i]
        card = CreateObject("roSGNode", "Group")
        card.translation = [48, shownPos * 144]

        border = CreateObject("roSGNode", "Rectangle")
        border.translation = [-1, -1]
        border.width = 1526
        border.height = 134
        border.color = "0xFFFFFF14"
        card.appendChild(border)
        bg = CreateObject("roSGNode", "Rectangle")
        bg.width = 1524
        bg.height = 132
        bg.color = "0x14141CFF"
        card.appendChild(bg)

        label = CreateObject("roSGNode", "Label")
        label.translation = [24, 12]
        label.width = 880
        label.height = 42
        label.font = "font:MediumBoldSystemFont"
        label.color = "0xF4F5F7FF"
        label.text = hmEditorRowLabel(row.id, m.defs, m.libraries)
        card.appendChild(label)
        hint = hmEditorRowHint(row.id, m.defs, m.libraries)
        if hint <> ""
            hintLabel = CreateObject("roSGNode", "Label")
            hintLabel.translation = [24, 54]
            hintLabel.width = 880
            hintLabel.height = 26
            hintLabel.font = "font:SmallSystemFont"
            hintLabel.color = "0x9AA0AAFF"
            hintLabel.text = hint
            card.appendChild(hintLabel)
        end if

        removeVisual = invalid
        if hmRowRemovable(row.id)
            removeGroup = CreateObject("roSGNode", "Group")
            removeGroup.translation = [946, 12]
            removeVisual = makeButton(removeGroup, 52, 52, "✕", false)
            card.appendChild(removeGroup)
        end if
        upGroup = CreateObject("roSGNode", "Group")
        upGroup.translation = [1010, 12]
        upVisual = makeButton(upGroup, 84, 52, "Up", false)
        card.appendChild(upGroup)
        downGroup = CreateObject("roSGNode", "Group")
        downGroup.translation = [1106, 12]
        downVisual = makeButton(downGroup, 84, 52, "Down", false)
        card.appendChild(downGroup)

        switchHolder = CreateObject("roSGNode", "Group")
        switchHolder.translation = [1380, 10]
        card.appendChild(switchHolder)
        switchVisual = makeSwitch(switchHolder)
        refreshSwitch(switchVisual, row.on)

        chips = []
        styles = hmEditorRowStyles(row.id, row.style, m.defs)
        if styles.Count() > 1
            cx = 24
            for c = 0 to styles.Count() - 1
                chipLabel = hmStyleLabel(styles[c])
                chipW = 30 + len(chipLabel) * 11
                chipGroup = CreateObject("roSGNode", "Group")
                chipGroup.translation = [cx, 78]
                visual = makeChip(chipGroup, chipW, 44, chipLabel, row.style = styles[c])
                card.appendChild(chipGroup)
                chips.Push({ node: chipGroup, ring: visual.ring, bg: visual.bg, label: visual.label, style: styles[c], x: cx })
                cx = cx + chipW + 9
            end for
        end if

        m.rowsGroup.appendChild(card)
        m.rowVisuals[iplIntStr(i)] = {
            card: card, shownPos: shownPos,
            upRing: upVisual.ring, downRing: downVisual.ring,
            upBg: upVisual.bg, downBg: downVisual.bg,
            removeRing: removeVisual, switch: switchVisual, chips: chips
        }
    end for
end sub

' ------------------------------------------------------------ widgets

function makeRing(parent as object, w as integer, h as integer) as object
    ' The focus treatment: a 3 px accent-light outline, no
    ' scale, no glow. Four rectangles forming a frame 3 px
    ' outside the control.
    ring = CreateObject("roSGNode", "Group")
    ring.translation = [-3, -3]
    ring.visible = false
    t = CreateObject("roSGNode", "Rectangle")
    t.width = w + 6
    t.height = 3
    t.color = "0x1ED760FF"
    ring.appendChild(t)
    b = CreateObject("roSGNode", "Rectangle")
    b.translation = [0, h + 3]
    b.width = w + 6
    b.height = 3
    b.color = "0x1ED760FF"
    ring.appendChild(b)
    l = CreateObject("roSGNode", "Rectangle")
    l.translation = [0, 3]
    l.width = 3
    l.height = h
    l.color = "0x1ED760FF"
    ring.appendChild(l)
    r = CreateObject("roSGNode", "Rectangle")
    r.translation = [w + 3, 3]
    r.width = 3
    r.height = h
    r.color = "0x1ED760FF"
    ring.appendChild(r)
    parent.appendChild(ring)
    return ring
end function

function makeButton(parent as object, w as integer, h as integer, text as string, primary as boolean) as object
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = w
    bg.height = h
    if primary
        bg.color = "0x1DB954FF"
    else
        bg.color = "0x1A1A24FF"
    end if
    parent.appendChild(bg)
    label = CreateObject("roSGNode", "Label")
    label.width = w
    label.height = h
    label.horizAlign = "center"
    label.vertAlign = "center"
    label.font = "font:MediumBoldSystemFont"
    if primary
        label.color = "0x04140AFF"
    else
        label.color = "0xB3B3B3FF"
    end if
    label.text = text
    parent.appendChild(label)
    ring = makeRing(parent, w, h)
    return { bg: bg, label: label, ring: ring }
end function

function makeChip(parent as object, w as integer, h as integer, text as string, selected as boolean) as object
    bg = CreateObject("roSGNode", "Rectangle")
    bg.width = w
    bg.height = h
    parent.appendChild(bg)
    label = CreateObject("roSGNode", "Label")
    label.width = w
    label.height = h
    label.horizAlign = "center"
    label.vertAlign = "center"
    label.font = "font:SmallSystemFont"
    label.text = text
    parent.appendChild(label)
    ring = makeRing(parent, w, h)
    visual = { bg: bg, label: label, ring: ring }
    refreshChip(visual, selected)
    return visual
end function

sub refreshChip(visual as object, selected as boolean)
    if selected
        visual.bg.color = "0x1DB954FF"
        visual.label.color = "0x04140AFF"
    else
        visual.bg.color = "0x16161EFF"
        visual.label.color = "0xB3B3B3FF"
    end if
end sub

function makeSwitch(parent as object) as object
    track = CreateObject("roSGNode", "Rectangle")
    track.width = 92
    track.height = 48
    parent.appendChild(track)
    knob = CreateObject("roSGNode", "Rectangle")
    knob.width = 38
    knob.height = 38
    knob.color = "0xF4F5F7FF"
    parent.appendChild(knob)
    ring = makeRing(parent, 92, 48)
    return { track: track, knob: knob, ring: ring }
end function

sub refreshSwitch(sw as object, on as boolean)
    if on
        sw.track.color = "0x1DB954FF"
        sw.knob.translation = [48, 5]
    else
        sw.track.color = "0x1A1A24FF"
        sw.knob.translation = [6, 5]
    end if
end sub

' ------------------------------------------------------------ focus
' Stop table: {node, ring, group, col, kind, rowIdx, chipIdx,
' rowId, disabled}. Groups: 0 header, 1 shared switch, 2
' billboard switch, 3 genre chips, 4 library chips, 5+shownPos one
' group per SHOWN row (remove col 0, up 1, down 2, on-off 3,
' style chips 4+). rowIdx is the DRAFT index.

sub buildStops()
    prevKey = ""
    if m.focusIdx >= 0 and m.focusIdx < m.stops.Count()
        prevKey = stopKey(m.stops[m.focusIdx])
    end if
    m.stops = []
    m.stops.Push({ node: m.resetBtn, ring: m.resetBtnVisual.ring, group: 0, col: 0, kind: "reset", rowIdx: -1, chipIdx: -1, rowId: "", disabled: false })
    m.stops.Push({ node: m.saveBtn, ring: m.saveBtnVisual.ring, group: 0, col: 1, kind: "save", rowIdx: -1, chipIdx: -1, rowId: "", disabled: false })
    m.stops.Push({ node: m.sharedSwitchNode, ring: m.sharedSwitch.ring, group: 1, col: 0, kind: "shared", rowIdx: -1, chipIdx: -1, rowId: "", disabled: false })
    m.stops.Push({ node: m.billboardSwitchNode, ring: m.billboardSwitch.ring, group: 2, col: 0, kind: "billboard", rowIdx: -1, chipIdx: -1, rowId: "", disabled: false })
    for c = 0 to m.genreChips.Count() - 1
        chip = m.genreChips[c]
        m.stops.Push({ node: chip.node, ring: chip.ring, group: 3, col: c, kind: "genre", rowIdx: -1, chipIdx: c, rowId: chip.rowId, disabled: false })
    end for
    for c = 0 to m.libChips.Count() - 1
        chip = m.libChips[c]
        m.stops.Push({ node: chip.node, ring: chip.ring, group: 4, col: c, kind: "librow", rowIdx: -1, chipIdx: c, rowId: chip.rowId, disabled: false })
    end for
    for shownPos = 0 to m.shownIndices.Count() - 1
        i = m.shownIndices[shownPos]
        vis = m.rowVisuals[iplIntStr(i)]
        g = 5 + shownPos
        if vis.removeRing <> invalid
            m.stops.Push({ node: vis.card, ring: vis.removeRing.ring, group: g, col: 0, kind: "remove", rowIdx: i, chipIdx: -1, rowId: "", disabled: false })
        end if
        m.stops.Push({ node: vis.card, ring: vis.upRing, group: g, col: 1, kind: "up", rowIdx: i, chipIdx: -1, rowId: "", disabled: shownPos = 0 })
        m.stops.Push({ node: vis.card, ring: vis.downRing, group: g, col: 2, kind: "down", rowIdx: i, chipIdx: -1, rowId: "", disabled: shownPos = m.shownIndices.Count() - 1 })
        m.stops.Push({ node: vis.card, ring: vis.switch.ring, group: g, col: 3, kind: "onoff", rowIdx: i, chipIdx: -1, rowId: "", disabled: false })
        for c = 0 to vis.chips.Count() - 1
            chip = vis.chips[c]
            m.stops.Push({ node: chip.node, ring: chip.ring, group: g, col: 4 + c, kind: "style", rowIdx: i, chipIdx: c, rowId: "", disabled: false })
        end for
    end for
    ' Restore focus to the same control identity when the draft
    ' changed under it (a swap, a toggle, an added row).
    m.focusIdx = -1
    if prevKey <> ""
        for i = 0 to m.stops.Count() - 1
            if stopKey(m.stops[i]) = prevKey and not m.stops[i].disabled
                m.focusIdx = i
                exit for
            end if
        end for
    end if
    if m.focusIdx < 0
        for i = 0 to m.stops.Count() - 1
            if not m.stops[i].disabled
                m.focusIdx = i
                exit for
            end if
        end for
    end if
end sub

function stopKey(stp as object) as string
    return stp.kind + ":" + iplIntStr(stp.rowIdx) + ":" + iplIntStr(stp.col) + ":" + stp.rowId
end function

sub focusFirstOfGroup(g as integer)
    for i = 0 to m.stops.Count() - 1
        if m.stops[i].group = g and not m.stops[i].disabled
            setFocusStop(i)
            return
        end if
    end for
end sub

sub setFocusStop(idx as integer)
    m.focusIdx = idx
    refreshAllStops()
    ensureRowVisible()
end sub

sub refreshAllStops()
    for i = 0 to m.stops.Count() - 1
        stp = m.stops[i]
        if stp.ring <> invalid then stp.ring.visible = (i = m.focusIdx)
        ' Disabled move buttons dim (Android: enabled = false).
        if stp.kind = "up" or stp.kind = "down"
            vis = m.rowVisuals[iplIntStr(stp.rowIdx)]
            bgNode = vis.upBg
            if stp.kind = "down" then bgNode = vis.downBg
            if stp.disabled
                bgNode.color = "0x101017FF"
            else
                bgNode.color = "0x1A1A24FF"
            end if
        end if
    end for
end sub

sub ensureRowVisible()
    if m.focusIdx < 0 or m.focusIdx >= m.stops.Count() then return
    stp = m.stops[m.focusIdx]
    if stp.rowIdx < 0 then return
    vis = m.rowVisuals[iplIntStr(stp.rowIdx)]
    if vis = invalid then return
    cardTop = vis.shownPos * 144
    cardBot = cardTop + 132
    cur = 0
    t = m.rowsGroup.translation
    if t <> invalid then cur = -t[1]
    if cardTop < cur then cur = cardTop
    if cardBot > cur + 528 then cur = cardBot - 528
    maxScroll = m.shownIndices.Count() * 144 - 12 - 528
    if maxScroll < 0 then maxScroll = 0
    if cur > maxScroll then cur = maxScroll
    if cur < 0 then cur = 0
    m.rowsGroup.translation = [0, -cur]
end sub

function findGroupStop(g as integer, col as integer) as integer
    ' The stp in group g with the same col, else the nearest
    ' available col in that group, else -1 (group has no stops —
    ' e.g. the genre group when nothing is addable).
    best = -1
    bestDist = 999
    for i = 0 to m.stops.Count() - 1
        stp = m.stops[i]
        if stp.group = g and not stp.disabled
            d = stp.col - col
            if d < 0 then d = -d
            if d < bestDist
                bestDist = d
                best = i
            end if
        end if
    end for
    return best
end function

sub moveVertical(dir as integer)
    if m.focusIdx < 0 then return
    cur = m.stops[m.focusIdx]
    maxGroup = 4 + m.shownIndices.Count()
    g = cur.group + dir
    while g >= 0 and g <= maxGroup
        idx = findGroupStop(g, cur.col)
        if idx >= 0
            setFocusStop(idx)
            return
        end if
        g = g + dir
    end while
end sub

sub moveHorizontal(dir as integer)
    if m.focusIdx < 0 then return
    cur = m.stops[m.focusIdx]
    target = -1
    for i = 0 to m.stops.Count() - 1
        stp = m.stops[i]
        if stp.group = cur.group and not stp.disabled
            if dir > 0 and stp.col > cur.col
                if target < 0 or stp.col < m.stops[target].col then target = i
            else if dir < 0 and stp.col < cur.col
                if target < 0 or stp.col > m.stops[target].col then target = i
            end if
        end if
    end for
    if target >= 0 then setFocusStop(target)
end sub

' ------------------------------------------------------------ actions

sub activateFocused()
    if m.focusIdx < 0 then return
    stp = m.stops[m.focusIdx]
    if stp.kind = "save"
        m.top.saveEvent = { layout: hmCopyLayout(m.draft), sharedFlag: m.sharedFlag }
    else if stp.kind = "reset"
        m.top.resetEvent = true
    else if stp.kind = "shared"
        m.sharedFlag = not m.sharedFlag
        refreshSwitch(m.sharedSwitch, m.sharedFlag)
    else if stp.kind = "billboard"
        m.draft.billboard = not m.draft.billboard
        refreshSwitch(m.billboardSwitch, m.draft.billboard)
    else if stp.kind = "genre"
        ' a row added is a row wanted: prepended, as
        ' HomeEditorSheet adds it (listOf(new row) + rows)
        rows = [{ id: stp.rowId, style: "standard", on: true }]
        for each r in m.draft.rows
            rows.Push(r)
        end for
        m.draft.rows = rows
        buildAll()
    else if stp.kind = "librow"
        chip = m.libChips[stp.chipIdx]
        rows = [{ id: stp.rowId, style: chip.style, on: true }]
        for each r in m.draft.rows
            rows.Push(r)
        end for
        m.draft.rows = rows
        buildAll()
    else if stp.kind = "remove"
        rows = []
        for i = 0 to m.draft.rows.Count() - 1
            if i <> stp.rowIdx then rows.Push(m.draft.rows[i])
        end for
        m.draft.rows = rows
        buildAll()
    else if stp.kind = "up"
        moveRow(stp.rowIdx, true)
    else if stp.kind = "down"
        moveRow(stp.rowIdx, false)
    else if stp.kind = "onoff"
        row = m.draft.rows[stp.rowIdx]
        row.on = not row.on
        m.draft.rows[stp.rowIdx] = row
        refreshSwitch(m.rowVisuals[iplIntStr(stp.rowIdx)].switch, row.on)
    else if stp.kind = "style"
        vis = m.rowVisuals[iplIntStr(stp.rowIdx)]
        row = m.draft.rows[stp.rowIdx]
        row.style = vis.chips[stp.chipIdx].style
        m.draft.rows[stp.rowIdx] = row
        for c = 0 to vis.chips.Count() - 1
            chip = vis.chips[c]
            refreshChip({ bg: chip.bg, label: chip.label, ring: chip.ring }, row.style = chip.style)
        end for
    end if
end sub

sub moveRow(draftIdx as integer, up as boolean)
    ' HomeLibraries.move: swap with the next SHOWN row in that
    ' direction; focus follows the moved row to its new index.
    stepDir = 1
    if up then stepDir = -1
    j = draftIdx + stepDir
    while j >= 0 and j < m.draft.rows.Count() and not hmLibVisible(m.draft.rows[j].id, m.libraries)
        j = j + stepDir
    end while
    if j < 0 or j >= m.draft.rows.Count() then return
    kind = m.stops[m.focusIdx].kind
    m.draft.rows = hmMoveShownRow(m.draft.rows, draftIdx, up, m.libraries)
    buildAll()
    for i = 0 to m.stops.Count() - 1
        stp = m.stops[i]
        if stp.kind = kind and stp.rowIdx = j and not stp.disabled
            setFocusStop(i)
            return
        end if
    end for
end sub

' ------------------------------------------------------------ keys

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "back"
        m.top.dismissEvent = true
        return true
    else if key = "OK"
        activateFocused()
        return true
    else if key = "up"
        moveVertical(-1)
        return true
    else if key = "down"
        moveVertical(1)
        return true
    else if key = "left"
        moveHorizontal(-1)
        return true
    else if key = "right"
        moveHorizontal(1)
        return true
    end if
    return true ' the editor is modal: nothing falls through
end function
