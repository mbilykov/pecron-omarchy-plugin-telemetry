pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons

// The panel's keyboard cursor and the ring that marks it. The cursor walks
// the stops of whatever page shows, found afresh on every key so folded
// blocks and hidden rows need no bookkeeping. Laid inside the page's
// Flickable, so the ring scrolls with the page.
//
// A stop is any visible, enabled item that declares `keyStop: true`. It may
// also have:
//   keyActivate()  what Enter and Space do; without it, clicked() is emitted
//   keyAdjust(dx)  Left and Right; true when it used the key, else the
//                  cursor moves sideways along the row
//   keyHome        where the cursor starts on its page
//   keyTyping      a text field: it takes the keyboard while it has the cursor
//   keyRingX, keyRingY  how far the ring stands off the item, for items
//                  with no border of their own
//   keyOwnRing     it marks the cursor itself, through hasCursor
//   keyAnchor      the part of it that places it among the rows, for a
//                  stop that holds others, like an open box
//   hasCursor      set while it has the cursor, for its own hover look
Item {
  id: nav
  // The page's content item; the stops are looked for under it.
  required property Item scope
  // The stop under the cursor, or null. Set it with place().
  property Item current: null
  // The ring shows once a key moved the cursor, until the panel closes.
  property bool shown: false
  // The column the cursor keeps to while it moves up and down.
  property real column: -1
  // Where the cursor was, so it lands nearby when its stop goes away.
  property rect lastRect: Qt.rect(0, 0, 0, 0)

  // The cursor reached another stop: the panel scrolls it into view, and
  // gives the keyboard to a text field or takes it back.
  signal moved(Item item)

  anchors.fill: parent
  z: 100

  function isStop(item) {
    return item.keyStop === true && item.visible && item.enabled && item.width > 0 && item.height > 0
  }

  function collect(item, found) {
    var kids = item.children
    for (let i = 0; i < kids.length; i++) {
      let kid = kids[i]
      if (!kid.visible || kid === nav) continue
      if (nav.isStop(kid)) found.push(kid)
      nav.collect(kid, found)
    }
    return found
  }

  function rectOf(item) {
    return item.mapToItem(nav.scope, 0, 0, item.width, item.height)
  }

  // Each stop with its place on the page, top to bottom, left to right.
  function stops() {
    var list = nav.collect(nav.scope, []).map(function(item) {
      var r = nav.rectOf(item.keyAnchor || item)
      return { item: item, x: r.x, y: r.y, w: r.width, h: r.height, cx: r.x + r.width / 2, cy: r.y + r.height / 2 }
    })
    list.sort(function(a, b) { return nav.sameRow(a, b) ? a.x - b.x : a.y - b.y })
    return list
  }

  function sameRow(a, b) {
    return (a.cy >= b.y && a.cy <= b.y + b.h) || (b.cy >= a.y && b.cy <= a.y + a.h)
  }

  function find(list, item) {
    for (let i = 0; i < list.length; i++) if (list[i].item === item) return list[i]
    return null
  }

  function home(list) {
    for (let i = 0; i < list.length; i++) if (list[i].item.keyHome === true) return list[i]
    return list.length > 0 ? list[0] : null
  }

  // The stop nearest where the cursor was.
  function nearest(list) {
    var cx = nav.lastRect.x + nav.lastRect.width / 2
    var cy = nav.lastRect.y + nav.lastRect.height / 2
    var best = null
    var bestDistance = Infinity
    for (let i = 0; i < list.length; i++) {
      let d = Math.abs(list[i].cy - cy) * 4 + Math.abs(list[i].cx - cx)
      if (d < bestDistance) {
        best = list[i]
        bestDistance = d
      }
    }
    return best
  }

  // The stop the cursor is on, or where it starts or lands once its own
  // stop went away.
  function anchorStop(list) {
    var here = nav.current ? nav.find(list, nav.current) : null
    if (here) return here
    if (nav.current === null && nav.lastRect.width === 0) return nav.home(list)
    return nav.nearest(list) || nav.home(list)
  }

  function place(item, keepColumn) {
    if (nav.current === item) return
    if (nav.current && "hasCursor" in nav.current) nav.current.hasCursor = false
    nav.current = item
    if (item) {
      if ("hasCursor" in item) item.hasCursor = true
      nav.lastRect = nav.rectOf(item.keyAnchor || item)
      if (!keepColumn) nav.column = nav.lastRect.x + nav.lastRect.width / 2
    }
    nav.moved(item)
    nav.updateRing()
  }

  // Back to no cursor, as the panel opens.
  function reset() {
    nav.place(null)
    nav.shown = false
    nav.column = -1
    nav.lastRect = Qt.rect(0, 0, 0, 0)
  }

  // Another page shows: the cursor goes to the given stop, or where that
  // page starts. It stays shown if it was.
  function jump(item) {
    nav.place(null)
    nav.column = -1
    nav.lastRect = Qt.rect(0, 0, 0, 0)
    // The page's own visibility follows in the same change; look after it.
    Qt.callLater(function() {
      if (nav.current !== null) return
      var list = nav.stops()
      var stop = (item && nav.find(list, item)) || (nav.shown ? nav.home(list) : null)
      if (stop) nav.place(stop.item)
    })
  }

  // The first key only shows the cursor where it starts, and a key after
  // its stop went away only lands it nearby. Else the list of stops and the
  // one under the cursor, for the key to act on.
  function wake() {
    var list = nav.stops()
    var stop = nav.anchorStop(list)
    var waking = !nav.shown
    var landing = stop !== null && stop.item !== nav.current
    nav.shown = true
    if (landing) nav.place(stop.item)
    else nav.updateRing()
    return waking || landing ? null : { list: list, stop: stop }
  }

  // Up and Down go to the next row of stops, to the one nearest the column
  // the cursor keeps; Left and Right go along the row, unless the stop uses
  // them itself.
  function move(dx, dy) {
    var state = nav.wake()
    if (!state || !state.stop) return
    var list = state.list
    var cur = state.stop

    if (dx !== 0) {
      if (typeof cur.item.keyAdjust === "function" && cur.item.keyAdjust(dx)) return
      let side = null
      for (let i = 0; i < list.length; i++) {
        let s = list[i]
        if (s === cur || !nav.sameRow(s, cur) || (dx > 0 ? s.cx <= cur.cx : s.cx >= cur.cx)) continue
        if (!side || Math.abs(s.cx - cur.cx) < Math.abs(side.cx - cur.cx)) side = s
      }
      if (side) nav.place(side.item)
      return
    }

    // The nearest row past the cursor's, then the stop on it nearest the column.
    var row = null
    for (let j = 0; j < list.length; j++) {
      let t = list[j]
      if (nav.sameRow(t, cur) || (dy > 0 ? t.cy <= cur.cy : t.cy >= cur.cy)) continue
      if (!row || (dy > 0 ? t.y < row.y : t.y + t.h > row.y + row.h)) row = t
    }
    if (!row) return
    var column = nav.column >= 0 ? nav.column : cur.cx
    var best = row
    for (let k = 0; k < list.length; k++) {
      let u = list[k]
      if (nav.sameRow(u, row) && Math.abs(u.cx - column) < Math.abs(best.cx - column)) best = u
    }
    nav.place(best.item, true)
  }

  function activate() {
    var state = nav.wake()
    if (!state || !state.stop) return
    var item = state.stop.item
    if (typeof item.keyActivate === "function") item.keyActivate()
    else if (typeof item.clicked === "function") item.clicked()
  }

  // The ring follows its stop as the page reflows: a block opens above it,
  // a reading wraps onto another line.
  function updateRing() {
    var item = nav.current
    if (!item || !nav.shown || !item.visible || item.keyOwnRing === true) {
      ring.visible = false
      return
    }
    var r = item.mapToItem(nav, 0, 0, item.width, item.height)
    var ox = item.keyRingX || 0
    var oy = item.keyRingY || 0
    ring.x = r.x - ox
    ring.y = r.y - oy
    ring.width = r.width + ox * 2
    ring.height = r.height + oy * 2
    ring.radius = typeof item.radius === "number" && item.radius > 0 ? item.radius + Math.max(ox, oy) : 0
    ring.visible = true
  }

  Timer {
    interval: 150
    repeat: true
    running: nav.shown && nav.current !== null
    onTriggered: nav.updateRing()
  }

  // In the theme's accent, twice the normal border, as the shutdown dialog
  // marks its cursor.
  Rectangle {
    id: ring
    visible: false
    color: "transparent"
    border.width: Math.max(2, Style.normalBorderWidth * 2)
    border.color: Commons.Color.accent
  }
}
