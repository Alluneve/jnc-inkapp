local State = require("modules.state")
local Series = State.modules.Series
local EpubBuilder = State.modules.EpubBuilder
local Xhtml = State.modules.Xhtml
local DateTime = State.modules.DateTime

function EpubBuilder.creator_of(vol)
  if type(vol) == 'table' and vol.creator then return vol.creator end
  return Series.creator_string(vol) or State.series_creator or 'Unknown Author'
end

function EpubBuilder.cover_url_of(vol)
  if type(vol) == 'table' and vol.cover_url then return vol.cover_url end
  return Series.cover_string(vol)
end

function EpubBuilder.volume_number(vol_row)
  if vol_row.vol_num then return vol_row.vol_num end
  local m = tostring(vol_row.title or ''):match('[Vv]olume%s*(%d+)')
    or tostring(vol_row.title or ''):match('[Vv]ol%.?%s*(%d+)')
  return m and tonumber(m) or nil
end

EpubBuilder.CONTAINER_XML = '<?xml version="1.0" encoding="utf-8"?>\n'
  .. '<container version="1.0"'
  .. ' xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
  .. '<rootfiles><rootfile full-path="OEBPS/content.opf"'
  .. ' media-type="application/oebps-package+xml"/></rootfiles></container>\n'

function EpubBuilder.build_opf(job)
  local items, spine = {}, {}
  for _, m in ipairs(job.manifest) do
    items[#items + 1] = '<item id="' .. m.id .. '" href="' .. m.href
      .. '" media-type="' .. m.media .. '"'
      .. (m.properties and (' properties="' .. m.properties .. '"') or '')
      .. '/>'
  end
  for _, id in ipairs(job.spine) do
    spine[#spine + 1] = '<itemref idref="' .. id .. '"/>'
  end
  local modified = DateTime.iso_date(DateTime.now_sec()) .. 'T00:00:00Z'
  local desc = job.description
    and ('<dc:description>' .. Xhtml.xml_escape(job.description)
      .. '</dc:description>') or ''
  return '<?xml version="1.0" encoding="utf-8"?>\n'
    .. '<package xmlns="http://www.idpf.org/2007/opf" version="3.0"'
    .. ' unique-identifier="bookid">'
    .. '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
    .. '<dc:identifier id="bookid">' .. Xhtml.xml_escape(job.identifier)
    .. '</dc:identifier>'
    .. '<dc:title>' .. Xhtml.xml_escape(job.book_title) .. '</dc:title>'
    .. '<dc:creator>' .. Xhtml.xml_escape(job.creator) .. '</dc:creator>'
    .. '<dc:language>en</dc:language>' .. desc
    .. '<meta property="dcterms:modified">' .. modified .. '</meta>'
    .. (job.has_cover and '<meta name="cover" content="cover-img"/>' or '')
    .. '</metadata><manifest>' .. table.concat(items)
    .. '</manifest><spine toc="ncx">' .. table.concat(spine)
    .. '</spine></package>\n'
end

function EpubBuilder.build_nav(job)
  local lis = {}
  for _, p in ipairs(job.parts_done) do
    lis[#lis + 1] = '<li><a href="' .. p.file .. '">'
      .. Xhtml.xml_escape(p.title) .. '</a></li>'
  end
  return '<?xml version="1.0" encoding="utf-8"?>\n'
    .. '<html xmlns="http://www.w3.org/1999/xhtml"'
    .. ' xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents'
    .. '</title></head><body><nav epub:type="toc"><h1>Contents</h1><ol>'
    .. table.concat(lis) .. '</ol></nav></body></html>\n'
end

function EpubBuilder.build_ncx(job)
  local points = {}
  for i, p in ipairs(job.parts_done) do
    points[#points + 1] = '<navPoint id="np' .. i .. '" playOrder="' .. i
      .. '"><navLabel><text>' .. Xhtml.xml_escape(p.title)
      .. '</text></navLabel><content src="' .. p.file .. '"/></navPoint>'
  end
  return '<?xml version="1.0" encoding="utf-8"?>\n'
    .. '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">'
    .. '<head><meta name="dtb:uid" content="'
    .. Xhtml.xml_escape(job.identifier) .. '"/></head><docTitle><text>'
    .. Xhtml.xml_escape(job.book_title) .. '</text></docTitle><navMap>'
    .. table.concat(points) .. '</navMap></ncx>\n'
end

return EpubBuilder
