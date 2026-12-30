import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Services.SystemTray
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "AccentInk.js" as AccentInk
import "TrayLayout.js" as Layout

BarWidget {
  id: root
  moduleName: "lucievol.pocket-tray"
  property string page: ""
  readonly property bool opened: page !== ""
  readonly property bool drawer: page === "full"
  readonly property bool favoritesOpen: page === "favorites"
  readonly property bool trayMenuOpen: page === "menu"
  readonly property bool contextMenuOpen: page === "context"
  readonly property bool pointerOverFavorites: triggerHover.hovered || card.cardHovered || edgeTabs.hovered || shelf.dragging || appRail.dragging
  readonly property color foreground: Commons.Color.popups.text
  readonly property color barForeground: bar ? bar.barForeground : Commons.Color.foreground
  readonly property string fontFamily: Style.font.family

  // Inline settings (normalized through Layout.asList/asObject so QML
  // variant-list proxies never fail Array.isArray checks).
  readonly property var pinnedIds: Layout.asList(settings.pinned).map(String)
  // Apps placed on the bar itself (the "on-tray" placement). Missing in configs
  // from before it existed, which leaves every app where it was.
  readonly property var onTrayIds: Layout.asList(settings.onTray).map(String)
  readonly property var hiddenIds: Layout.asList(settings.hidden).map(String)
  readonly property var widgetPins: Layout.asList(settings.widgetPins).map(String)
  readonly property var widgetOnTrayIds: Layout.asList(settings.widgetOnTray).map(String)
  readonly property var menuOnClickIds: Layout.asList(settings.menuOnClick).map(String)
  readonly property var itemOverrides: Layout.asObject(settings.itemOverrides)
  readonly property bool showTrayApps: settings.showTrayApps !== false
  readonly property bool monochromeIcons: settings.monochromeIcons === true
  // The bar icon is the Pocket glyph (pocket-glyph-symbolic.svg), re-inked to
  // the bar foreground. A non-empty settings.glyph (up to 4 characters, e.g. a
  // Nerd Font icon) overrides it with text, as before.
  readonly property string triggerGlyph: Layout.clampText(settings.glyph, 4, false).trim()
  readonly property bool useSvgGlyph: triggerGlyph === ""
  readonly property real svgGlyphSlot: Style.bar && Style.bar.iconSlot > 0 ? Style.bar.iconSlot : trigger.implicitHeight
  // Pocket Tray's brand accent; used for the attention dot and favorite stars.
  readonly property color pocketAccent: "#5AC8FA"
  // The accent as drawn: kept at 3.5:1 on the surface under it (light themes darken it).
  readonly property color pocketAccentOnBar: AccentInk.ink(pocketAccent, Commons.Color.bar.background)
  // On-bar stars. Same Apple-system family as the suite's other accents.
  readonly property color onBarAccent: "#30D158"
  readonly property bool lightPopup: {
    var b = Commons.Color.popups.background
    return 0.2126 * b.r + 0.7152 * b.g + 0.0722 * b.b > 0.6
  }

  // Single canonical list of reporting tray items: capped, Omarchy-owned
  // duplicates stripped, and assigned stable deduplicated keys so restarts
  // and multiple Chromium PWAs never collide.
  readonly property var allEntries: Layout.buildTrayEntries(
    SystemTray.items.values,
    bar && bar.layoutConfig ? bar.layoutConfig : null,
    Status.Passive
  )
  readonly property var visibleEntries: showTrayApps
    ? allEntries.filter(entry => !Layout.listHasKey(hiddenIds, entry.key, entry.rawId))
    : []
  function placementFor(key) {
    var entry = entryByKey[key]
    return Layout.placementOf(key, entry ? entry.rawId : "", pinnedIds, onTrayIds)
  }
  readonly property var favoriteEntries: visibleEntries.filter(
    entry => Layout.placementOf(entry.key, entry.rawId, pinnedIds, onTrayIds) === Layout.PLACE_FAVORITE
  )
  readonly property var entryByKey: {
    var map = {}
    for (var i = 0; i < allEntries.length; i++) map[allEntries[i].key] = allEntries[i]
    return map
  }
  readonly property var appMap: {
    var map = {}
    for (var i = 0; i < visibleEntries.length; i++) map[visibleEntries[i].key] = visibleEntries[i].item
    return map
  }
  readonly property int attentionCount: {
    var n = 0
    // Apps on the bar show their own state there.
    for (var i = 0; i < visibleEntries.length; i++) {
      var entry = visibleEntries[i]
      if (entry.item.status !== Status.NeedsAttention) continue
      if (Layout.listHasKey(onTrayIds, entry.key, entry.rawId)) continue
      n++
    }
    return n
  }

  property var activeTrayItem: null
  property string activeTrayKey: ""
  property string menuReturnPage: "full"
  property string lastShelfPage: "full"
  property bool shelfInDrawer: false
  property bool holdingChildPopout: false
  property bool closingHold: false

  // Keyboard navigation & inline filter state for Full Tray and Tray Menu.
  property bool filterOpen: false
  property string filterQuery: ""
  property int appCursorIndex: -1
  property bool appKeyboardActive: false
  property int menuCursorIndex: -1

  onVisibleEntriesChanged: {
    if (trayMenuOpen && !visibleEntries.some(e => e.item === activeTrayItem)) close()
    if (appCursorIndex >= flatVisibleAppIds.length) appCursorIndex = flatVisibleAppIds.length - 1
  }
  // The edge tabs show beside the favorites card and the full tray, and fade out
  // with them; the menus have none.
  property bool edgeTabsShown: false
  onPageChanged: {
    shelf.cancelDrag()
    appRail.cancelDrag()
    if (page !== "") edgeTabsShown = page === "favorites" || page === "full"
    if (page === "favorites" || page === "full") {
      lastShelfPage = page
      unparkShelf()
      if (page === "favorites" && !pointerOverFavorites) hoverCloseTimer.restart()
      else hoverCloseTimer.stop()
      if (page !== "full") {
        filterOpen = false
        filterQuery = ""
        appKeyboardActive = false
        appCursorIndex = -1
      }
    } else if (page === "menu" || page === "context") {
      hoverCloseTimer.stop()
      parkShelf()
      menuCursorIndex = -1
    } else {
      hoverCloseTimer.stop()
      filterOpen = false
      filterQuery = ""
      appKeyboardActive = false
      appCursorIndex = -1
      menuCursorIndex = -1
      maybeParkShelf()
    }
  }
  onPointerOverFavoritesChanged: {
    if (!favoritesOpen) return
    if (pointerOverFavorites) hoverCloseTimer.stop()
    else hoverCloseTimer.restart()
  }

  // Strictly order parent transfers against window visibility so Bar.qml's
  // ModuleList (which tears down all ModuleSlots the instant visible flips
  // false) never unloads hosted widgets or their open panels.
  function unparkShelf() {
    if (shelfInDrawer) return
    shelfInDrawer = true
    shelf.parent = widgetFlick.contentItem
    edgeTabs.parent = card.edgeLayer
  }
  function parkShelf() {
    if (!shelfInDrawer) return
    shelf.parent = parked
    edgeTabs.parent = parked
    shelfInDrawer = false
  }
  function maybeParkShelf() {
    if (!shelfInDrawer) return
    if (root.drawer || root.favoritesOpen) return
    if (root.holdingChildPopout || root.closingHold) return
    if (root.trayMenuOpen || root.contextMenuOpen || (!card.open && card.cardOpacity <= 0)) {
      parkShelf()
    }
  }

  Timer {
    id: hoverOpenTimer
    interval: 90
    onTriggered: {
      if (triggerHover.hovered && root.page === "" && !root.holdingChildPopout && !root.acceptingDrop && !(root.bar && root.bar.activePopout)) {
        root.showPage("favorites")
      }
    }
  }
  Timer {
    id: hoverCloseTimer
    interval: 220
    onTriggered: {
      if (root.favoritesOpen && !root.pointerOverFavorites) root.close()
    }
  }

  Timer {
    id: closingHoldTimer
    interval: 0
    onTriggered: {
      root.closingHold = false
      root.maybeParkShelf()
    }
  }
  Timer {
    id: childPopoutReleaseTimer
    interval: 0
    onTriggered: {
      if (!root.bar || !root.bar.traySectionPopoutOpen) {
        root.holdingChildPopout = false
        root.maybeParkShelf()
      }
    }
  }
  Connections {
    target: root.bar
    function onTraySectionPopoutOpenChanged() {
      if (root.bar && root.bar.traySectionPopoutOpen) {
        childPopoutReleaseTimer.stop()
        if (root.shelfInDrawer) {
          root.holdingChildPopout = true
        }
      } else {
        childPopoutReleaseTimer.restart()
      }
    }
  }

  // Omarchy lends its existing widget instances to this host. Park it back on
  // the bar once the drawer and any child widget panel have closed so a
  // widget's own panel never loses its live anchorWindow mid-open.
  readonly property Item sectionHost: shelf.sectionHost
  readonly property string sectionEdge: "start"
  readonly property bool acceptingDrop: bar && bar.traySectionDragActive
  readonly property var sectionShown: acceptingDrop ? {x: 0, y: 0, width: width, height: height} : null
  readonly property real logoWidth: useSvgGlyph ? Math.max(trigger.implicitWidth, svgGlyphSlot) : trigger.implicitWidth
  readonly property real logoHeight: trigger.implicitHeight
  // On-tray apps sit in a row (a column on a vertical bar) right after the
  // icon. While a widget is being dragged toward the tray they step aside so
  // the whole widget reads as one drop zone.
  readonly property real barItemExtent: svgGlyphSlot
  readonly property bool showBarItems: !acceptingDrop && barEntries.length > 0
  readonly property real barItemsLength: showBarItems ? barEntries.length * barItemExtent : 0
  readonly property bool showBarWidgets: !acceptingDrop && shelf.barSlots.length > 0
  readonly property real barWidgetsLength: showBarWidgets ? (vertical ? barWidgetCol.implicitHeight : shelf.barLayout.total) : 0
  readonly property bool hasBarContent: showBarItems || showBarWidgets
  implicitWidth: acceptingDrop && !vertical ? barSize * 3
    : (vertical ? logoWidth : logoWidth + barItemsLength + barWidgetsLength)
  implicitHeight: acceptingDrop && vertical ? barSize * 3
    : (vertical ? logoHeight + barItemsLength + barWidgetsLength : logoHeight)
  Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }

  // Bar.summonBarWidget() contract: enables `omarchy-shell shell toggle lucievol.pocket-tray`
  // on the focused monitor and Tab-switching with neighbouring bar panels.
  function open() { showPage("full") }
  function toggle() { opened ? close() : open() }
  function switchPanel(direction) {
    if (bar && typeof bar.switchPanelFrom === "function")
      return bar.switchPanelFrom(root, direction)
    return false
  }

  function close() {
    hoverOpenTimer.stop()
    hoverCloseTimer.stop()
    if (page !== "") {
      closingHold = true
      closingHoldTimer.restart()
    }
    page = ""
  }
  function showPage(next) {
    if (page === next) {
      close()
      return
    }
    if (page === "menu" && next !== "menu") resetTrayMenu()
    hoverOpenTimer.stop()
    closingHold = false
    closingHoldTimer.stop()
    holdingChildPopout = false
    childPopoutReleaseTimer.stop()
    page = next
    body.contentY = 0
    contextAppsFlick.contentY = 0
  }

  function persistSettings(patch) {
    if (!bar || !bar.shell || typeof bar.shell.updateEntryInline !== "function") return
    var next = Object.assign({}, settings)
    for (var k in patch) next[k] = patch[k]
    bar.shell.updateEntryInline(moduleName, next)
  }

  readonly property bool hasFavorites: favoriteEntries.length > 0 || shelf.hasFavorites

  function toggleFavorite(id, widgets) {
    if (!id) return
    var entry = !widgets ? entryByKey[id] : null
    var rawId = entry ? entry.rawId : ""
    var current = widgets ? widgetPins : pinnedIds
    var wasPinned = widgets ? current.includes(id) : Layout.listHasKey(current, id, rawId)
    var nextList = wasPinned
      ? current.filter(v => v !== id && (!rawId || v !== rawId))
      : current.concat([id])
    var patch = {}
    patch[widgets ? "widgetPins" : "pinned"] = nextList
    if (!widgets && !wasPinned && Layout.listHasKey(hiddenIds, id, rawId)) {
      patch.hidden = hiddenIds.filter(v => v !== id && (!rawId || v !== rawId))
    }
    persistSettings(patch)
  }

  // The star on a tray app cycles in-tray -> in-tray-favorite -> on-tray.
  function cycleAppPlacement(id) {
    if (!id) return
    setAppPlacement(id, Layout.nextPlacement(placementFor(id)))
  }
  function setAppPlacement(id, placement) {
    if (!id) return
    var entry = entryByKey[id]
    persistSettings(Layout.placementPatch(id, entry ? entry.rawId : "", placement, {
      pinned: pinnedIds, onTray: onTrayIds, hidden: hiddenIds
    }))
  }

  // Widgets cycle the same way. An on-tray widget still belongs to the tray
  // section; it is only drawn on the bar.
  function widgetPlacementFor(id) {
    return Layout.placementOf(id, "", widgetPins, widgetOnTrayIds)
  }
  function cycleWidgetPlacement(id) {
    if (!id) return
    var patch = Layout.placementPatch(id, "", Layout.nextPlacement(widgetPlacementFor(id)), {
      pinned: widgetPins, onTray: widgetOnTrayIds
    })
    persistSettings({ widgetPins: patch.pinned, widgetOnTray: patch.onTray })
  }

  // A suite app has a tab instead of a star, so the Pocket icon's right-click
  // menu puts it on the bar. Its star, if it had one, is left as it was.
  function toggleSuiteOnBar(id) {
    persistSettings({ widgetOnTray: Layout.toggledOnBar(widgetOnTrayIds, id) })
  }

  function toggleHidden(id) {
    if (!id) return
    var entry = entryByKey[id]
    var rawId = entry ? entry.rawId : ""
    var wasHidden = Layout.listHasKey(hiddenIds, id, rawId)
    var patch = {
      hidden: wasHidden
        ? hiddenIds.filter(v => v !== id && (!rawId || v !== rawId))
        : hiddenIds.concat([id])
    }
    if (!wasHidden && Layout.listHasKey(pinnedIds, id, rawId)) {
      patch.pinned = pinnedIds.filter(v => v !== id && (!rawId || v !== rawId))
    }
    if (!wasHidden && Layout.listHasKey(onTrayIds, id, rawId)) {
      patch.onTray = onTrayIds.filter(v => v !== id && (!rawId || v !== rawId))
    }
    persistSettings(patch)
  }

  function toggleMenuOnClick(id) {
    if (!id) return
    var entry = entryByKey[id]
    var rawId = entry ? entry.rawId : ""
    var active = Layout.listHasKey(menuOnClickIds, id, rawId)
    persistSettings({
      menuOnClick: active
        ? menuOnClickIds.filter(v => v !== id && (!rawId || v !== rawId))
        : menuOnClickIds.concat([id])
    })
  }

  function overrideFor(key) {
    if (!key) return null
    var o = itemOverrides[key]
    if (!o) {
      var entry = entryByKey[key]
      if (entry && entry.rawId) o = itemOverrides[entry.rawId]
    }
    return o && typeof o === "object" && !Array.isArray(o) ? o : null
  }

  function appName(item, key) {
    var k = key || ""
    var over = overrideFor(k)
    var custom = over && over.label !== undefined && over.label !== null ? String(over.label).trim() : ""
    if (custom) return Layout.clampText(custom, Layout.MAX_LABEL_CHARS, false)

    var base = ""
    if (item) {
      var t = String(item.title || "").trim()
      var tt = String(item.tooltipTitle || "").trim()
      if (t) base = t
      else if (tt) base = tt
      else {
        var raw = String(item.id || "").trim()
        var slash = raw.lastIndexOf("/")
        base = slash !== -1 ? raw.substring(slash + 1) : raw
      }
    }
    if (!base) base = catalog.t("unknown")
    var entry = k ? entryByKey[k] : null
    if (entry && entry.dupIndex >= 2) base = base + " (" + entry.dupIndex + ")"
    return Layout.clampText(base, Layout.MAX_LABEL_CHARS, false)
  }

  function resolvedOverrideIcon(key) {
    var over = overrideFor(key)
    var raw = over && over.icon !== undefined && over.icon !== null ? String(over.icon).trim() : ""
    if (!raw) return ""
    if (raw.charAt(0) === "/") return "file://" + raw
    var resolved = String(Quickshell.iconPath(raw, true) || "")
    if (!resolved) return ""
    return resolved.charAt(0) === "/" ? "file://" + resolved : resolved
  }

  function appIcon(item, key) {
    var custom = resolvedOverrideIcon(key)
    if (custom !== "") return custom
    return item ? item.icon : ""
  }

  function appIconAllowsFile(key) {
    return resolvedOverrideIcon(key) !== ""
  }

  function opensMenuFor(item, key) {
    return Layout.opensMenuOnClick(item, key, menuOnClickIds)
  }

  // The app grid. Apps are grouped by SystemTray.Category (with lightweight
  // fallbacks for generic ApplicationStatus items) until the user arranges
  // them, after which settings.layout is the source of truth.
  // Quickshell Category enum: 0=Hardware, 1=SystemServices, 2=ApplicationStatus, 3=Communications.
  function categoryOf(item, key) {
    return Layout.inferCategory(Number(item.category), item.id, appName(item, key))
  }
  readonly property var defaultNames: ({
    0: catalog.t("groupHardware"),
    1: catalog.t("groupSystem"),
    2: "",
    3: catalog.t("groupComms")
  })
  readonly property var appInfos: visibleEntries.map(
    entry => ({ id: entry.key, name: appName(entry.item, entry.key), cat: categoryOf(entry.item, entry.key) })
  )
  readonly property var layoutGroups: Layout.effective(appInfos, settings.layout, defaultNames)
  readonly property bool filteringApps: drawer && filterQuery.trim() !== ""
  readonly property var displayedLayoutGroups: {
    if (!filteringApps) return layoutGroups
    var q = filterQuery.trim()
    var matches = []
    var ordered = Layout.flatten(layoutGroups)
    for (var i = 0; i < ordered.length; i++) {
      var key = ordered[i]
      var item = appMap[key]
      if (!item) continue
      var hay = appName(item, key) + " " + key + " " + String(item.id || "")
      var score = Layout.filterScore(hay, q)
      if (score > 0) matches.push({ key: key, score: score, pos: i })
    }
    matches.sort((a, b) => (b.score - a.score) || (a.pos - b.pos))
    return [{
      cat: -2, name: undefined, label: "", shown: true, allItems: [],
      items: matches.map(m => m.key)
    }]
  }
  readonly property var favoriteAppInfos: {
    var ordered = Layout.flatten(layoutGroups)
    var seen = {}
    var out = []
    for (var i = 0; i < ordered.length; i++) {
      var key = ordered[i]
      if (!key || seen[key]) continue
      if (placementFor(key) !== Layout.PLACE_FAVORITE) continue
      var item = appMap[key]
      if (!item) continue
      seen[key] = true
      out.push({ id: key, name: appName(item, key), cat: 0 })
    }
    return out
  }
  readonly property var favoriteGroups: Layout.effective(
    favoriteAppInfos, settings.favoriteLayout, { 0: "" }, [0]
  )
  function saveFavoriteLayout(layout) {
    persistSettings({ favoriteLayout: layout })
  }
  // On-tray apps in the same order as the full tray.
  readonly property var barEntries: Layout.flatten(layoutGroups)
    .filter(key => !!appMap[key] && placementFor(key) === Layout.PLACE_BAR)
  readonly property var flatVisibleAppIds: Layout.flatten(drawer ? displayedLayoutGroups : favoriteGroups)
  readonly property string focusedAppId: appKeyboardActive && appCursorIndex >= 0 && appCursorIndex < flatVisibleAppIds.length
    ? flatVisibleAppIds[appCursorIndex] : ""

  function moveAppCursor(dx, dy) {
    var count = flatVisibleAppIds.length
    if (count <= 0) return
    appKeyboardActive = true
    var navGroups = drawer ? displayedLayoutGroups : favoriteGroups
    if (appCursorIndex < 0) appCursorIndex = 0
    else appCursorIndex = Layout.moveGroupedCursor(navGroups, appCursorIndex, dx, dy, 1)
    Qt.callLater(() => { if (root.focusedAppId) appRail.revealTile(root.focusedAppId) })
  }

  function openFilter() {
    filterOpen = true
    Qt.callLater(() => {
      if (root.drawer && root.filterOpen) {
        filterField.forceActiveFocus()
        filterField.selectAll()
      }
    })
  }
  function closeFilter() {
    filterOpen = false
    filterQuery = ""
    Qt.callLater(() => { if (root.drawer) bodyKeyCatcher.forceActiveFocus() })
  }

  function saveLayout(layout) {
    persistSettings({ layout: layout })
  }
  function addGroup() {
    saveLayout(Layout.addGroup(layoutGroups))
  }
  readonly property var widgetLayoutGroups: Layout.effective(
    shelf.widgetInfos, settings.widgetLayout, { 0: "" }, [0],
    { legacyCols: 6, maxCols: Layout.MAX_WIDGET_COLS, maxRows: Layout.MAX_WIDGET_ROWS, spans: shelf.spansById }
  )
  readonly property bool showAppRail: root.drawer
    ? (root.showTrayApps && (root.visibleEntries.length > 0 || root.filterOpen))
    : (root.favoritesOpen && root.favoriteEntries.length > 0)
  readonly property bool railOnLeft: edgeTabs.ids.length > 0 ? edgeTabs.onLeft : true
  readonly property real mainPad: root.drawer ? Style.space(12) : Style.space(10)
  readonly property real minMainInnerW: root.drawer ? Style.space(220) : Style.space(160)
  readonly property real mainInnerDesiredW: Math.max(
    minMainInnerW,
    (root.drawer || shelf.hasFavorites) ? shelf.desiredWidth : 0,
    root.filterOpen ? Style.space(220) : 0
  )
  readonly property real borderHInset: Border.left(card.borderSpec) + Border.right(card.borderSpec)
  readonly property real drawerDesiredW: (root.showAppRail ? appRail.railWidth : 0) + mainInnerDesiredW + mainPad * 2 + borderHInset
  readonly property real mainDesiredH: mainChrome.implicitHeight
    + Style.space(6)
    + column.implicitHeight
    + mainPad * 2
  readonly property real drawerDesiredH: Math.max(
    mainDesiredH,
    root.showAppRail ? appRail.desiredHeight : 0,
    !root.drawer ? Style.space(24) + mainPad * 2 : 0
  )
  readonly property var favoriteWidgetInfos: {
    var infoById = {}
    var infos = shelf.widgetInfos
    for (var i = 0; i < infos.length; i++) infoById[infos[i].id] = infos[i]
    var ordered = Layout.flatten(widgetLayoutGroups)
    var seen = {}
    var out = []
    for (var j = 0; j < ordered.length; j++) {
      var id = ordered[j]
      if (!id || seen[id]) continue
      if (widgetPlacementFor(id) !== Layout.PLACE_FAVORITE) continue
      var info = infoById[id]
      if (!info) continue
      seen[id] = true
      out.push({ id: id, name: info.name, cat: 0 })
    }
    return out
  }
  readonly property var favoriteWidgetGroups: Layout.effective(
    favoriteWidgetInfos, settings.favoriteWidgetLayout, { 0: "" }, [0],
    { legacyCols: 6, maxCols: Layout.MAX_WIDGET_COLS, maxRows: Layout.MAX_WIDGET_ROWS, spans: shelf.spansById }
  )
  function saveFavoriteWidgetLayout(layout) {
    persistSettings({ favoriteWidgetLayout: layout })
  }
  function saveWidgetLayout(layout) {
    persistSettings({ widgetLayout: layout })
  }
  property int pendingWidgetEdit: -1
  function addWidgetGroup() {
    pendingWidgetEdit = widgetLayoutGroups.length
    saveWidgetLayout(Layout.addGroup(widgetLayoutGroups))
  }
  onWidgetLayoutGroupsChanged: {
    if (pendingWidgetEdit >= 0 && widgetLayoutGroups.length > pendingWidgetEdit) {
      var index = pendingWidgetEdit
      pendingWidgetEdit = -1
      Qt.callLater(() => shelf.editGroup(index))
    }
  }

  function keyForItem(item) {
    for (var i = 0; i < allEntries.length; i++) {
      if (allEntries[i].item === item) return allEntries[i].key
    }
    return item ? String(item.id || "") : ""
  }

  function appMenu(item, anchor, mouse) {
    if (!item) return
    if (item.hasMenu && item.menu) {
      // From the bar there is no page to go back to, so Back closes.
      menuReturnPage = (page === "favorites" || page === "full") ? page : ""
      resetTrayMenu()
      activeTrayItem = item
      activeTrayKey = keyForItem(item)
      page = "menu"
      Qt.callLater(() => { if (root.trayMenuOpen) menuKeyCatcher.forceActiveFocus() })
    } else if (item.hasMenu) {
      if (!anchor || !mouse) return
      var win = anchor.QsWindow.window
      var point = anchor.mapToItem(win.contentItem, mouse.x, mouse.y)
      item.display(win, point.x, point.y)
    } else {
      close()
      Util.execArgv(["omarchy-tray-context-menu", item.id])
    }
  }

  WidgetButton {
    id: trigger
    // Only the Pocket icon is the trigger; on-tray apps beside it are their
    // own buttons, so hovering them doesn't open the favorites card.
    anchors.left: parent.left
    anchors.top: parent.top
    width: root.vertical || !root.hasBarContent ? root.width : root.logoWidth
    height: !root.vertical || !root.hasBarContent ? root.height : root.logoHeight
    bar: root.bar
    text: root.triggerGlyph
    // WidgetButton hides itself (and its children) when text is empty; the
    // SVG glyph is visual content too.
    hasVisualContent: root.triggerGlyph !== "" || root.useSvgGlyph
    // No bar tooltip: hovering opens the Favorites card directly beneath the
    // icon, where a bar tooltip would overlap it.
    tooltipText: ""
    HoverHandler {
      id: triggerHover
      onHoveredChanged: {
        if (hovered) {
          hoverCloseTimer.stop()
          if (root.page === "" && !root.holdingChildPopout && !root.acceptingDrop && !(root.bar && root.bar.activePopout)) {
            hoverOpenTimer.restart()
          }
        } else {
          hoverOpenTimer.stop()
          if (root.favoritesOpen && !root.pointerOverFavorites) hoverCloseTimer.restart()
        }
      }
    }
    onPressed: function(button) {
      hoverOpenTimer.stop()
      hoverCloseTimer.stop()
      if (button === Qt.LeftButton) root.showPage("full")
      if (button === Qt.RightButton) root.showPage("context")
    }

    // Pocket glyph, drawn when no text glyph is set. PocketGlyph.qml is the
    // same re-inking the panel header uses, so both draw the pocket alike.
    PocketGlyph {
      visible: root.useSvgGlyph
      anchors.centerIn: parent
      width: Math.round(root.svgGlyphSlot * 0.62)
      height: width
      source: Qt.resolvedUrl("pocket-glyph-symbolic.svg")
      color: root.barForeground
    }

    // Attention indicator dot when any visible tray app reports NeedsAttention.
    Rectangle {
      visible: root.attentionCount > 0 && !root.acceptingDrop
      z: 2
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: Style.space(4)
      anchors.rightMargin: Style.space(4)
      width: Style.space(5)
      height: width
      radius: width / 2
      color: root.pocketAccentOnBar
      // A ring in the bar's own colour, fully opaque: on a see-through bar the dot still stands
      // out from the wallpaper behind it.
      border.width: 1
      border.color: Qt.rgba(Commons.Color.bar.background.r, Commons.Color.bar.background.g, Commons.Color.bar.background.b, 1)
    }
  }

  // On-tray apps, drawn the way Omarchy's own tray draws bar icons: the bar's
  // icon slot and icon size, no fill, the bar tooltip on hover.
  Grid {
    id: barItems
    visible: root.showBarItems
    anchors.left: root.vertical ? parent.left : trigger.right
    anchors.top: root.vertical ? trigger.bottom : parent.top
    columns: root.vertical ? 1 : Math.max(1, root.barEntries.length)

    Repeater {
      model: root.showBarItems ? root.barEntries : []
      delegate: Item {
        id: barItem
        required property string modelData
        readonly property var app: root.appMap[modelData] ?? null
        readonly property bool needsAttention: !!app && app.status === Status.NeedsAttention
        readonly property bool tooltipHovered: visible && barItemMouse.containsMouse
        width: root.vertical ? root.width : root.barItemExtent
        height: root.vertical ? root.barItemExtent : root.height
        visible: !!app

        TrayIcon {
          anchors.centerIn: parent
          width: Style.bar.iconSize
          height: width
          icon: barItem.app ? root.appIcon(barItem.app, barItem.modelData) : ""
          allowFileSource: root.appIconAllowsFile(barItem.modelData)
          foreground: root.barForeground
          monochrome: root.monochromeIcons
          hovered: barItemMouse.containsMouse
          scale: barItemMouse.pressed ? 0.94 : 1
          Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
        }

        Rectangle {
          visible: barItem.needsAttention
          anchors.top: parent.top
          anchors.right: parent.right
          anchors.topMargin: Style.space(4)
          anchors.rightMargin: Style.space(4)
          width: Style.space(5)
          height: width
          radius: width / 2
          color: Commons.Color.urgent
        }

        MouseArea {
          id: barItemMouse
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          Accessible.role: Accessible.Button
          Accessible.name: barItem.app ? root.appName(barItem.app, barItem.modelData) : ""
          onEntered: {
            if (root.bar && typeof root.bar.showTooltip === "function" && barItem.app)
              root.bar.showTooltip(barItem, Layout.safeTooltip(root.appName(barItem.app, barItem.modelData)))
          }
          onExited: {
            if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(barItem)
          }
          onClicked: function(mouse) {
            var app = barItem.app
            if (!app) return
            if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(barItem)
            if (mouse.button === Qt.RightButton || (mouse.button === Qt.LeftButton && root.opensMenuFor(app, barItem.modelData)))
              root.appMenu(app, barItem, mouse)
            else if (mouse.button === Qt.MiddleButton) app.secondaryActivate()
            else app.activate()
          }
          onDoubleClicked: function(mouse) {
            var app = barItem.app
            if (mouse.button === Qt.LeftButton && app && !root.opensMenuFor(app, barItem.modelData) && String(app.id).startsWith("wine-")) app.activate()
          }
          onWheel: function(wheel) {
            if (barItem.app) barItem.app.scroll(wheel.angleDelta.y, false)
          }
        }
      }
    }
  }

  // On-tray widgets. Their slots stay the tray section's own (see
  // WidgetShelf.syncBarSlots); these only give them a place on the bar.
  // Always visible, so the shell never unloads a widget lent here; during a
  // drag toward the tray they fade out of the way instead.
  // On a horizontal bar each widget gets a fixed cell of its steady width
  // (WidgetShelf.barLayout) and sits centred in it, so a live readout that
  // changes width never moves the widgets after it or the Pocket icon.
  Item {
    id: barWidgetRow
    anchors.left: root.showBarItems ? barItems.right : trigger.right
    anchors.top: parent.top
    implicitWidth: shelf.barLayout.total
    width: implicitWidth
    height: root.height
    opacity: root.acceptingDrop ? 0 : 1
    enabled: !root.acceptingDrop
  }
  Column {
    id: barWidgetCol
    anchors.top: root.showBarItems ? barItems.bottom : trigger.bottom
    anchors.left: parent.left
    width: root.width
    opacity: root.acceptingDrop ? 0 : 1
    enabled: !root.acceptingDrop
  }
  // Center each lent widget across the bar, and in its cell along it.
  Repeater {
    model: shelf.barSlots
    Item {
      id: lentPlace
      required property var modelData
      required property int index
      Binding {
        target: lentPlace.modelData
        property: "x"
        value: {
          var start = shelf.barLayout.offsets[lentPlace.index] || 0
          var room = shelf.steadyWidthOf(lentPlace.modelData)
          return Math.round(start + Math.max(0, room - Math.max(0, lentPlace.modelData.widgetWidth)) / 2)
        }
        when: !root.vertical
      }
      Binding {
        target: lentPlace.modelData
        property: "y"
        value: Math.round((barWidgetRow.height - lentPlace.modelData.height) / 2)
        when: !root.vertical
      }
      Binding {
        target: lentPlace.modelData
        property: "x"
        value: Math.round((barWidgetCol.width - lentPlace.modelData.width) / 2)
        when: root.vertical
      }
    }
  }

  Item {
    id: parked
    width: 0
    height: 0
    clip: true
  }
  WidgetShelf {
    id: shelf
    property bool showShelf: root.drawer || root.page === "favorites"
    parent: parked
    displayed: showShelf
    favoritesOnly: root.page === "favorites" || ((root.holdingChildPopout || root.closingHold) && root.lastShelfPage === "favorites")
    groups: favoritesOnly ? root.favoriteWidgetGroups : root.widgetLayoutGroups
    pins: root.widgetPins
    onTrayIds: root.widgetOnTrayIds
    barHost: root.vertical ? barWidgetCol : barWidgetRow
    spareBarHost: root.vertical ? barWidgetRow : barWidgetCol
    vertical: root.vertical
    placementFor: root.widgetPlacementFor
    favoriteAccent: root.pocketAccent
    barAccent: root.onBarAccent
    viewportWidth: widgetFlick.width
    strings: catalog
    foreground: root.foreground
    barForeground: root.barForeground
    surfaceBackground: Commons.Color.popups.background
    ghostLayer: dragLayer
    flickable: body
    tabHolders: edgeTabs.holders
    onTogglePin: widgetId => root.cycleWidgetPlacement(widgetId)
    onMoved: (id, group, index) => {
      if (shelf.favoritesOnly) root.saveFavoriteWidgetLayout(Layout.moveItem(root.favoriteWidgetGroups, id, group, index))
      else root.saveWidgetLayout(Layout.moveItem(root.widgetLayoutGroups, id, group, index))
    }
    onMovedToCell: (id, group, row, col) => {
      var opts = { spans: shelf.spansById, maxCols: Layout.MAX_WIDGET_COLS, maxRows: Layout.MAX_WIDGET_ROWS }
      if (shelf.favoritesOnly) root.saveFavoriteWidgetLayout(Layout.moveItemToCell(root.favoriteWidgetGroups, id, group, row, col, opts))
      else root.saveWidgetLayout(Layout.moveItemToCell(root.widgetLayoutGroups, id, group, row, col, opts))
    }
    onRenamed: (group, name) => root.saveWidgetLayout(Layout.renameGroup(root.widgetLayoutGroups, group, name))
    onShifted: (group, delta) => {
      var next = Layout.shiftGroup(root.widgetLayoutGroups, group, delta)
      if (next) root.saveWidgetLayout(next)
    }
    onRemoved: group => {
      var next = Layout.removeGroup(root.widgetLayoutGroups, group)
      if (next) root.saveWidgetLayout(next)
    }
  }

  // Never invisible, only see-through, as long as the shelf is in the drawer:
  // it holds widgets the shell would otherwise unload.
  EdgeTabs {
    id: edgeTabs
    parent: parked
    opacity: root.edgeTabsShown ? 1 : 0
    active: root.edgeTabsShown && root.opened
    slotById: shelf.suiteSlotById
    strings: catalog
    foreground: root.foreground
    borderSpec: card.borderSpec
    cardX: card.cardOrigin.x
    cardY: card.cardOrigin.y
    cardWidth: card.drawnWidth
    screenWidth: card.screenW
    screenHeight: card.screenH
    onAboutToOpenApp: root.close()
  }

  component Caption: Text {
    textFormat: Text.PlainText
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
    color: root.foreground
    elide: Text.ElideRight
  }

  component IconAction: MouseArea {
    id: action
    property string glyphText: ""
    property string tip: ""
    property bool active: false
    property color activeColor: Commons.Color.accent
    property real glyphSize: Style.font.bodySmall
    width: Style.space(22)
    height: Style.space(22)
    hoverEnabled: true
    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    Accessible.role: Accessible.Button
    Accessible.name: tip
    Rectangle {
      anchors.fill: parent
      radius: Math.max(Style.space(4), Style.cornerRadius)
      color: action.containsMouse && action.enabled
        ? Style.hoverFillFor(root.foreground, action.active ? action.activeColor : root.foreground)
        : "transparent"
      Behavior on color { ColorAnimation { duration: Style.duration(110) } }
    }
    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: action.glyphText
      font.family: root.fontFamily
      font.pixelSize: action.glyphSize
      color: action.active ? action.activeColor : root.foreground
      opacity: !action.enabled ? 0.35 : (action.containsMouse || action.active ? 1 : 0.62)
      Behavior on opacity { NumberAnimation { duration: Style.duration(110) } }
    }
    PanelToolTip { visible: action.containsMouse && action.tip !== ""; text: action.tip }
  }

  WidgetDrawer {
    id: card
    anchorItem: root
    owner: root
    bar: root.bar
    open: root.opened
    passive: root.favoritesOpen
    keepMapped: root.holdingChildPopout || root.closingHold || root.shelfInDrawer
    focusTarget: root.trayMenuOpen ? menuKeyCatcher : (root.contextMenuOpen ? contextKeyCatcher : bodyKeyCatcher)
    onCardOpacityChanged: if (cardOpacity <= 0) root.maybeParkShelf()
    onVisibleChanged: if (!visible) root.resetTrayMenu()
    padding: (root.trayMenuOpen || root.contextMenuOpen) ? Style.space(8) : 0
    sideReserve: (root.drawer || root.favoritesOpen) ? edgeTabs.reservedSideWidth : 0
    lockOrigin: shelf.dragging || appRail.dragging
    contentWidth: fittedContentWidth(
      root.trayMenuOpen ? Style.space(248)
      : (root.contextMenuOpen ? Style.space(292) : root.drawerDesiredW)
    )
    edgeRects: edgeTabs.hitRects
    // Never shorter than the tabs beside it.
    contentHeight: Math.max(root.drawer || root.favoritesOpen ? cappedContentHeight(edgeTabs.minimumCardHeight) : 0, fittedContentHeight(
      root.trayMenuOpen ? (menuHeader.implicitHeight + trayMenuColumn.implicitHeight)
      : (root.contextMenuOpen ? (contextMenuTop.implicitHeight + contextAppsColumn.implicitHeight)
      : root.drawerDesiredH),
      root.trayMenuOpen ? Style.space(440)
      : (root.contextMenuOpen ? Style.space(440) + edgeTabs.ids.length * Style.space(30) : 0)
    ))

    PanelKeyCatcher {
      id: bodyKeyCatcher
      anchors.fill: parent
      enabled: !root.trayMenuOpen && !root.contextMenuOpen
      blocked: shelf.editingGroup >= 0 || filterField.activeFocus
      onCloseRequested: {
        if (edgeTabs.keyActive) edgeTabs.leaveKeys()
        else if (root.filterOpen || root.filterQuery !== "") root.closeFilter()
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (edgeTabs.keyActive) edgeTabs.moveKeys(dx, dy)
        else if (root.drawer) root.moveAppCursor(dx, dy)
      }
      onActivateRequested: function(modifiers) {
        if (edgeTabs.keyActive) { edgeTabs.activateKeys(); return }
        if (!root.drawer || !root.focusedAppId) return
        appRail.activateTile(root.focusedAppId, !!(modifiers & Qt.ShiftModifier))
      }
      onTextKey: function(t) {
        if (!root.drawer) return
        if (t === "t" || t === "T") {
          if (edgeTabs.keyActive) edgeTabs.leaveKeys()
          else if (edgeTabs.enterKeys()) root.appKeyboardActive = false
          return
        }
        edgeTabs.leaveKeys()
        if (t === "/") root.openFilter()
        else if ((t === "m" || t === "M") && root.focusedAppId) appRail.activateTile(root.focusedAppId, true)
        else if ((t === "s" || t === "S") && root.focusedAppId) root.cycleAppPlacement(root.focusedAppId)
      }

      AppRail {
        id: appRail
        x: root.railOnLeft ? 0 : (parent.width - width)
        y: 0
        width: railWidth
        height: parent.height
        visible: root.showAppRail && !root.trayMenuOpen && !root.contextMenuOpen
        groups: root.drawer ? root.displayedLayoutGroups : root.favoriteGroups
        appMap: root.appMap
        pins: root.pinnedIds
        placementFor: root.placementFor
        favoriteAccent: root.pocketAccent
        barAccent: root.onBarAccent
        strings: catalog
        nameFor: root.appName
        iconFor: root.appIcon
        iconAllowsFile: root.appIconAllowsFile
        opensMenuFor: root.opensMenuFor
        foreground: root.foreground
        editable: (root.drawer && !root.filteringApps) || root.favoritesOpen
        showStars: root.drawer
        monochromeIcons: root.monochromeIcons
        onLeft: root.railOnLeft
        focusedId: root.focusedAppId
        keyboardActive: root.drawer && root.appKeyboardActive
        ghostLayer: dragLayer
        onMenuRequested: (app, anchor, mouse) => root.appMenu(app, anchor, mouse)
        onTogglePin: id => root.cycleAppPlacement(id)
        onMoved: (id, group, index) => {
          if (root.favoritesOpen) root.saveFavoriteLayout(Layout.moveItem(root.favoriteGroups, id, group, index))
          else root.saveLayout(Layout.moveItem(root.layoutGroups, id, group, index))
        }
      }

      Item {
        id: mainPane
        readonly property real railReserve: root.showAppRail ? appRail.railWidth : 0
        x: root.railOnLeft ? railReserve : 0
        y: 0
        width: Math.max(0, parent.width - railReserve)
        height: parent.height
        // Keep visible while shelf is hosted so Bar.qml never tears down ModuleSlots.
        visible: (!root.trayMenuOpen && !root.contextMenuOpen) || root.shelfInDrawer
        opacity: (root.trayMenuOpen || root.contextMenuOpen) ? 0 : 1
        enabled: !root.trayMenuOpen && !root.contextMenuOpen

        Column {
          id: mainChrome
          anchors.top: parent.top
          anchors.topMargin: root.mainPad
          anchors.left: parent.left
          anchors.leftMargin: root.mainPad
          anchors.right: parent.right
          anchors.rightMargin: root.mainPad
          spacing: Style.space(6)

          Item {
            id: mainHeader
            width: parent.width
            implicitHeight: Style.space(22)
            height: implicitHeight

            Row {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)
              PocketGlyph {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(14)
                height: width
                source: Qt.resolvedUrl("pocket-glyph-symbolic.svg")
                color: root.foreground
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: catalog.t("title")
                color: root.foreground
                opacity: 0.8
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }

            Row {
              visible: root.drawer
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(4)

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: widgetsBadgeText.implicitWidth + Style.space(10)
                height: Math.max(Style.space(16), widgetsBadgeText.implicitHeight + Style.space(3))
                radius: height / 2
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.16)

                Text {
                  id: widgetsBadgeText
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: catalog.t("widgetsBadge")
                  color: root.foreground
                  opacity: 0.62
                  font.family: root.fontFamily
                  font.pixelSize: Math.max(8, Style.font.caption - 2)
                  font.bold: true
                  font.letterSpacing: 0.5
                  font.capitalization: Font.AllUppercase
                }
              }

              IconAction {
                anchors.verticalCenter: parent.verticalCenter
                glyphText: "\u{F0415}"
                tip: catalog.t("newWidgetGroup")
                onClicked: root.addWidgetGroup()
              }
            }

            IconAction {
              id: allButton
              visible: root.favoritesOpen
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              glyphText: "\u{F003B}"
              tip: root.hasFavorites ? catalog.t("full") : catalog.t("choose")
              onClicked: root.showPage("full")
            }
          }

          TextField {
            id: filterField
            visible: root.drawer && root.filterOpen
            width: parent.width
            foreground: root.foreground
            font.pixelSize: Style.font.bodySmall
            horizontalPadding: Style.space(8)
            verticalPadding: Style.space(4)
            maximumLength: 64
            placeholderText: catalog.t("filterApps")
            text: root.filterQuery
            onTextEdited: {
              root.filterQuery = text
              root.appCursorIndex = 0
              root.appKeyboardActive = true
            }
            onAccepted: {
              if (root.flatVisibleAppIds.length > 0) {
                var target = root.focusedAppId || root.flatVisibleAppIds[0]
                appRail.activateTile(target, false)
              }
            }
            Keys.onEscapePressed: function(event) {
              root.closeFilter()
              event.accepted = true
            }
            Keys.onDownPressed: function(event) {
              root.moveAppCursor(0, 1)
              bodyKeyCatcher.forceActiveFocus()
              event.accepted = true
            }
          }

          Caption {
            visible: root.drawer && root.filterOpen && !root.showTrayApps
            width: parent.width
            text: catalog.t("appsHiddenBySwitch")
            opacity: 0.65
            wrapMode: Text.WordWrap
          }
          Caption {
            visible: root.filteringApps && root.flatVisibleAppIds.length === 0
            width: parent.width
            text: catalog.t("filterEmpty")
            opacity: 0.65
            wrapMode: Text.WordWrap
          }
        }

        Flickable {
          id: body
          // Must stay visible=true while shelf is hosted inside it: Bar.qml's
          // ModuleList tears down all ModuleSlots if effective visible is false.
          anchors.top: mainChrome.bottom
          anchors.topMargin: Style.space(6)
          anchors.left: parent.left
          anchors.leftMargin: root.mainPad
          anchors.right: parent.right
          anchors.rightMargin: root.mainPad
          anchors.bottom: parent.bottom
          anchors.bottomMargin: root.mainPad
          contentWidth: width
          contentHeight: column.implicitHeight
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height
          clip: true
          Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
          WheelScroll { flickable: body; enabled: body.interactive }

          Column {
            id: column
            width: body.width - (body.interactive ? Style.space(8) : 0)
            spacing: Style.space(6)

            Caption {
              visible: !root.drawer && !root.hasFavorites
              width: parent.width
              text: root.pinnedIds.length || Layout.withoutSuite(root.widgetPins).length ? catalog.t("offlineFavorites") : catalog.t("emptyFavorites")
              wrapMode: Text.WordWrap
            }
            Caption {
              visible: root.drawer && !shelf.height
              width: parent.width
              text: catalog.t("emptyWidgets")
              wrapMode: Text.WordWrap
            }
            Flickable {
              id: widgetFlick
              // Must stay visible=true while shelf is hosted inside it: Bar.qml's
              // ModuleList tears down all ModuleSlots if effective visible is false.
              width: parent.width
              height: shelf.height + (contentWidth > width ? Style.space(12) : 0)
              contentWidth: shelf.width
              contentHeight: shelf.height
              interactive: contentWidth > width
              boundsBehavior: Flickable.StopAtBounds
              clip: true
              Controls.ScrollBar.horizontal: Controls.ScrollBar { policy: parent.contentWidth > parent.width ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AlwaysOff }
              Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
            }
          }
        }
      }
    }

    // Right-click context menu on the Pocket Tray bar icon: quick actions,
    // preferences toggles, and per-app manage controls.
    PanelKeyCatcher {
      id: contextKeyCatcher
      anchors.fill: parent
      visible: root.contextMenuOpen
      enabled: root.contextMenuOpen
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: contextMenuLayout
        anchors.fill: parent
        spacing: 0

        component ContextMenuRow: CursorSurface {
          id: ctxRow
          property string glyphText: ""
          property string labelText: ""
          signal triggered()
          width: contextMenuTop.width
          implicitHeight: Style.space(30)
          hasCursor: ctxMouse.containsMouse
          foreground: root.foreground
          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Style.space(6)
            width: Style.space(20)
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: ctxRow.glyphText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            opacity: 0.85
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Style.space(30)
            anchors.right: parent.right
            anchors.rightMargin: Style.space(10)
            textFormat: Text.PlainText
            text: ctxRow.labelText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }
          MouseArea {
            id: ctxMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: ctxRow.triggered()
          }
        }

        component ToggleMenuRow: CursorSurface {
          id: toggleRow
          property string labelText: ""
          property bool checked: false
          signal toggled()
          width: contextMenuTop.width
          implicitHeight: Style.space(30)
          hasCursor: toggleRowMouse.containsMouse
          foreground: root.foreground

          MouseArea {
            id: toggleRowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: toggleRow.toggled()
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Style.space(8)
            anchors.right: rowSwitch.left
            anchors.rightMargin: Style.space(8)
            textFormat: Text.PlainText
            text: toggleRow.labelText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }

          ToggleSwitch {
            id: rowSwitch
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            trackHeight: Style.space(16)
            interactive: false
            cursorRing: false
            checked: toggleRow.checked
            foreground: root.foreground
          }
        }

        Column {
          id: contextMenuTop
          width: contextMenuLayout.width
          spacing: 0

          ContextMenuRow {
            glyphText: "\u{F003B}"
            labelText: catalog.t("openFullTray")
            onTriggered: root.showPage("full")
          }
          ContextMenuRow {
            glyphText: "\u{F0415}"
            labelText: catalog.t("newGroup")
            onTriggered: {
              root.showPage("full")
              root.addGroup()
            }
          }
          ContextMenuRow {
            glyphText: "\u{F0415}"
            labelText: catalog.t("newWidgetGroup")
            onTriggered: {
              root.showPage("full")
              root.addWidgetGroup()
            }
          }

          Item {
            width: contextMenuTop.width
            implicitHeight: Style.space(11)
            PanelSeparator {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(8)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              foreground: root.foreground
            }
          }

          Item {
            width: contextMenuTop.width
            implicitHeight: Style.space(20)
            PanelSectionHeader {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: Style.space(8)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(8)
              text: catalog.t("preferences")
              foreground: root.foreground
              fontFamily: root.fontFamily
              elide: Text.ElideRight
            }
          }

          ToggleMenuRow {
            labelText: catalog.t("showTrayApps")
            checked: root.showTrayApps
            onToggled: root.persistSettings({ showTrayApps: !root.showTrayApps })
          }
          ToggleMenuRow {
            labelText: catalog.t("monochromeIcons")
            checked: root.monochromeIcons
            onToggled: root.persistSettings({ monochromeIcons: !root.monochromeIcons })
          }
          Repeater {
            model: edgeTabs.ids
            ToggleMenuRow {
              required property string modelData
              labelText: catalog.t("suiteOnBar").arg(Layout.suiteApp(modelData).name)
              checked: root.widgetOnTrayIds.includes(modelData)
              onToggled: root.toggleSuiteOnBar(modelData)
            }
          }

          Item {
            width: contextMenuTop.width
            implicitHeight: Style.space(11)
            PanelSeparator {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(8)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              foreground: root.foreground
            }
          }

          Item {
            width: contextMenuTop.width
            implicitHeight: Style.space(22)
            PanelSectionHeader {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: Style.space(8)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(8)
              text: catalog.t("manageApps")
              foreground: root.foreground
              fontFamily: root.fontFamily
              elide: Text.ElideRight
            }
          }
        }

        Flickable {
          id: contextAppsFlick
          width: contextMenuLayout.width
          height: Math.max(0, contextMenuLayout.height - contextMenuTop.implicitHeight)
          contentWidth: width
          contentHeight: contextAppsColumn.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          interactive: contentHeight > height

          Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
          WheelScroll { flickable: contextAppsFlick; stepHeight: Style.space(30) }

          Column {
            id: contextAppsColumn
            width: contextAppsFlick.width - (contextAppsFlick.interactive ? Style.space(8) : 0)
            spacing: Style.space(2)

            Caption {
              visible: root.allEntries.length === 0
              width: parent.width
              leftPadding: Style.space(8)
              rightPadding: Style.space(8)
              topPadding: Style.space(4)
              bottomPadding: Style.space(4)
              text: catalog.t("emptyApps")
              opacity: 0.6
              wrapMode: Text.WordWrap
            }

            Repeater {
              model: root.allEntries
              delegate: Item {
                id: manageRow
                required property var modelData
                readonly property var trayItem: modelData.item
                readonly property string appKey: modelData.key
                readonly property string rawId: modelData.rawId
                readonly property string placement: Layout.placementOf(appKey, rawId, root.pinnedIds, root.onTrayIds)
                readonly property bool isPinned: placement !== Layout.PLACE_TRAY
                readonly property bool isHidden: Layout.listHasKey(root.hiddenIds, appKey, rawId)
                readonly property bool isAutoMenu: Layout.isAyatanaIndicator(trayItem)
                readonly property bool isMenuClick: root.opensMenuFor(trayItem, appKey)
                readonly property bool showMenuToggle: !!trayItem && trayItem.hasMenu && !trayItem.onlyMenu
                width: contextAppsColumn.width
                implicitHeight: Style.space(30)
                opacity: root.showTrayApps ? 1 : 0.45
                enabled: root.showTrayApps

                TrayIcon {
                  id: manageIcon
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(8)
                  width: Style.space(16)
                  height: Style.space(16)
                  icon: root.appIcon(manageRow.trayItem, manageRow.appKey)
                  allowFileSource: root.appIconAllowsFile(manageRow.appKey)
                  foreground: root.foreground
                  opacity: manageRow.isHidden ? 0.45 : 1
                }

                Text {
                  textFormat: Text.PlainText
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: manageIcon.right
                  anchors.leftMargin: Style.space(8)
                  anchors.right: manageActions.left
                  anchors.rightMargin: Style.space(6)
                  text: root.appName(manageRow.trayItem, manageRow.appKey)
                  color: root.foreground
                  opacity: manageRow.isHidden ? 0.5 : 1
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                }

                Row {
                  id: manageActions
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(4)
                  spacing: Style.space(2)

                  IconAction {
                    visible: manageRow.showMenuToggle
                    enabled: root.showTrayApps && !manageRow.isAutoMenu
                    glyphText: "\u{F035C}"
                    active: manageRow.isMenuClick
                    tip: manageRow.isAutoMenu
                      ? catalog.t("menuOnClickAuto")
                      : catalog.t(manageRow.isMenuClick ? "menuOnClickOff" : "menuOnClick")
                    onClicked: root.toggleMenuOnClick(manageRow.appKey)
                  }

                  IconAction {
                    glyphText: manageRow.isHidden ? "\u{F06D1}" : "\u{F06D0}"
                    active: manageRow.isHidden
                    tip: catalog.t(manageRow.isHidden ? "show" : "hide")
                    onClicked: root.toggleHidden(manageRow.appKey)
                  }

                  IconAction {
                    glyphText: manageRow.isPinned ? "★" : "☆"
                    active: manageRow.isPinned
                    activeColor: {
                      var c = manageRow.placement === Layout.PLACE_BAR ? root.onBarAccent : root.pocketAccent
                      return AccentInk.ink(c, Commons.Color.popups.background)
                    }
                    tip: catalog.t(manageRow.placement === Layout.PLACE_BAR ? "placeOnBarNext"
                      : (manageRow.placement === Layout.PLACE_FAVORITE ? "placeFavoriteNext" : "star"))
                    onClicked: root.cycleAppPlacement(manageRow.appKey)
                  }
                }
              }
            }
          }
        }
      }
    }

    // Inline tray app context menu: rendered inside this WidgetDrawer rather
    // than a competing PopupCard so HyprlandFocusGrab and WlrLayer.Overlay
    // never race and dismiss the menu when right-clicking a tray app icon.
    PanelKeyCatcher {
      id: menuKeyCatcher
      anchors.fill: parent
      visible: root.trayMenuOpen
      enabled: root.trayMenuOpen
      onCloseRequested: {
        if (root.submenuDepth > 0) {
          trayMenuFlick.contentY = 0
          root.leaveSubmenu()
        } else {
          root.close()
        }
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.moveMenuCursor(dy)
        else if (dx < 0) {
          trayMenuFlick.contentY = 0
          if (root.submenuDepth > 0) root.leaveSubmenu()
          else root.showPage(root.menuReturnPage)
        } else if (dx > 0) {
          root.activateMenuCursor(true)
        }
      }
      onActivateRequested: root.activateMenuCursor(false)

      Column {
        id: trayMenuLayout
        anchors.fill: parent
        spacing: 0

        Column {
          id: menuHeader
          width: trayMenuLayout.width
          spacing: 0

          Item {
            id: menuBackRow
            width: menuHeader.width
            implicitHeight: Style.space(30)

            Rectangle {
              anchors.fill: parent
              radius: Math.max(2, Style.cornerRadius)
              color: backMouse.containsMouse ? Style.hoverFillFor(root.foreground, root.foreground) : "transparent"
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              width: Style.space(22)
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              // Back points against the reading direction.
              text: Commons.I18n.rightToLeft ? "\u203a" : "\u2039"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            TrayIcon {
              id: menuAppIcon
              visible: root.submenuDepth === 0 && !!root.activeTrayItem && String(root.appIcon(root.activeTrayItem, root.activeTrayKey) || "") !== ""
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: Style.space(24)
              width: Style.space(16)
              height: Style.space(16)
              icon: root.activeTrayItem ? root.appIcon(root.activeTrayItem, root.activeTrayKey) : ""
              allowFileSource: root.appIconAllowsFile(root.activeTrayKey)
              foreground: root.foreground
            }

            Text {
              textFormat: Text.PlainText
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: menuAppIcon.visible ? Style.space(46) : Style.space(28)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(10)
              text: root.submenuDepth > 0
                ? root.currentTitle
                : (root.activeTrayItem ? root.appName(root.activeTrayItem, root.activeTrayKey) : "")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              font.bold: root.submenuDepth === 0
              elide: Text.ElideRight
            }

            MouseArea {
              id: backMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (root.menuLevelSettling) return
                trayMenuFlick.contentY = 0
                if (root.submenuDepth > 0) root.leaveSubmenu()
                else root.showPage(root.menuReturnPage)
              }
            }
          }

          Item {
            width: menuHeader.width
            implicitHeight: Style.space(11)

            PanelSeparator {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              foreground: root.foreground
            }
          }
        }

        Flickable {
          id: trayMenuFlick
          width: trayMenuLayout.width
          height: Math.max(0, trayMenuLayout.height - menuHeader.implicitHeight)
          contentWidth: width
          contentHeight: trayMenuColumn.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          interactive: contentHeight > height

          Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }

          WheelScroll {
            flickable: trayMenuFlick
            stepHeight: Style.space(30)
          }

          Column {
            id: trayMenuColumn
            width: trayMenuFlick.width
            spacing: 0

            Repeater {
              id: trayMenuRepeater
              model: root.currentChildren

              delegate: Item {
                id: menuRow
                required property var modelData
                required property int index

                readonly property string rowText: Layout.clampText(modelData.text, Layout.MAX_LABEL_CHARS, false)
                readonly property string activeTitle: root.activeTrayItem ? String(root.activeTrayItem.title || root.activeTrayItem.id || "") : ""
                // Both only ever describe the root menu; inside a submenu the first
                // rows are real entries and must not be swallowed.
                readonly property bool atRoot: root.submenuDepth === 0
                readonly property bool rootTitleEntry: atRoot && index === 0 && modelData.hasChildren && rowText.toLowerCase() === activeTitle.toLowerCase()
                readonly property bool leadingSeparator: atRoot && modelData.isSeparator && index <= 1
                readonly property bool hiddenRow: rootTitleEntry || leadingSeparator
                readonly property bool actionable: !hiddenRow && !modelData.isSeparator && modelData.enabled
                readonly property bool focused: root.menuCursorIndex === index && actionable

                visible: !hiddenRow
                width: trayMenuColumn.width
                implicitHeight: hiddenRow ? 0 : (modelData.isSeparator ? Style.space(11) : Style.space(30))
                opacity: modelData.enabled ? 1.0 : 0.45

                PanelSeparator {
                  visible: menuRow.modelData.isSeparator
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(10)
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  foreground: root.foreground
                }

                Rectangle {
                  visible: !menuRow.modelData.isSeparator
                  anchors.fill: parent
                  radius: Math.max(2, Style.cornerRadius)
                  color: (rowMouse.containsMouse || menuRow.focused) && menuRow.modelData.enabled
                    ? Style.hoverFillFor(root.foreground, menuRow.focused ? Commons.Color.accent : root.foreground)
                    : "transparent"
                }

                Text {
                  textFormat: Text.PlainText
                  visible: !menuRow.modelData.isSeparator && menuRow.modelData.buttonType !== QsMenuButtonType.None
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  width: Style.space(22)
                  horizontalAlignment: Text.AlignHCenter
                  text: menuRow.modelData.checkState === Qt.Checked ? "\uf00c" : ""
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                Image {
                  id: menuIcon
                  readonly property string safeIcon: Layout.safeAppIconSource(menuRow.modelData.icon)
                  visible: !menuRow.modelData.isSeparator && safeIcon !== ""
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(24)
                  width: Style.space(16)
                  height: Style.space(16)
                  fillMode: Image.PreserveAspectFit
                  // Decode at physical pixels: IconImage uses the logical size,
                  // which leaves PNG icons upscaled and blurry on HiDPI displays.
                  sourceSize.width: Math.max(1, Math.round(width * Screen.devicePixelRatio))
                  sourceSize.height: Math.max(1, Math.round(height * Screen.devicePixelRatio))
                  source: safeIcon
                }

                Text {
                  textFormat: Text.PlainText
                  visible: !menuRow.modelData.isSeparator
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  anchors.leftMargin: menuIcon.visible ? Style.space(46) : Style.space(28)
                  anchors.right: submenuGlyph.left
                  anchors.rightMargin: Style.space(8)
                  text: menuRow.rowText
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                }

                Text {
                  id: submenuGlyph
                  visible: !menuRow.modelData.isSeparator && menuRow.modelData.hasChildren
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(10)
                  textFormat: Text.PlainText
                  text: Commons.I18n.rightToLeft ? "\u2039" : "\u203a"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                MouseArea {
                  id: rowMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  enabled: !menuRow.modelData.isSeparator && menuRow.modelData.enabled
                  cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                  onEntered: if (menuRow.actionable) root.menuCursorIndex = menuRow.index
                  onClicked: root.triggerMenuRow(menuRow.modelData, menuRow.rowText)
                }
              }
            }
          }
        }
      }
    }

    // The drag ghost lives here, above the scrolling card so it isn't clipped.
    Item {
      id: dragLayer
      anchors.fill: parent
      z: 10
    }
  }

  function triggerMenuRow(entry, rowText) {
    if (!entry || root.menuLevelSettling) return
    if (entry.hasChildren) {
      trayMenuFlick.contentY = 0
      root.enterSubmenu(entry, rowText)
    } else {
      entry.triggered()
      root.close()
    }
  }

  function moveMenuCursor(delta) {
    var count = trayMenuRepeater.count
    if (count <= 0) return
    var step = delta < 0 ? -1 : 1
    var start = menuCursorIndex < 0 ? (step > 0 ? -1 : count) : menuCursorIndex
    for (var tried = 0; tried < count; tried++) {
      var idx = (start + step * (tried + 1) + count) % count
      var row = trayMenuRepeater.itemAt(idx)
      if (row && row.actionable) {
        menuCursorIndex = idx
        var top = row.y
        var bottom = row.y + row.height
        if (top < trayMenuFlick.contentY) trayMenuFlick.contentY = top
        else if (bottom > trayMenuFlick.contentY + trayMenuFlick.height)
          trayMenuFlick.contentY = Math.max(0, bottom - trayMenuFlick.height)
        return
      }
    }
  }

  function activateMenuCursor(submenuOnly) {
    if (menuCursorIndex < 0 || menuCursorIndex >= trayMenuRepeater.count) return
    var row = trayMenuRepeater.itemAt(menuCursorIndex)
    if (!row || !row.actionable) return
    if (submenuOnly && !row.modelData.hasChildren) return
    triggerMenuRow(row.modelData, row.rowText)
  }

  // Submenu drill-down state. QsMenuEntry.display() renders a *platform* menu,
  // which Quickshell refuses unless the shell root sets `//@ pragma
  // UseQApplication` - omarchy's shell.qml does not, so every submenu click was
  // a silent no-op and apps whose whole UI is submenus were unusable.
  // QsMenuEntry inherits QsMenuHandle, so a child entry can feed a nested
  // QsMenuOpener and render inside this popup instead of going through the
  // platform. Each level keeps its own live opener.
  property var submenuStack: []
  readonly property int submenuDepth: submenuStack.length
  readonly property string currentTitle: submenuDepth > 0 ? submenuStack[submenuDepth - 1].title : ""
  readonly property var currentChildren: {
    var model = submenuDepth > 0
      ? submenuStack[submenuDepth - 1].opener.children
      : trayMenuOpener.children
    return model && model.values ? Layout.asList(model.values, Layout.MAX_MENU_ITEMS) : []
  }

  // Changing level rebuilds the row delegates synchronously; ignore clicks for
  // a beat after each level change so a double-click cannot fire the next level.
  property bool menuLevelSettling: false

  Component {
    id: submenuOpenerComponent
    QsMenuOpener {}
  }

  Timer {
    id: menuLevelSettleTimer
    interval: 250
    onTriggered: root.menuLevelSettling = false
  }

  function settleMenuLevel() {
    menuLevelSettling = true
    menuLevelSettleTimer.restart()
  }

  function resetTrayMenu() {
    menuLevelSettling = false
    menuLevelSettleTimer.stop()
    menuCursorIndex = -1
    trayMenuFlick.contentY = 0
    var openers = submenuStack
    submenuStack = []
    for (var i = openers.length - 1; i >= 0; i--) openers[i].opener.destroy()
  }

  function enterSubmenu(entry, title) {
    if (!entry || submenuStack.length >= Layout.MAX_MENU_DEPTH) return
    var opener = submenuOpenerComponent.createObject(root, { menu: entry })
    if (!opener) return
    var stack = submenuStack.slice()
    stack.push({ opener: opener, title: Layout.clampText(title, Layout.MAX_LABEL_CHARS, false) })
    submenuStack = stack
    menuCursorIndex = -1
    settleMenuLevel()
  }

  function leaveSubmenu() {
    if (submenuStack.length === 0) return
    var stack = submenuStack.slice()
    var top = stack.pop()
    submenuStack = stack
    top.opener.destroy()
    menuCursorIndex = -1
    settleMenuLevel()
  }

  QsMenuOpener {
    id: trayMenuOpener
    menu: root.activeTrayItem ? root.activeTrayItem.menu : null
  }
}
