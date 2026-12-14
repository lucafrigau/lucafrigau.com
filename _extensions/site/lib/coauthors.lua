-- Co-author network ({{< coauthor-network >}}, Publications page): a circle
-- for each person who has written at least one publication with the site's
-- author, and a line between two people who are co-authors of the same
-- publication. The site's author is not drawn: they would be linked to every
-- circle. Entries without the site's author are left out.
--
-- The figure is drawn when the site is built, from the BibTeX file:
--   1. a force-directed layout: the circles push each other away, the lines
--      pull them together (more strongly with more joint publications) and a
--      weak pull keeps everything near the centre. It starts from fixed
--      positions and uses only arithmetic and square roots, whose results are
--      the same on every computer: the same file always gives the same figure;
--   2. circles that overlap are pushed apart;
--   3. the names of the people with three or more joint publications, next to
--      their circles, where they cover no other name and no circle, and are
--      nearer to their own circle than to any other circle with a name (see
--      place() for the exceptions). A name with no room is left out of the
--      drawing (the shortcode warns about it): it is still in the circle's
--      tooltip and in the list below the figure. The names of the people with
--      ten or more joint publications are always drawn.
-- The parameters (strength of the forces, starting spiral, positions tried
-- for the names) were chosen by drawing the figure from the site's data and
-- from variants of it (one publication fewer, one or two more), so that the
-- names find room in all of them.
-- Colours come from CSS classes (assets/scss/theme.scss). The script
-- assets/js/coauthor-network.js highlights, under the pointer, a circle, the
-- people linked to it and their lines.

return function(util)
  local M = {}

  -- Size of the drawing in viewBox units (about pixels on a wide screen) and
  -- margins kept around the circles for the names.
  local W, H, MX, MY = 760, 540, 64, 30
  local ITERATIONS = 600
  local NBSP = "\u{00A0}"

  -- Names: font size and average width of a character, in viewBox units, for
  -- the people with ten or more joint publications (core) and for those with
  -- three to nine (regular). Widths measured on the site's font (Source Sans 3)
  -- with a margin, so that another font does not make the names collide.
  local SIZE = { core = 14, reg = 12 }
  local CHAR = { core = 7.2, reg = 6.6 }

  local function fmt(x)
    return (string.format("%.1f", x):gsub("%.0$", ""))
  end

  -- Lua compares strings in the order of the computer's locale: compare
  -- bytes instead, so that the order is the same everywhere.
  local function before(a, b)
    for i = 1, math.min(#a, #b) do
      local x, y = a:byte(i), b:byte(i)
      if x ~= y then return x < y end
    end
    return #a < #b
  end

  local function plain(name)
    return (name:gsub(NBSP, " "))
  end

  local function plural(n, one, many)
    return n .. " " .. (n == 1 and one or many)
  end

  local function tier(n)
    return n >= 10 and "core" or (n >= 3 and "reg" or "occ")
  end

  local function radius(n)
    if n >= 10 then return 5 + 1.6 * math.sqrt(n) end
    if n >= 3 then return 4 + 1.15 * math.sqrt(n) end
    return 3
  end

  -- The co-authors (sorted by number of joint publications, then by name),
  -- the groups of co-authors of each joint publication, and the number of
  -- publications without co-authors. aliases: name -> name of the same person,
  -- written with plain spaces as on the site ("S. Vullo" -> "S. S. Vullo").
  local function collect(entries, aliases)
    local people, by_key, groups, solo = {}, {}, {}, 0
    for _, e in ipairs(entries) do
      local mine = false
      for _, p in ipairs(e.people or {}) do
        if p.me then mine = true end
      end
      if mine then
        local here, seen = {}, {}
        for _, p in ipairs(e.people) do
          if not p.me then
            local k = plain(p.name)
            k = aliases[k] or k
            if not seen[k] then
              seen[k] = true
              local person = by_key[k]
              if not person then
                person = { key = k, name = p.name, family = p.family, works = {} }
                by_key[k] = person
                table.insert(people, person)
              elseif plain(p.name) == k then
                -- The name the aliases point to, as written in the file.
                person.name, person.family = p.name, p.family
              end
              table.insert(person.works, e)
              table.insert(here, person)
            end
          end
        end
        if #here == 0 then solo = solo + 1 else table.insert(groups, here) end
      end
    end
    table.sort(people, function(a, b)
      if #a.works ~= #b.works then return #a.works > #b.works end
      return before(a.key, b.key)
    end)
    for i, p in ipairs(people) do
      p.index, p.first, p.last = i, nil, nil
      for _, e in ipairs(p.works) do
        if e.year and e.year > 0 then
          p.first = math.min(p.first or e.year, e.year)
          p.last = math.max(p.last or e.year, e.year)
        end
      end
    end
    return people, groups, solo
  end

  -- Lines between co-authors of the same publication: { i, j, w = number of
  -- joint publications }, i < j, sorted.
  local function connect(groups, n)
    local by_pair, links = {}, {}
    for _, here in ipairs(groups) do
      for a = 1, #here - 1 do
        for b = a + 1, #here do
          local i, j = here[a].index, here[b].index
          if i > j then i, j = j, i end
          local id = i * (n + 1) + j
          if by_pair[id] then
            by_pair[id].w = by_pair[id].w + 1
          else
            by_pair[id] = { i, j, w = 1 }
            table.insert(links, by_pair[id])
          end
        end
      end
    end
    table.sort(links, function(p, q)
      if p[1] ~= q[1] then return p[1] < q[1] end
      return p[2] < q[2]
    end)
    return links
  end

  -- Force-directed layout (Fruchterman and Reingold, with a pull towards the
  -- centre, stronger for people with few links so that small groups stay
  -- near the others). Positions in arbitrary units around 0.
  local function layout(n, links)
    local x, y, degree = {}, {}, {}
    -- Start on a sunflower spiral, the people with more joint publications in
    -- the middle. The golden angle is turned by multiplying by its cosine and
    -- sine, written as numbers (sin and cos may differ in the last digit from
    -- one computer to another).
    local c, s = -0.73736887807831963, 0.67549029426152365
    local ux, uy = 1, 0
    for i = 1, n do
      local r = 0.05 * math.sqrt(i - 0.5)
      x[i], y[i], degree[i] = r * ux, r * uy, 0
      ux, uy = ux * c - uy * s, ux * s + uy * c
    end
    for _, l in ipairs(links) do
      degree[l[1]], degree[l[2]] = degree[l[1]] + 1, degree[l[2]] + 1
      -- 0.6 + 0.4 log(1 + w), rounded so that it does not depend on the
      -- computer's logarithm.
      l.pull = 0.6 + 0.4 * math.floor(math.log(1 + l.w) * 1e6 + 0.5) / 1e6
    end
    local k, t = 0.16, 0.12
    local kk = k * k
    local dx, dy = {}, {}
    for _ = 1, ITERATIONS do
      for i = 1, n do dx[i], dy[i] = 0, 0 end
      for i = 1, n - 1 do
        local xi, yi = x[i], y[i]
        for j = i + 1, n do
          local ex, ey = xi - x[j], yi - y[j]
          local f = kk / (ex * ex + ey * ey + 1e-9)
          dx[i], dy[i] = dx[i] + ex * f, dy[i] + ey * f
          dx[j], dy[j] = dx[j] - ex * f, dy[j] - ey * f
        end
      end
      for _, l in ipairs(links) do
        local a, b = l[1], l[2]
        local ex, ey = x[a] - x[b], y[a] - y[b]
        local f = math.sqrt(ex * ex + ey * ey) * l.pull / k
        dx[a], dy[a] = dx[a] - ex * f, dy[a] - ey * f
        dx[b], dy[b] = dx[b] + ex * f, dy[b] + ey * f
      end
      for i = 1, n do
        local g = degree[i] < 4 and 2.4 or 1.2
        local ex, ey = dx[i] - x[i] * g, dy[i] - y[i] * g
        local d = math.sqrt(ex * ex + ey * ey) + 1e-9
        local step = math.min(d, t)
        x[i], y[i] = x[i] + ex / d * step, y[i] + ey / d * step
      end
      t = math.max(0.004, t * 0.993)
    end
    return x, y
  end

  -- Layout -> drawing coordinates, then circles pushed apart (2 units between
  -- them) and kept inside the drawing.
  local function fit(x, y, r)
    local n = #x
    local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
    for i = 1, n do
      x0, x1 = math.min(x0, x[i]), math.max(x1, x[i])
      y0, y1 = math.min(y0, y[i]), math.max(y1, y[i])
    end
    local sx = x1 > x0 and (W - 2 * MX) / (x1 - x0) or 0
    local sy = y1 > y0 and (H - 2 * MY) / (y1 - y0) or 0
    local px, py = {}, {}
    for i = 1, n do
      px[i] = sx > 0 and MX + (x[i] - x0) * sx or W / 2
      py[i] = sy > 0 and MY + (y[i] - y0) * sy or H / 2
    end
    for _ = 1, 200 do
      local moved = false
      for i = 1, n - 1 do
        for j = i + 1, n do
          local ex, ey = px[j] - px[i], py[j] - py[i]
          local need = r[i] + r[j] + 2
          local d2 = ex * ex + ey * ey
          if d2 < need * need then
            local d = math.sqrt(d2)
            if d < 1e-6 then ex, ey, d = 1, 0, 1 end
            local push = (need - d) / 2 + 0.01
            px[i], py[i] = px[i] - ex / d * push, py[i] - ey / d * push
            px[j], py[j] = px[j] + ex / d * push, py[j] + ey / d * push
            moved = true
          end
        end
      end
      for i = 1, n do
        px[i] = math.max(r[i] + 2, math.min(W - r[i] - 2, px[i]))
        py[i] = math.max(r[i] + 2, math.min(H - r[i] - 2, py[i]))
      end
      if not moved then break end
    end
    -- Rounded as they are written in the page.
    for i = 1, n do
      px[i], py[i] = tonumber(fmt(px[i])), tonumber(fmt(py[i]))
    end
    return px, py
  end

  local function overlap(a, b)
    return a[1] < b[3] and b[1] < a[3] and a[2] < b[4] and b[2] < a[4]
  end

  -- Distance from a box to the edge of a circle (negative inside).
  local function gap_to(box, cx, cy, r)
    local nx = math.max(box[1], math.min(cx, box[3]))
    local ny = math.max(box[2], math.min(cy, box[4]))
    local ex, ey = cx - nx, cy - ny
    return math.sqrt(ex * ex + ey * ey) - r
  end

  -- Directions around a circle in which a name is tried, in order of
  -- preference: right, left, above, below, the diagonals, then in between.
  local DIRS = {
    { 1, 0 }, { -1, 0 }, { 0, -1 }, { 0, 1 },
    { 0.7071, -0.7071 }, { -0.7071, -0.7071 }, { 0.7071, 0.7071 }, { -0.7071, 0.7071 },
    { 0.9239, -0.3827 }, { -0.9239, -0.3827 }, { 0.9239, 0.3827 }, { -0.9239, 0.3827 },
    { 0.3827, -0.9239 }, { -0.3827, -0.9239 }, { 0.3827, 0.9239 }, { -0.3827, 0.9239 },
  }

  -- Names of the people with three or more joint publications, most joint
  -- publications first. Positions are tried in the directions above, at
  -- increasing distance from the circle. A name must stay in the drawing and
  -- cover no other name and no circle with a name. It should also be nearer
  -- to its own circle than to any other circle with a name, and cover no
  -- small circle (one or two joint publications): the first position that
  -- does both is taken. Otherwise the name takes the position nearer to its
  -- own circle that covers the fewest small circles, if it covers only one
  -- (the small circles are drawn over the names, so it stays visible). A name
  -- with ten or more joint publications is always drawn: failing all that, at
  -- the position nearer to its own circle that covers the fewest small
  -- circles, or, if no position is nearer to its own circle, at the one that
  -- covers the fewest. Any other name is left out.
  local function place(people, px, py, r)
    local placed, boxes, missing = {}, {}, {}
    for i, p in ipairs(people) do
      local t = tier(#p.works)
      if t ~= "occ" then
        local size = SIZE[t]
        local w = utf8.len(plain(p.name)) * CHAR[t] + 3
        local up, down = 0.76 * size, 0.26 * size
        local first, near, near_cover, any, any_cover
        for _, gap in ipairs({ 2, 4, 7, 11, 16, 22, 29, 37 }) do
          local d = r[i] + gap
          for _, u in ipairs(DIRS) do
            local ax, ay = px[i] + u[1] * d, py[i] + u[2] * d
            local anchor = u[1] > 0.2 and "start" or (u[1] < -0.2 and "end" or "middle")
            local left = anchor == "start" and ax or (anchor == "end" and ax - w or ax - w / 2)
            local top = u[2] < -0.2 and ay - up - down or (u[2] > 0.2 and ay or ay - (up + down) / 2)
            local box = { left, top, left + w, top + up + down }
            local ok = box[1] >= 2 and box[3] <= W - 2 and box[2] >= 2 and box[4] <= H - 2
            for _, b in ipairs(boxes) do
              if not ok then break end
              if overlap(box, b) then ok = false end
            end
            local own, cover, clear = gap_to(box, px[i], py[i], r[i]), 0, true
            for j = 1, #people do
              if not ok then break end
              if j ~= i then
                local named = tier(#people[j].works) ~= "occ"
                local g = gap_to(box, px[j], py[j], r[j])
                if g < 1 then
                  if named then ok = false else cover = cover + 1 end
                elseif named and g <= own + 2 then
                  clear = false
                end
              end
            end
            if ok then
              local x = anchor == "start" and left + 1.5 or (anchor == "end" and left + w - 1.5 or left + w / 2)
              local cand = { i = i, x = x, y = top + up, anchor = anchor, tier = t, box = box }
              if clear and cover == 0 then
                first = cand
                break
              end
              if clear and (not near or cover < near_cover) then near, near_cover = cand, cover end
              if not any or cover < any_cover then any, any_cover = cand, cover end
            end
          end
          if first then break end
        end
        local chosen = first or (near and near_cover <= 1 and near) or (t == "core" and (near or any))
        if chosen then
          table.insert(boxes, chosen.box)
          table.insert(placed, chosen)
        else
          table.insert(missing, p.name)
        end
      end
    end
    return placed, missing
  end

  local function years(p)
    if not p.first then return "" end
    return p.first == p.last and tostring(p.first) or (p.first .. "–" .. p.last)
  end

  local function joint(n)
    return plural(n, "joint publication", "joint publications")
  end

  -- entries: from bib.load(); opts.aliases: see collect().
  -- Returns the HTML of the figure ("" without co-authors) and the names that
  -- found no room in the drawing.
  function M.network(entries, opts)
    local people, groups, solo = collect(entries, (opts or {}).aliases or {})
    local n = #people
    if n == 0 then return "", {} end
    local links = connect(groups, n)
    local r = {}
    for i, p in ipairs(people) do r[i] = radius(#p.works) end
    local lx, ly = layout(n, links)
    local px, py = fit(lx, ly, r)
    local labels, missing = place(people, px, py, r)

    local svg = { '<svg class="coauthor-net" viewBox="0 0 ' .. W .. " " .. H .. '" role="img" aria-label="'
      .. util.escape("Network of " .. plural(n, "co-author", "co-authors") .. ", linked when they are co-authors"
        .. " of the same publication. The list below gives the names and the number of joint publications.")
      .. '">' }
    -- Lines: the fewest joint publications first, so that the strongest links
    -- are drawn on top.
    local order = {}
    for i = 1, #links do order[i] = i end
    table.sort(order, function(a, b)
      if links[a].w ~= links[b].w then return links[a].w < links[b].w end
      return a < b
    end)
    table.insert(svg, '<g class="cn-links">')
    for _, k in ipairs(order) do
      local l = links[k]
      table.insert(svg, '<line class="cn-link" data-a="' .. l[1] .. '" data-b="' .. l[2] .. '" x1="' .. fmt(px[l[1]])
        .. '" y1="' .. fmt(py[l[1]]) .. '" x2="' .. fmt(px[l[2]]) .. '" y2="' .. fmt(py[l[2]])
        .. '" stroke-width="' .. fmt(math.min(3, 0.6 + 0.35 * l.w)) .. '" stroke-opacity="'
        .. string.format("%.2f", math.min(0.55, 0.12 + 0.07 * l.w)) .. '"/>')
    end
    table.insert(svg, "</g>")
    -- Circles: the circles with a name (the most joint publications last, on
    -- top), the names, then the small circles, which a name may touch.
    local function nodes(from, to)
      table.insert(svg, '<g class="cn-nodes">')
      for i = to, from, -1 do
        local p = people[i]
        table.insert(svg, '<g class="cn-node" data-i="' .. i .. '"><circle class="cn-hit" cx="' .. fmt(px[i])
          .. '" cy="' .. fmt(py[i]) .. '" r="' .. fmt(math.max(r[i] + 2, 7)) .. '"/><circle class="cn-dot cn-dot--'
          .. tier(#p.works) .. '" cx="' .. fmt(px[i]) .. '" cy="' .. fmt(py[i]) .. '" r="' .. fmt(r[i]) .. '"/><title>'
          .. util.escape(p.name .. ": " .. joint(#p.works) .. (p.first and (", " .. years(p)) or "")) .. "</title></g>")
      end
      table.insert(svg, "</g>")
    end
    local named = 0
    for i, p in ipairs(people) do
      if tier(#p.works) ~= "occ" then named = i end
    end
    nodes(1, named)
    table.insert(svg, '<g class="cn-labels">')
    for _, l in ipairs(labels) do
      table.insert(svg, '<text class="cn-label cn-label--' .. l.tier .. '" data-i="' .. l.i .. '" x="' .. fmt(l.x)
        .. '" y="' .. fmt(l.y) .. '"' .. (l.anchor ~= "start" and (' text-anchor="' .. l.anchor .. '"') or "") .. ">"
        .. util.escape(people[l.i].name) .. "</text>")
    end
    table.insert(svg, "</g>")
    nodes(named + 1, n)
    table.insert(svg, "</svg>")

    local function key(t, rr, text)
      return '<li><svg viewBox="0 0 16 16" width="16" height="16" aria-hidden="true"><circle class="cn-dot cn-dot--'
        .. t .. '" cx="8" cy="8" r="' .. rr .. '"/></svg>' .. text .. "</li>"
    end
    local legend = '<ul class="tl-legend" aria-label="Legend">' .. key("core", 6.5, "10 or more joint publications")
      .. key("reg", 5.5, "3 to 9") .. key("occ", 3, "1 or 2") .. "</ul>"

    local caption = "The network counts " .. plural(n, "co-author", "co-authors") .. " in "
      .. plural(#groups, "publication", "publications")
      .. (solo > 0 and ("; " .. (solo == 1 and "1 other publication is" or (solo .. " other publications are"))
        .. " single-authored") or "")
      .. ". I am not drawn, as I would be linked to every circle."

    -- The list: by number of joint publications, then by family name.
    local list = {}
    for i, p in ipairs(people) do list[i] = p end
    table.sort(list, function(a, b)
      if #a.works ~= #b.works then return #a.works > #b.works end
      local fa, fb = plain(a.family or a.key), plain(b.family or b.key)
      if fa ~= fb then return before(fa, fb) end
      return before(a.key, b.key)
    end)
    local t = { '<details class="tl-table"><summary>List of co-authors</summary><div class="table-scroll" tabindex="0"'
      .. ' role="group" aria-label="Co-authors, scrollable"><table><caption>Co-authors by number of joint'
      .. ' publications</caption><thead><tr><th scope="col">Co-author</th><th scope="col">Joint publications</th>'
      .. '<th scope="col">Years</th></tr></thead><tbody>' }
    for _, p in ipairs(list) do
      table.insert(t, '<tr><th scope="row">' .. util.escape(p.name) .. "</th><td>" .. #p.works .. "</td><td>"
        .. years(p) .. "</td></tr>")
    end
    table.insert(t, "</tbody></table></div></details>")

    -- The hint is shown only when the drawing scrolls sideways (theme.scss).
    return '<figure class="chart coauthors">' .. legend
      .. '<p class="scroll-hint" aria-hidden="true">Swipe or scroll sideways to see the whole network</p>'
      .. '<div class="chart-scroll" tabindex="0" role="group" aria-label="Co-author network, scrollable">'
      .. table.concat(svg) .. "</div><figcaption>" .. caption .. "</figcaption>" .. table.concat(t)
      .. "</figure>", missing
  end

  return M
end
