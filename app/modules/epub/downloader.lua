local State = require("modules.state")
local UI = State.UI
local ApiClient = State.modules.ApiClient
local Series = State.modules.Series
local Volume = State.modules.Volume
local Config = State.modules.config
local EpubBuilder = State.modules.EpubBuilder
local Downloader = State.modules.Downloader
local Xhtml = State.modules.Xhtml
local EpubZip = State.modules.EpubZip
local Storage = State.modules.Storage
local Input = State.modules.Input
local DateTime = State.modules.DateTime
local Text = State.modules.Text

------------------------------------------------------------------ EPUB download
-- Assemble a volume's available prepub parts into an EPUB on the card, the
-- way desktop tools do: fetch each part's XHTML, localize its images, wrap
-- with container/OPF/nav. The ZIP is stored (uncompressed) and written
-- incrementally to Downloads, one part at a time, so memory stays bounded
-- by a single part. Behaviour mirrors gvellut/jncep (facts only).

Downloader.epub_job = nil

-- a name the card accepts (FAT): no / \ : * ? " < > | or controls, no
-- trailing dot/space, capped on a UTF-8 boundary, extension kept
function Downloader.safe_filename(name, max)
  max = max or 110
  local s = tostring(name or ''):gsub('[%z\1-\31\127\\/:%*%?"<>|]', '_')
  s = s:gsub('^[%. ]+', ''):gsub('[%. ]+$', '')
  if #s > max then
    local ext = s:match('(%.[^.]+)$') or ''
    if #ext > 10 then ext = '' end
    local cut = max - #ext
    while cut > 0 do
      local b = s:byte(cut + 1) or 0
      if b >= 0x80 and b < 0xC0 then cut = cut - 1 else break end
    end
    s = s:sub(1, cut):gsub('[%. ]+$', '') .. ext
  end
  if s == '' then s = 'book.epub' end
  return s
end

-- Any error, anywhere, resets every in-progress flag: a failed
-- download/preview/request must never leave navigation stuck
-- (on-device, a failed download left the in-progress flag set).
Downloader.reset_flags = function()
  if Downloader.epub_job and Downloader.epub_job.started then
    pcall(function() Downloader.epub_job.folder:remove(Downloader.epub_job.target) end)
  end
  Downloader.epub_job, State.busy = nil, nil
  if ApiClient.pending and ApiClient.pending.handle then
    pcall(function() ApiClient.pending.handle:cancel() end)
  end
  ApiClient.pending = nil
  UI.loading, UI.dl_progress, UI.dl_pending = nil, nil, nil
  UI.browse_loading, UI.page_pending, UI.page_queue = nil, nil, nil
  UI.rail_target, UI.flash, UI.follow_pending = nil, nil, nil
  UI.rail_target_frac, UI.browse_letter = nil, nil
  UI.browse_fraction, UI.browse_prefetching = nil, nil
  UI.browse_next_window = nil
  UI.volume_refreshing, UI.browse_wait = nil, nil
  State.clear_layout_caches()
  State.gc()
end

function Downloader.epub_abort(job, msg)
  if msg:find('failed writing', 1, true) then
    -- no silent fallback: say so, and where to switch folders
    msg = msg .. ' The ' .. job.folder_name
      .. ' folder may not be writable by this app; you can'
      .. ' choose another folder in Settings.'
  end
  if job.started then pcall(function() job.folder:remove(job.target) end) end
  Downloader.epub_job, State.busy = nil, nil
  UI.dl_progress, UI.dl_pending, UI.loading = nil, nil, nil
  State.status = msg
  State.gc()
  Input.refresh()
end

function Downloader.epub_finish(job)
  local ok, err = EpubZip.zip_entry(job, 'OEBPS/nav.xhtml', EpubBuilder.build_nav(job))
  if ok then ok, err = EpubZip.zip_entry(job, 'OEBPS/toc.ncx', EpubBuilder.build_ncx(job)) end
  if ok then ok, err = EpubZip.zip_entry(job, 'OEBPS/content.opf', EpubBuilder.build_opf(job)) end
  if ok then ok, err = EpubZip.zip_finish(job) end
  if not ok then
    Downloader.epub_abort(job, 'EPUB failed writing to ' .. job.folder_name .. ': ' .. tostring(err) .. ' Nothing was saved.')
    return
  end
  local segs = {}
  if job.parts_seg then segs[#segs + 1] = job.parts_seg end
  if job.img_failures > 0 then
    segs[#segs + 1] = job.img_failures
      .. (job.img_failures == 1 and ' image' or ' images') .. ' omitted'
  end
  Downloader.epub_job, State.busy = nil, nil
  UI.dl_progress, UI.dl_pending, UI.loading = nil, nil, nil
  local part_ids = {}
  for _, p in ipairs(job.parts_done) do
    if p.part_id then part_ids[#part_ids + 1] = p.part_id end
  end
  Storage.record_download(job.volume_id, job.series_id, part_ids)
  -- full series name in the body (wraps, readable); the header
  -- is just "EPUB saved" -- no truncated series name up there
  State.done_msg = ((job.series_title and job.series_title ~= '')
      and (job.series_title .. '\n') or '')
    .. (job.vol_label or 'EPUB')
    .. ' saved to ' .. job.folder_name
    .. (#segs > 0 and ('\n' .. table.concat(segs, ' · ')) or '')
    .. '\nExit the app to open it from your Bookshelf.'
  UI.done_back = job.back_screen or 'volume'
  UI.done_vol = job.vol_row
  State.status = nil
  State.screen = 'done'
  State.gc()
  Input.refresh()
end

-- Image format from magic bytes, not the URL: the CDN's /webp/ -> /jpg/
-- rewrite can still return webp, which the stock reader cannot render
-- ("Unsupported format"). Only JPEG/PNG/GIF are kept.
function Downloader.image_format(body)
  if type(body) ~= 'string' or #body < 12 then return nil end
  if body:sub(1, 3) == '\255\216\255' then return 'jpg', 'image/jpeg' end
  if body:sub(1, 8) == '\137PNG\r\n\26\10' then
    return 'png', 'image/png'
  end
  if body:sub(1, 4) == 'GIF8' then return 'gif', 'image/gif' end
  return nil
end

-- fetch one image (CDN, no auth; webp -> jpg like desktop tools), write it
-- as a ZIP entry; on_done(file_name, media_type) or on_done(nil) -- never
-- fatal. base_name has no extension; it comes from the actual bytes.
function Downloader.epub_fetch_image(job, url, base_name, on_done)
  local fetch_url = url:gsub('/webp/', '/jpg/', 1)
  ApiClient.request({ url = fetch_url, timeout = 60000 },
    'EPUB: image...', function(resp)
      local ext, media
      if resp then ext, media = Downloader.image_format(resp.body) end
      if not resp or not ext or #resp.body < 100
        or (resp.bytes and resp.bytes > #resp.body) then
        on_done(nil)
        return
      end
      local file_name = base_name .. '.' .. ext
      local ok = EpubZip.zip_entry(job, 'OEBPS/' .. file_name, resp.body)
      if not ok then
        job.write_error = nil  -- image omission is not a folder failure
        on_done(nil)
        return
      end
      on_done(file_name, media)
    end)
end

-- Download progress ring: shown ONLY for a volume download
-- (header icon, no trigger part) -- downloading from a part row
-- shows no ring on the volume page, just the busy popup. The
-- ring steps per FILE (cover, each part text, each
-- illustration), not per part, so a volume with one available
-- part still progresses in increments. files_total grows as
-- illustrations are discovered in each part.
Downloader.dl_progress_update = function(job)
  UI.dl_progress = {
    vol_id = job.volume_id, part_id = job.trigger_part,
    ring = job.trigger_part == nil or nil,
    frac = math.min(1, (job.files_done or 0)
      / math.max(1, job.files_total or 1)) }
end
Downloader.dl_file_done = function(job)
  job.files_done = (job.files_done or 0) + 1
  Downloader.dl_progress_update(job)
  Input.refresh()
end

function Downloader.epub_part_images(job, row, html, urls, i, img_map)
  if i > #urls then
    local file = 'part_' .. row.num .. '.xhtml'
    local doc = Xhtml.part_document(row.title, Xhtml.clean_part_xhtml(html, img_map))
    local ok, err = EpubZip.zip_entry(job, 'OEBPS/' .. file, doc)
    if not ok then
      Downloader.epub_abort(job, 'EPUB failed writing to ' .. job.folder_name .. ': ' .. tostring(err) .. ' Nothing was saved.')
      return
    end
    job.manifest[#job.manifest + 1] =
      { id = 'part' .. row.num, href = file,
        media = 'application/xhtml+xml' }
    job.spine[#job.spine + 1] = 'part' .. row.num
    job.parts_done[#job.parts_done + 1] =
      { file = file, title = row.title, part_id = row.part_id }
    State.gc()  -- part XHTML/images are done with
    Input.refresh()
    Downloader.epub_next_part(job)
    return
  end
  local url = urls[i]
  if job.img_map[url] then
    img_map[url] = job.img_map[url]
    Downloader.epub_part_images(job, row, html, urls, i + 1, img_map)
    return
  end
  job.img_count = job.img_count + 1
  local file_name = 'images/img_' .. job.img_count
  State.busy = 'EPUB: part ' .. job.idx .. ' of ' .. #job.parts
    .. ', image ' .. i .. ' of ' .. #urls .. '...'
  Input.refresh()
  Downloader.epub_fetch_image(job, url, file_name, function(saved, media)
    if saved then
      job.img_map[url] = saved
      img_map[url] = saved
      job.manifest[#job.manifest + 1] =
        { id = 'img' .. job.img_count, href = saved, media = media }
    else
      job.img_failures = job.img_failures + 1
    end
    Downloader.dl_file_done(job)
    Downloader.epub_part_images(job, row, html, urls, i + 1, img_map)
  end)
end

Downloader.epub_next_part = function(job)
  job.idx = job.idx + 1
  Downloader.dl_progress_update(job)
  local row = job.parts[job.idx]
  if not row then Downloader.epub_finish(job); return end
  State.busy = 'EPUB: downloading part ' .. job.idx .. ' of ' .. #job.parts
    .. ' (' .. Text.short(row.title, 32) .. ')...'
  Input.refresh()
  local url = Config.EMBED .. '/' .. Text.url_encode(row.part_id) .. '/data.xhtml'
  ApiClient.request({ url = url, auth = true, timeout = 60000 }, State.busy,
    function(resp, err)
      if not resp then
        Downloader.epub_abort(job, 'EPUB stopped at part ' .. job.idx .. ' of '
          .. #job.parts .. ': ' .. tostring(err)
          .. ' Nothing was saved.')
        return
      end
      if resp.bytes and resp.bytes > #resp.body then
        Downloader.epub_abort(job, 'EPUB stopped: part ' .. job.idx
          .. ' is larger than the reader\'s ~128 KB response limit. '
          .. 'Nothing was saved.')
        return
      end
      if #resp.body < 40 then
        Downloader.epub_abort(job, 'EPUB stopped: part ' .. job.idx
          .. ' came back empty: ' .. ApiClient.body_snippet(resp.body)
          .. ' Nothing was saved.')
        return
      end
      pcall(function() ctx.budget:extend() end)
      local urls = Xhtml.image_urls(resp.body)
      local fresh_imgs = 0
      for _, u in ipairs(urls) do
        if not job.img_map[u] then fresh_imgs = fresh_imgs + 1 end
      end
      job.files_total = (job.files_total or 0) + fresh_imgs
      Downloader.dl_file_done(job)  -- the part text itself is one file
      Downloader.epub_part_images(job, row, resp.body, urls, 1, {})
    end)
end

-- Saves to the folder chosen in Settings (Downloads default;
-- Documents/Public offered, Books never -- confirmed unwritable
-- on-device). No silent fallback: a write failure is a clear
-- error popup and the user can switch folders. trigger_part
-- marks which row's download icon becomes the progress circle.
function Downloader.begin_epub(vol_row, trigger_part, back_screen,
    available, locked, rows)
  local folder_name = Storage.valid_folder(UI.folder) and UI.folder
    or 'Downloads'
  local okf, folder = pcall(function()
    return ctx.files:folder(folder_name) end)
  if not okf or not folder then
    UI.dl_pending, UI.dl_progress, State.busy = nil, nil, nil
    State.status = 'The ' .. folder_name .. ' folder is not available'
      .. ' to this app. You can choose another folder in Settings.'
    return
  end
  local num = EpubBuilder.volume_number(vol_row)
  local vol_label = Series.volume_label(vol_row)
  local book_title = (State.series_title ~= ''
      and vol_label:sub(1, #State.series_title) ~= State.series_title)
    and (State.series_title .. ' - ' .. vol_label) or vol_label
  local target = Downloader.safe_filename(book_title .. '.epub')
  local function exists(p)
    local ok, v = pcall(function() return folder:exists(p) end)
    return ok and v == true
  end
  if exists(target) then
    local stem = target:gsub('%.epub$', '')
    for i = 2, 99 do
      local cand = stem .. ' (' .. i .. ').epub'
      if not exists(cand) then target = cand; break end
    end
  end
  local total = vol_row.total_parts or #rows
  local parts_seg = nil
  if locked > 0 or total > #available then
    local first, last = available[1].num, available[#available].num
    if #available == 1 then
      parts_seg = 'Part ' .. first .. ' of ' .. total
    elseif last - first + 1 == #available then
      parts_seg = 'Parts ' .. first .. '-' .. last .. ' of ' .. total
    else
      parts_seg = #available .. ' of ' .. total .. ' parts'
    end
  end
  local job = {
    folder = folder, folder_name = folder_name,
    vol_row = vol_row, volume_id = vol_row.volume_id, vol_num = num,
    vol_label = vol_label,
    trigger_part = trigger_part, back_screen = back_screen or State.screen,
    series_id = vol_row.series_id or State.series_id_current,
    target = target, started = false, offset = 0,
    entries = {}, manifest = {}, spine = {}, parts = available, idx = 0,
    parts_done = {}, img_map = {}, img_count = 0, img_failures = 0,
    book_title = book_title, creator = EpubBuilder.creator_of(vol_row),
    description = vol_row.desc,
    identifier = 'urn:jnovel:' .. tostring(State.series_id_current or 'series')
      .. '-' .. tostring(vol_row.volume_id or 'volume')
      .. '-' .. tostring(DateTime.now_sec()),
    parts_seg = parts_seg, has_cover = false, cover_tried = false,
    series_title = State.series_title,
    files_done = 0, files_total = #available,
  }
  Downloader.epub_job = job
  Downloader.dl_progress_update(job)
  job.manifest[#job.manifest + 1] =
    { id = 'nav', href = 'nav.xhtml', media = 'application/xhtml+xml',
      properties = 'nav' }
  job.manifest[#job.manifest + 1] =
    { id = 'ncx', href = 'toc.ncx', media = 'application/x-dtbncx+xml' }
  local ok, err = EpubZip.zip_entry(job, 'mimetype', 'application/epub+zip')
  if ok then ok, err = EpubZip.zip_entry(job, 'META-INF/container.xml', EpubBuilder.CONTAINER_XML) end
  if not ok then
    Downloader.epub_abort(job, 'EPUB failed writing to ' .. job.folder_name .. ': ' .. tostring(err) .. ' Nothing was saved.')
    return
  end
  State.busy = 'EPUB: starting...'
  Input.refresh()
  local cover_url = EpubBuilder.cover_url_of(vol_row)
  if not cover_url then Downloader.epub_next_part(job); return end
  job.files_total = job.files_total + 1
  Downloader.dl_progress_update(job)
  job.cover_tried = true
  State.busy = 'EPUB: cover...'
  Input.refresh()
  Downloader.epub_fetch_image(job, cover_url, 'cover', function(saved, media)
    if saved then
      job.has_cover = true
      job.manifest[#job.manifest + 1] =
        { id = 'cover-img', href = saved, media = media,
          properties = 'cover-image' }
      local cover_doc = Xhtml.part_document('Cover',
        '<div><img src="' .. saved .. '" alt="Cover"/></div>')
      local okc, errc = EpubZip.zip_entry(job, 'OEBPS/cover.xhtml', cover_doc)
      if not okc then
        Downloader.epub_abort(job, 'EPUB failed writing to ' .. job.folder_name .. ': ' .. tostring(errc) .. ' Nothing was saved.')
        return
      end
      job.manifest[#job.manifest + 1] =
        { id = 'cover', href = 'cover.xhtml',
          media = 'application/xhtml+xml' }
      job.spine[#job.spine + 1] = 'cover'
    end
    Downloader.dl_file_done(job)
    Downloader.epub_next_part(job)
  end)
end

Downloader.start_epub = function(vol_row, trigger_part, back_screen)
  if Downloader.epub_job or UI.dl_pending then
    State.status = 'An EPUB download is already running.'
    return
  end
  local rows = vol_row.parts_rows or {}
  local available, locked = {}, 0
  for _, r in ipairs(rows) do
    if r.locked then locked = locked + 1
    else available[#available + 1] = r end
  end
  if #available == 0 then
    UI.dl_pending, UI.dl_progress, State.busy = nil, nil, nil
    State.status = 'No readable parts in this volume yet (all unreleased or '
      .. 'expired), so there is nothing to put in an EPUB.'
    return
  end
  -- release other caches before loading parts; part descriptions
  -- go too (preview can refetch one), the volume description is
  -- kept/fetched for the EPUB metadata
  State.release_other_caches()
  for _, r in ipairs(rows) do r.desc, r.desc_tried = nil, nil end
  UI.dl_pending = true
  UI.dl_progress = { vol_id = vol_row.volume_id,
    part_id = trigger_part, ring = trigger_part == nil or nil,
    frac = 0 }
  State.busy = 'EPUB: starting...'
  Input.refresh()
  Volume.fetch_volume_desc(vol_row, UI.gen, function()
    UI.dl_pending = nil
    local ok, e = pcall(Downloader.begin_epub, vol_row, trigger_part,
      back_screen, available, locked, rows)
    if not ok then
      Downloader.reset_flags()
      State.status = 'EPUB failed: ' .. Text.short(e, 60)
        .. ' Nothing was saved.'
      Input.refresh()
    end
  end)
end

return Downloader
